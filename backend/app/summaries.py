"""Lecture summaries with Claude, through the Message Batches API (half price).

A summary is only ever started by the user pressing Summarize. The request goes
into a batch; a background loop checks pending batches every minute and saves
the summary, the token counts and the cost when Claude is done (usually a few
minutes, at most 24 hours).
"""
from __future__ import annotations

import datetime
import json
import logging

from sqlalchemy.orm import Session

from . import models
from .transcript_export import clock, part_offsets, speaker_label

log = logging.getLogger("homework_tracker.summaries")

MODEL = "claude-sonnet-5-5"
MAX_TOKENS = 16000  # includes Claude's thinking

# Dollars per million tokens with the Batches API discount (half the normal price).
BATCH_PRICES = {
    "claude-sonnet-5-5": {"input": 1.00, "output": 5.00},
}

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


def cost_usd(model: str, input_tokens: int, output_tokens: int) -> float:
    p = BATCH_PRICES.get(model, BATCH_PRICES[MODEL])
    return round(input_tokens / 1e6 * p["input"] + output_tokens / 1e6 * p["output"], 6)


def estimate(rec: models.Recording) -> dict:
    """Rough cost before sending: ~1.3 tokens per word plus the prompt, ~4k tokens out."""
    words = sum(p.words or 0 for p in rec.parts)
    tokens_in = int(words * 1.3) + 600
    tokens_out = 4000
    return {"input_tokens": tokens_in, "output_tokens": tokens_out, "cost_usd": cost_usd(MODEL, tokens_in, tokens_out)}


def _client(api_key: str):
    import anthropic  # imported here so the app starts without it until summaries are used

    return anthropic.Anthropic(api_key=api_key, max_retries=2, timeout=60.0)


def start(rec: models.Recording, user: models.User, db: Session, custom_instructions: str | None = None) -> models.SummaryJob:
    if not (user.anthropic_api_key or "").strip():
        raise SummaryError("Add your Anthropic API key in Settings > Claude first.")
    if not any(p.lines for p in rec.parts):
        raise SummaryError("This recording has no transcript yet.")
    if rec.summary_status == "queued":
        raise SummaryError("A summary is already on its way.")
    instructions = instructions_for(rec, user, db, custom_instructions)
    prompt = build_prompt(rec, user, db, instructions)
    job = models.SummaryJob(owner_id=user.id, recording_id=rec.id, recording_title=rec.title, model=MODEL,
                            instructions=instructions)
    db.add(job)
    db.flush()
    try:
        batch = _client(user.anthropic_api_key).messages.batches.create(requests=[{
            "custom_id": job.id,
            "params": {
                "model": MODEL,
                "max_tokens": MAX_TOKENS,
                "system": SYSTEM,
                "messages": [{"role": "user", "content": prompt}],
            },
        }])
    except Exception as e:
        db.rollback()
        raise SummaryError(_friendly(e))
    job.batch_id = batch.id
    rec.summary_status = "queued"
    rec.summary_instructions = custom_instructions.strip() if custom_instructions and custom_instructions.strip() else ""
    db.commit()
    return job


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
    job.cost_usd = cost_usd(job.model, input_tokens, output_tokens)
    job.ended_at = datetime.datetime.utcnow()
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
            msg = r.message
            usage = msg.usage
            text = "".join(b.text for b in msg.content if getattr(b, "type", "") == "text")
            if msg.stop_reason == "refusal":
                _finish(job, db, error="Claude declined to summarize this recording.",
                        input_tokens=usage.input_tokens, output_tokens=usage.output_tokens)
            elif msg.stop_reason == "max_tokens" and not text:
                _finish(job, db, error="The summary ran too long. Try shorter instructions.",
                        input_tokens=usage.input_tokens, output_tokens=usage.output_tokens)
            else:
                _finish(job, db, text=text, input_tokens=usage.input_tokens, output_tokens=usage.output_tokens)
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
