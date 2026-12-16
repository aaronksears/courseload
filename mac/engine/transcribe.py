"""Transcribe one lecture recording on this Mac, with speaker labels.

    python transcribe.py --audio part.aac --out result.json --hf-token-file hf_token
    python transcribe.py --check --hf-token-file hf_token     (setup: fetch the speaker model)

1. ffmpeg decodes the audio to 16 kHz mono.
2. Whisper large-v3-turbo (MLX, on the Apple GPU) writes the words with timings.
3. pyannote community-1 works out who spoke when.
4. Each word gets the speaker talking at that moment, and words are grouped
   into lines by speaker and pauses.

Writes {"lines": [{start, end, speaker, text}], "duration_sec"} to --out.
Prints "PROGRESS n" lines (0-100) on stdout, and "ERROR message" on stderr if it fails.
"""
from __future__ import annotations

import argparse
import gc
import json
import subprocess
import sys

SAMPLE_RATE = 16_000
WHISPER_MODEL = "mlx-community/whisper-large-v3-turbo"
SPEAKER_MODEL = "pyannote/speaker-diarization-community-1"

# Progress ranges for each stage.
DECODE = (0, 3)
WHISPER = (3, 75)
SPEAKERS = (75, 98)

# Lines break at a speaker change, a pause this long, or once this long at a sentence end.
PAUSE_BREAK = 1.5
LINE_SOFT_MAX = 25.0
LINE_HARD_MAX = 45.0


class Failure(Exception):
    pass


_last = -1


def progress(n: float) -> None:
    global _last
    n = int(max(0, min(100, n)))
    if n != _last:
        _last = n
        print(f"PROGRESS {n}", flush=True)


def scaled(rng, fraction: float) -> float:
    lo, hi = rng
    return lo + (hi - lo) * max(0.0, min(1.0, fraction))


# ---------- pure helpers (tested without the models) ----------

def overlap(a0: float, a1: float, b0: float, b1: float) -> float:
    return max(0.0, min(a1, b1) - max(a0, b0))


def assign_speakers(words: list[dict], turns: list[tuple[float, float, str]]) -> list[dict]:
    """Give each word the speaker who talks most during it (or the nearest turn)."""
    turns = sorted(turns)
    out = []
    j = 0
    for w in words:
        s, e = w["start"], max(w["end"], w["start"])
        while j < len(turns) and turns[j][1] < s - 5:
            j += 1  # turns well before this word can't match it or later words
        best, best_ov = None, 0.0
        k = j
        while k < len(turns) and turns[k][0] <= e:
            ov = overlap(s, e, turns[k][0], turns[k][1])
            if ov > best_ov:
                best, best_ov = turns[k][2], ov
            k += 1
        if best is None and turns:
            mid = (s + e) / 2
            near = min(turns[max(0, j - 1): j + 2] or turns,
                       key=lambda t: 0 if t[0] <= mid <= t[1] else min(abs(mid - t[0]), abs(mid - t[1])))
            best = near[2]
        out.append({**w, "speaker": best or ""})
    return out


def rank_speakers(words: list[dict]) -> dict[str, str]:
    """Rename speakers by talk time: SPEAKER_00 talks most (usually the professor)."""
    talk: dict[str, float] = {}
    for w in words:
        if w["speaker"]:
            talk[w["speaker"]] = talk.get(w["speaker"], 0.0) + (w["end"] - w["start"])
    order = sorted(talk, key=lambda s: -talk[s])
    return {s: f"SPEAKER_{i:02d}" for i, s in enumerate(order)}


def group_lines(words: list[dict]) -> list[dict]:
    lines: list[dict] = []
    cur = None
    for w in words:
        text = w["word"]
        if cur is not None:
            gap = w["start"] - cur["end"]
            length = cur["end"] - cur["start"]
            sentence_end = cur["text"].rstrip().endswith((".", "?", "!"))
            if (w["speaker"] != cur["speaker"] or gap >= PAUSE_BREAK
                    or (length >= LINE_SOFT_MAX and sentence_end) or length >= LINE_HARD_MAX):
                lines.append(cur)
                cur = None
        if cur is None:
            cur = {"start": w["start"], "end": w["end"], "speaker": w["speaker"], "text": text.lstrip()}
        else:
            cur["text"] += text
            cur["end"] = max(cur["end"], w["end"])
    if cur is not None:
        lines.append(cur)
    for l in lines:
        l["text"] = " ".join(l["text"].split())
        l["start"] = round(l["start"], 2)
        l["end"] = round(l["end"], 2)
    return [l for l in lines if l["text"]]


def build_lines(words: list[dict], turns: list[tuple[float, float, str]]) -> list[dict]:
    words = assign_speakers(words, turns)
    names = rank_speakers(words)
    for w in words:
        w["speaker"] = names.get(w["speaker"], "")
    return group_lines(words)


# ---------- the models ----------

def load_audio(path: str):
    import numpy as np

    cmd = ["ffmpeg", "-nostdin", "-v", "error", "-i", path, "-f", "s16le", "-ac", "1",
           "-acodec", "pcm_s16le", "-ar", str(SAMPLE_RATE), "-"]
    try:
        raw = subprocess.run(cmd, capture_output=True, check=True).stdout
    except FileNotFoundError:
        raise Failure("ffmpeg is missing. Run transcription setup again.")
    except subprocess.CalledProcessError as e:
        msg = e.stderr.decode(errors="ignore").strip().splitlines()
        raise Failure("Couldn't read the audio: " + (msg[-1] if msg else "unknown format"))
    audio = np.frombuffer(raw, np.int16).flatten().astype(np.float32) / 32768.0
    if audio.size < SAMPLE_RATE // 2:
        raise Failure("The recording is empty")
    return audio


class _Bar:
    """Stands in for tqdm inside mlx_whisper so we can report how far it got."""

    def __init__(self, *args, total=None, **kwargs):
        self.total = total or 1
        self.n = 0

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False

    def update(self, n=1):
        self.n += n
        progress(scaled(WHISPER, self.n / self.total))

    def close(self):
        pass


def run_whisper(audio) -> list[dict]:
    import mlx_whisper
    import mlx_whisper.transcribe as tr

    class _Shim:
        tqdm = _Bar

    tr.tqdm = _Shim  # the module does `import tqdm` and calls tqdm.tqdm(...)
    result = mlx_whisper.transcribe(
        audio,
        path_or_hf_repo=WHISPER_MODEL,
        verbose=False,  # False (not None) turns the progress bar on
        word_timestamps=True,
        language="en",
        condition_on_previous_text=False,  # stops repeated-phrase loops on long audio
        hallucination_silence_threshold=2.0,
    )
    words = []
    for seg in result.get("segments", []):
        for w in seg.get("words", []) or []:
            if w.get("word", "").strip():
                words.append({"start": float(w["start"]), "end": float(w["end"]), "word": w["word"]})
    try:
        import mlx.core as mx

        tr.ModelHolder.model = None
        mx.clear_cache()
    except Exception:
        pass
    gc.collect()
    return words


def load_speaker_pipeline(token: str):
    try:
        from pyannote.audio import Pipeline
    except Exception as e:
        raise Failure(f"pyannote isn't installed properly ({e}). Run transcription setup again.")
    try:
        pipe = Pipeline.from_pretrained(SPEAKER_MODEL, token=token)
    except Exception as e:
        text = str(e)
        if any(k in text for k in ("401", "403", "gated", "Unauthorized", "restricted", "awaiting")):
            raise Failure("Hugging Face refused the speaker model. Accept its terms at "
                          "https://hf.co/pyannote/speaker-diarization-community-1 while signed in "
                          "to the account your token is from, then try again.")
        raise Failure(f"Couldn't load the speaker model: {text[:300]}")
    if pipe is None:
        raise Failure("Hugging Face refused the speaker model. Check your token and accept the model's terms "
                      "at https://hf.co/pyannote/speaker-diarization-community-1.")
    return pipe


def run_speakers(audio, token: str) -> list[tuple[float, float, str]]:
    import torch

    pipe = load_speaker_pipeline(token)
    waveform = torch.from_numpy(audio).unsqueeze(0)

    def hook(step_name, step_artifact, file=None, total=None, completed=None):
        if total and completed is not None:
            # Segmentation and embeddings are the slow steps; give each half the range.
            half = 0 if step_name == "segmentation" else 0.5
            progress(scaled(SPEAKERS, half + 0.5 * completed / total))

    def apply(device):
        pipe.to(torch.device(device))
        return pipe({"waveform": waveform, "sample_rate": SAMPLE_RATE}, hook=hook)

    try:
        out = apply("mps") if torch.backends.mps.is_available() else apply("cpu")
    except Exception:
        out = apply("cpu")  # some ops aren't on the Apple GPU yet
    ann = getattr(out, "exclusive_speaker_diarization", None) or getattr(out, "speaker_diarization", out)
    return [(float(t.start), float(t.end), str(s)) for t, _, s in ann.itertracks(yield_label=True)]


def read_token(path: str) -> str:
    try:
        token = open(path).read().strip()
    except OSError:
        raise Failure("No Hugging Face token saved. Add it in CourseLoad's recording settings.")
    if not token:
        raise Failure("The saved Hugging Face token is empty.")
    return token


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--audio")
    ap.add_argument("--out")
    ap.add_argument("--hf-token-file", required=True)
    ap.add_argument("--check", action="store_true", help="only download and load the speaker model")
    args = ap.parse_args(argv)
    try:
        token = read_token(args.hf_token_file)
        if args.check:
            load_speaker_pipeline(token)
            return 0
        if not args.audio or not args.out:
            raise Failure("--audio and --out are required")
        progress(DECODE[0])
        audio = load_audio(args.audio)
        duration = len(audio) / SAMPLE_RATE
        progress(DECODE[1])
        words = run_whisper(audio)
        progress(WHISPER[1])
        turns = run_speakers(audio, token) if words else []
        progress(SPEAKERS[1])
        lines = build_lines(words, turns)
        with open(args.out, "w") as f:
            json.dump({"lines": lines, "duration_sec": round(duration, 2)}, f)
        progress(100)
        return 0
    except Failure as e:
        print(f"ERROR {e}", file=sys.stderr, flush=True)
        return 1
    except MemoryError:
        print("ERROR Ran out of memory. Close other apps and press Retry.", file=sys.stderr, flush=True)
        return 1
    except Exception as e:  # anything unexpected: keep the details, show a short reason
        import traceback

        traceback.print_exc()
        print(f"ERROR {type(e).__name__}: {str(e)[:300]}", file=sys.stderr, flush=True)
        return 1


if __name__ == "__main__":
    sys.exit(main())
