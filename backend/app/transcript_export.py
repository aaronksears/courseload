"""Plain-text and subtitle (SRT) versions of a recording's transcript.

Times are on the recording's combined timeline: each part starts where the
previous part ended.
"""
from . import models


def speaker_label(names: dict, speaker: str) -> str:
    if not speaker:
        return ""
    if names.get(speaker):
        return names[speaker]
    digits = "".join(ch for ch in speaker if ch.isdigit())
    return f"Speaker {int(digits) + 1}" if digits else speaker


def part_offsets(parts: list[models.RecordingPart]) -> list[float]:
    offsets, total = [], 0.0
    for p in parts:
        offsets.append(total)
        total += p.duration_sec or 0
    return offsets


def clock(sec: float) -> str:
    s = int(sec)
    h, m, s = s // 3600, (s % 3600) // 60, s % 60
    return f"{h}:{m:02d}:{s:02d}" if h else f"{m}:{s:02d}"


def srt_clock(sec: float) -> str:
    ms = int(round(sec * 1000))
    h, ms = divmod(ms, 3_600_000)
    m, ms = divmod(ms, 60_000)
    s, ms = divmod(ms, 1000)
    return f"{h:02d}:{m:02d}:{s:02d},{ms:03d}"


def to_text(recording: models.Recording, names: dict) -> str:
    out = []
    for i, (part, offset) in enumerate(zip(recording.parts, part_offsets(recording.parts))):
        if i > 0:
            out.append("--- Recording resumed ---")
        for line in part.lines:
            who = speaker_label(names, line.speaker)
            out.append(f"[{clock(offset + line.start)}] {who + ': ' if who else ''}{line.text.strip()}")
    return "\n".join(out) + "\n"


def to_srt(recording: models.Recording, names: dict) -> str:
    cues, n = [], 0
    for part, offset in zip(recording.parts, part_offsets(recording.parts)):
        for line in part.lines:
            n += 1
            who = speaker_label(names, line.speaker)
            cues.append(
                f"{n}\n{srt_clock(offset + line.start)} --> {srt_clock(offset + line.end)}\n"
                f"{who + ': ' if who else ''}{line.text.strip()}\n"
            )
    return "\n".join(cues)
