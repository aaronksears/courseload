""""Explain it simpler": a plainer explanation or an analogy for a passage of a
lecture summary you select. One standard request that answers in a few seconds;
the summary (not the transcript) goes along so the answer fits the lecture."""
from __future__ import annotations

from sqlalchemy.orm import Session

from . import estimates, models, summaries

DEFAULT_MODEL = summaries.MODEL
MAX_PASSAGE = 4000
TOKENS_OUT = 1500  # a short answer plus Claude's thinking, for estimates

SYSTEM = """You help a university student understand their lecture notes.
Explain things accurately, in plain words, the way a patient tutor would. Never add facts that the notes don't support unless they're standard background, and say so if the passage looks garbled.
Answer in Markdown, in under 150 words, without a heading or a preamble."""

STYLES = {
    "simpler": "Explain the passage in <passage> more simply. Use everyday words, define any jargon, and break it into small steps if it's a process.",
    "analogy": "Give one vivid analogy from everyday life for the passage in <passage>, then say in one or two sentences where the analogy stops fitting.",
    "example": "Explain the passage in <passage> with one small concrete worked example, using made-up but realistic numbers or cases.",
}


EXCERPT = 3000  # characters of transcript on each side of a selected passage


def transcript_excerpt(rec: models.Recording, passage: str) -> str:
    """The part of the transcript around the passage (or its start, if it can't be found)."""
    text = summaries.transcript_text(rec)
    flat = " ".join(text.split())
    probe = " ".join(passage.split())[:60]
    at = flat.find(probe) if probe else -1
    if at < 0:
        return flat[: EXCERPT * 2]
    return flat[max(0, at - EXCERPT): at + len(passage) + EXCERPT]


def prompt(rec: models.Recording, db: Session, passage: str, style: str, source: str = "summary") -> str:
    klass = db.get(models.ClassModel, rec.class_id) if rec.class_id else None
    about = f"{klass.name}: " if klass else ""
    out = f"<lecture>{about}{rec.title or 'Untitled'} ({rec.date.isoformat()})</lecture>\n\n"
    if (rec.summary_md or "").strip():
        out += f"<notes>\n{rec.summary_md.strip()}\n</notes>\n\n"
    if source == "transcript":
        out += (f"<transcript_excerpt>\n{transcript_excerpt(rec, passage)}\n</transcript_excerpt>\n\n"
                "The passage is from the automatic lecture transcript, so it may be rambling or misheard; "
                "explain what the professor meant.\n\n")
    return out + f"<passage>\n{passage}\n</passage>\n\n{STYLES[style]}"


def estimate_tokens(rec: models.Recording, est: estimates.Estimator, source: str = "summary") -> dict:
    extra = EXCERPT * 2 if source == "transcript" else 0
    size = len(SYSTEM) + 500 + len(rec.summary_md or "") + extra  # 500: the question around the notes
    return {"input_tokens": est.tokens(size), "output_tokens": est.output("explain", TOKENS_OUT)}


def explain(rec: models.Recording, user: models.User, db: Session, passage: str, style: str,
            model: str | None, source: str = "summary") -> models.Explanation:
    passage = " ".join((passage or "").split())
    if not passage:
        raise summaries.SummaryError("Select some text first.")
    if len(passage) > MAX_PASSAGE:
        raise summaries.SummaryError("That's a lot of text. Select a paragraph or two.")
    if style not in STYLES:
        raise summaries.SummaryError("Pick simpler, analogy or example.")
    if source not in ("summary", "transcript"):
        source = "summary"
    model = model or user.summary_model or DEFAULT_MODEL
    params = {
        "model": model,
        "max_tokens": 8000,
        "system": SYSTEM,
        "messages": [{"role": "user", "content": prompt(rec, db, passage, style, source)}],
        "output_config": {"effort": "medium"},
    }
    text, job = summaries.ask_now(user, params, "explain", rec.title or "Untitled", rec.id, db)
    ex = models.Explanation(owner_id=user.id, recording_id=rec.id, passage=passage, style=style, answer_md=text,
                            source=source, model=model, cost_usd=job.cost_usd)
    db.add(ex)
    db.commit()
    return ex


def out(e: models.Explanation) -> dict:
    return {"id": e.id, "passage": e.passage, "style": e.style, "source": e.source or "summary", "answer_md": e.answer_md, "model": e.model,
            "cost_usd": e.cost_usd or 0, "created_at": e.created_at}
