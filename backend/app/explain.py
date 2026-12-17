""""Explain it simpler": a plainer explanation or an analogy for a passage of a
lecture summary you select. One standard request that answers in a few seconds;
the summary (not the transcript) goes along so the answer fits the lecture."""
from __future__ import annotations

from sqlalchemy.orm import Session

from . import models, summaries

DEFAULT_MODEL = "claude-sonnet-5-5"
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


def prompt(rec: models.Recording, db: Session, passage: str, style: str) -> str:
    klass = db.get(models.ClassModel, rec.class_id) if rec.class_id else None
    about = f"{klass.name}: " if klass else ""
    return (
        f"<lecture>{about}{rec.title or 'Untitled'} ({rec.date.isoformat()})</lecture>\n\n"
        f"<notes>\n{(rec.summary_md or '').strip()}\n</notes>\n\n"
        f"<passage>\n{passage}\n</passage>\n\n"
        f"{STYLES[style]}"
    )


def estimate_tokens(rec: models.Recording) -> dict:
    return {"input_tokens": int(len(rec.summary_md or "") / 3.6) + 300, "output_tokens": TOKENS_OUT}


def explain(rec: models.Recording, user: models.User, db: Session, passage: str, style: str,
            model: str | None) -> models.Explanation:
    passage = " ".join((passage or "").split())
    if not passage:
        raise summaries.SummaryError("Select some text first.")
    if len(passage) > MAX_PASSAGE:
        raise summaries.SummaryError("That's a lot of text. Select a paragraph or two.")
    if style not in STYLES:
        raise summaries.SummaryError("Pick simpler, analogy or example.")
    model = model or user.summary_model or DEFAULT_MODEL
    params = {
        "model": model,
        "max_tokens": 8000,
        "system": SYSTEM,
        "messages": [{"role": "user", "content": prompt(rec, db, passage, style)}],
        "output_config": {"effort": "medium"},
    }
    text, job = summaries.ask_now(user, params, "explain", rec.title or "Untitled", rec.id, db)
    ex = models.Explanation(owner_id=user.id, recording_id=rec.id, passage=passage, style=style, answer_md=text,
                            model=model, cost_usd=job.cost_usd)
    db.add(ex)
    db.commit()
    return ex


def out(e: models.Explanation) -> dict:
    return {"id": e.id, "passage": e.passage, "style": e.style, "answer_md": e.answer_md, "model": e.model,
            "cost_usd": e.cost_usd or 0, "created_at": e.created_at}
