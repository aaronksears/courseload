"""Lecture summaries with Claude.

A summary is only ever started by the user pressing Summarize, with the model
and speed they pick:
- batch: the Message Batches API at half price. A background loop checks every
  minute and saves the summary when Claude is done (usually a few minutes, at
  most 24 hours).
- standard: a normal request at full price, run in a background thread, so the
  summary is back in about a minute.
"""
from __future__ import annotations

import datetime
import json
import logging
import threading

from sqlalchemy.orm import Session

from . import models
from .transcript_export import clock, part_offsets, speaker_label

log = logging.getLogger("homework_tracker.summaries")

MODEL = "claude-sonnet-5-5"  # the default
MAX_TOKENS = 16000  # includes Claude's thinking

# Standard dollars per million tokens (platform.claude.com pricing, December 2026).
# Batch is half of these. Haiku 5.5 costs more when the prompt is over 100K tokens.
MODELS = {
    "claude-haiku-5-5": {"name": "Haiku 5.5", "blurb": "Cheapest and fastest. Fine for short, simple lectures.",
                         "input": 0.10, "output": 0.50, "long_input": 0.50, "long_output": 2.50},
    "claude-sonnet-5-5": {"name": "Sonnet 5.5", "blurb": "Great summaries at a low price. Recommended.",
                          "input": 2.00, "output": 10.00},
    "claude-opus-5-5": {"name": "Opus 5.5", "blurb": "More careful with dense or technical material.",
                        "input": 4.00, "output": 20.00},
    "claude-fable-5-2": {"name": "Fable 5.2", "blurb": "Anthropic's most capable model. Rarely needed for summaries.",
                         "input": 8.00, "output": 40.00},
}
MODES = {
    "batch": {"name": "Batch", "blurb": "Half price. Usually ready in a few minutes, at most a day.", "factor": 0.5},
    "standard": {"name": "Standard", "blurb": "Full price. Ready in about a minute.", "factor": 1.0},
}
DEFAULT_MODE = "batch"
LONG_PROMPT = 100_000

DEFAULT_INSTRUCTIONS = """Write a study summary of this lecture in Markdown.
- Start with two or three sentences on what the lecture covered.
- ## Key points: the main ideas, definitions, formulas and examples, grouped by topic. Put the time like [12:34] after each point so I can jump to it.
- ## Marked as important: for each moment I marked, what was said there and why it matters.
- ## Exams and assignments: anything said about tests, homework, deadlines, or "this will be on the exam".
- ## Questions from class: questions students asked and the answers given.
Leave out a section if there's nothing for it. Be concise and don't pad."""

SYSTEM = """You summarize university lecture transcripts for the student who recorded them, so they can study from the summary.
The transcript was made automatically, so expect some misheard words; fix obvious ones from context and never invent content.
Speakers are labeled automatically. The speaker who talks most is usually the professor; others are usually students.
Times in the transcript are [m:ss] or [h:mm:ss] from the start of the recording. When you cite a time, use the same format in square brackets."""


class SummaryError(Exception):
    pass


def instructions_for(rec: models.Recording, user: models.User, db: Session, custom: str | None = None) -> str:
    """The recording's own instructions, else the class's, else the account's, else the default."""
    if custom and custom.strip():
        return custom.strip()
    if rec.class_id:
        klass = db.get(models.ClassModel, rec.class_id)
        if klass and (klass.summary_instructions or "").strip():
            return klass.summary_instructions.strip()
    if (user.summary_instructions or "").strip():
        return user.summary_instructions.strip()
    return DEFAULT_INSTRUCTIONS


def instructions_source(rec: models.Recording, user: models.User, db: Session) -> dict:
    """Where the instructions for this recording come from, for the Summarize panel."""
    if (rec.summary_instructions or "").strip():
        return {"from": "recording", "class_name": ""}
    if rec.class_id:
        klass = db.get(models.ClassModel, rec.class_id)
        if klass and (klass.summary_instructions or "").strip():
            return {"from": "class", "class_name": klass.name, "class_id": klass.id}
    if (user.summary_instructions or "").strip():
        return {"from": "account", "class_name": ""}
    return {"from": "default", "class_name": ""}


def transcript_text(rec: models.Recording) -> str:
    names = json.loads(rec.speaker_names or "{}")
    offsets = part_offsets(rec.parts)
    out = []
    for i, part in enumerate(rec.parts):
        if i > 0 and part.lines:
            out.append("--- Recording resumed ---")
        for line in part.lines:
            who = speaker_label(names, line.speaker) or "Unknown"
            out.append(f"[{clock(offsets[i] + line.start)}] {who}: {line.text}")
    return "\n".join(out)


def build_prompt(rec: models.Recording, user: models.User, db: Session, instructions: str) -> str:
    klass = db.get(models.ClassModel, rec.class_id) if rec.class_id else None
    about = [f"Title: {rec.title or 'Untitled'}", f"Date: {rec.date.isoformat()}", f"Type: {rec.kind}"]
    if klass:
        about.insert(0, f"Class: {klass.name}" + (f" ({klass.class_number})" if klass.class_number else ""))
        if klass.professor:
            about.append(f"Professor: {klass.professor}")
    marks = json.loads(rec.marks or "[]")
    if marks:
        about.append("Moments I marked as important (each covers the 30 seconds before the time): "
                     + ", ".join(f"[{clock(max(0, m - 30))}]-[{clock(m)}]" for m in marks))
    return (
        "<lecture>\n" + "\n".join(about) + "\n</lecture>\n\n"
        "<transcript>\n" + transcript_text(rec) + "\n</transcript>\n\n"
        "<instructions>\n" + instructions + "\n</instructions>"
    )


def cost_usd(model: str, input_tokens: int, output_tokens: int, mode: str = "batch") -> float:
    p = MODELS.get(model, MODELS[MODEL])
    long = input_tokens > LONG_PROMPT and "long_input" in p
    rate_in = p["long_input"] if long else p["input"]
    rate_out = p["long_output"] if long else p["output"]
    factor = MODES.get(mode, MODES["batch"])["factor"]
    return round((input_tokens / 1e6 * rate_in + output_tokens / 1e6 * rate_out) * factor, 6)


def estimate(rec: models.Recording, model: str = MODEL, mode: str = DEFAULT_MODE) -> dict:
    """Rough cost before sending: ~1.3 tokens per word plus the prompt, ~5k tokens out
    (the summary plus Claude's thinking). Every model and speed is priced so you can compare."""
    words = sum(p.words or 0 for p in rec.parts)
    tokens_in = int(words * 1.3) + 600
    tokens_out = 5000
    options = [
        {"model": m, "mode": md, "cost_usd": cost_usd(m, tokens_in, tokens_out, md)}
        for m in MODELS for md in MODES
    ]
    return {"input_tokens": tokens_in, "output_tokens": tokens_out, "words": words,
            "cost_usd": cost_usd(model, tokens_in, tokens_out, mode), "options": options}


def choice_for(user: models.User, model: str | None, mode: str | None) -> tuple[str, str]:
    model = model or user.summary_model or MODEL
    mode = mode or user.summary_mode or DEFAULT_MODE
    if model not in MODELS:
        raise SummaryError("Pick one of the listed models.")
    if mode not in MODES:
        raise SummaryError("Pick batch or standard.")
    return model, mode


def _client(api_key: str):
    import anthropic  # imported here so the app starts without it until summaries are used

    return anthropic.Anthropic(api_key=api_key, max_retries=2, timeout=60.0)


def start(rec: models.Recording, user: models.User, db: Session, custom_instructions: str | None = None,
          model: str | None = None, mode: str | None = None) -> models.SummaryJob:
    model, mode = choice_for(user, model, mode)
    if not (user.anthropic_api_key or "").strip():
        raise SummaryError("Add your Anthropic API key in Settings > Claude first.")
    if not any(p.lines for p in rec.parts):
        raise SummaryError("This recording has no transcript yet.")
    if rec.summary_status == "queued":
        raise SummaryError("A summary is already on its way.")
    instructions = instructions_for(rec, user, db, custom_instructions)
    prompt = build_prompt(rec, user, db, instructions)
    job = models.SummaryJob(owner_id=user.id, recording_id=rec.id, recording_title=rec.title, model=model,
                            mode=mode, instructions=instructions)
    db.add(job)
    db.flush()
    params = {
        "model": model,
        "max_tokens": MAX_TOKENS,
        "system": SYSTEM,
        "messages": [{"role": "user", "content": prompt}],
    }
    if mode == "batch":
        try:
            batch = _client(user.anthropic_api_key).messages.batches.create(requests=[{"custom_id": job.id, "params": params}])
        except Exception as e:
            db.rollback()
            raise SummaryError(_friendly(e))
        job.batch_id = batch.id
    rec.summary_status = "queued"
    rec.summary_instructions = custom_instructions.strip() if custom_instructions and custom_instructions.strip() else ""
    db.commit()
    if mode == "standard":
        _spawn(job.id, user.anthropic_api_key, params)
    return job


def _spawn(job_id: str, api_key: str, params: dict) -> None:
    threading.Thread(target=run_standard, args=(job_id, api_key, params), daemon=True).start()


def run_standard(job_id: str, api_key: str, params: dict) -> None:
    """Send one normal (non-batch) request and save the result. Runs in its own thread."""
    from .database import SessionLocal

    db = SessionLocal()
    try:
        job = db.get(models.SummaryJob, job_id)
        if not job:
            return
        try:
            # Streaming keeps a long answer from hitting the request timeout.
            with _client(api_key).messages.stream(**params) as stream:
                msg = stream.get_final_message()
        except Exception as e:
            _finish(job, db, error=_friendly(e))
            return
        _save_message(job, msg, db)
    except Exception:
        log.exception("Standard summary %s failed", job_id)
    finally:
        db.close()


def _save_message(job: models.SummaryJob, msg, db: Session) -> None:
    usage = msg.usage
    text = "".join(b.text for b in msg.content if getattr(b, "type", "") == "text")
    if msg.stop_reason == "refusal":
        _finish(job, db, error="Claude declined this request." if job.study_guide_id else "Claude declined to summarize this recording.",
                input_tokens=usage.input_tokens, output_tokens=usage.output_tokens)
    elif msg.stop_reason == "max_tokens" and not text:
        _finish(job, db, error="The summary ran too long. Try shorter instructions.",
                input_tokens=usage.input_tokens, output_tokens=usage.output_tokens)
    else:
        _finish(job, db, text=text, input_tokens=usage.input_tokens, output_tokens=usage.output_tokens)


def _friendly(e: Exception) -> str:
    try:
        import anthropic
    except ImportError:
        return str(e)
    if isinstance(e, anthropic.AuthenticationError):
        return "Anthropic didn't accept the API key. Check it in Settings > Claude."
    if isinstance(e, anthropic.PermissionDeniedError):
        return "This API key isn't allowed to do that. Check it in the Anthropic Console."
    if isinstance(e, anthropic.BadRequestError) and "credit" in str(e).lower():
        return "Your Anthropic credit balance is too low. Add credit in the Anthropic Console."
    if isinstance(e, anthropic.RateLimitError):
        return "Anthropic is rate limiting right now. Try again in a minute."
    if isinstance(e, anthropic.APIConnectionError):
        return "Couldn't reach Anthropic. Check the server's internet connection."
    return f"Claude request failed: {str(e)[:300]}"


def _finish(job: models.SummaryJob, db: Session, *, text: str | None = None, error: str | None = None,
            input_tokens: int = 0, output_tokens: int = 0) -> None:
    job.input_tokens, job.output_tokens = input_tokens, output_tokens
    job.cost_usd = cost_usd(job.model, input_tokens, output_tokens, job.mode or "batch")
    job.ended_at = datetime.datetime.utcnow()
    if job.study_guide_id:
        from . import study_guides

        job.status = "done" if text else "failed"
        job.error = "" if text else (error or "Claude didn't return a study guide")
        study_guides.finish(job, db, text)
        db.commit()
        return
    rec = db.get(models.Recording, job.recording_id) if job.recording_id else None
    if text:
        job.status = "done"
        if rec:
            rec.summary_md, rec.summary_status, rec.summary_edited = text.strip(), "done", False
    else:
        job.status, job.error = "failed", error or "Claude didn't return a summary"
        if rec:
            rec.summary_status = "failed" if not (rec.summary_md or "").strip() else "done"
    db.commit()


def check_job(job: models.SummaryJob, user: models.User, db: Session) -> None:
    """Look at one queued job's batch and save the result if it has ended."""
    client = _client(user.anthropic_api_key)
    batch = client.messages.batches.retrieve(job.batch_id)
    if batch.processing_status != "ended":
        return
    for item in client.messages.batches.results(job.batch_id):
        if item.custom_id != job.id:
            continue
        r = item.result
        if r.type == "succeeded":
            _save_message(job, r.message, db)
        elif r.type == "errored":
            _finish(job, db, error=f"Claude returned an error: {getattr(r.error.error, 'message', 'unknown')}")
        else:
            _finish(job, db, error="The request expired before Claude got to it. Press Summarize again."
                    if r.type == "expired" else "The request was canceled.")
        return
    _finish(job, db, error="Claude's result was missing.")


def check_all(db: Session) -> int:
    """Check every queued job. Returns how many are still waiting."""
    waiting = 0
    jobs = db.query(models.SummaryJob).filter(models.SummaryJob.status == "queued").all()
    for job in jobs:
        if (job.mode or "batch") == "standard":
            # Runs in its own thread. If the server restarted mid-request, it's gone.
            if job.created_at and datetime.datetime.utcnow() - job.created_at > datetime.timedelta(minutes=20):
                _finish(job, db, error="The summary was interrupted. Press Summarize again.")
            else:
                waiting += 1
            continue
        user = db.get(models.User, job.owner_id)
        if not user or not job.batch_id or not (user.anthropic_api_key or "").strip():
            _finish(job, db, error="The API key was removed before the summary finished.")
            continue
        try:
            check_job(job, user, db)
        except Exception:
            log.exception("Checking summary batch %s failed", job.batch_id)
        if job.status == "queued":
            waiting += 1
            # Batches expire after 24 hours.
            if job.created_at and datetime.datetime.utcnow() - job.created_at > datetime.timedelta(hours=25):
                _finish(job, db, error="Claude didn't finish within a day. Press Summarize again.")
                waiting -= 1
    return waiting
