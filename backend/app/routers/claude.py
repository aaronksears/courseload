"""Claude settings, lecture summaries, and the usage and credit page."""
import datetime
import time
from collections import defaultdict
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import or_
from sqlalchemy.orm import Session

from .. import auth, family, models, study_guides, summaries
from ..database import get_db
from ..estimates import Estimator
from .recordings import _recording_out, get_owned_recording

router = APIRouter(prefix="/api", tags=["claude"])


class ClaudeSettingsIn(BaseModel):
    api_key: Optional[str] = None  # "" removes it; left out = unchanged
    summary_instructions: Optional[str] = None  # "" = back to the default
    credit_warn_below: Optional[float] = Field(default=None, ge=0)
    summary_model: Optional[str] = None
    summary_mode: Optional[str] = None
    auto_topics: Optional[bool] = None


def _key_hint(key: str) -> str:
    key = (key or "").strip()
    return f"…{key[-4:]}" if len(key) > 8 else ""


def _settings_out(user: models.User, db: Session) -> dict:
    payer = family.payer(user, db)
    family_owner, family_has_key = family.shared_key(user, db)
    return {
        "has_key": payer is not None,
        # The name of the family member whose key is used. The key itself, even its ending, stays theirs.
        "shared_key_from": payer.name if payer and payer.id != user.id else "",
        # So a member with their own key knows whose key it replaces.
        "family_owner": family_owner,
        "family_has_key": family_has_key,
        "key_hint": _key_hint(user.anthropic_api_key),
        "summary_instructions": user.summary_instructions or "",
        "default_instructions": summaries.DEFAULT_INSTRUCTIONS,
        "credit_warn_below": user.credit_warn_below if user.credit_warn_below is not None else 2.0,
        "model": user.summary_model or summaries.MODEL,
        "mode": user.summary_mode or summaries.DEFAULT_MODE,
        "auto_topics": user.auto_topics is not False,
        "models": [{"id": k, **v} for k, v in summaries.MODELS.items()],
        # For the study guide page, which adds up the lectures and materials you tick.
        "guide_estimate": study_guides.base_estimate(Estimator(user, db)),
        "modes": [{"id": k, "name": v["name"], "blurb": v["blurb"]} for k, v in summaries.MODES.items()],
    }


@router.get("/claude/settings")
def get_settings(current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    return _settings_out(current_user, db)


# Anthropic's list of newer models for each account: (when it was fetched, the key's hint, models).
_new_models: dict = {}
NEW_MODELS_EVERY = 12 * 3600


@router.get("/claude/new-models")
def new_models(current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """Models Anthropic has released that this version of CourseLoad doesn't have. Asks for
    Anthropic's model list with the user's key: it's free and sends nothing of theirs."""
    key = family.api_key(current_user, db)
    if not key:
        return {"models": []}
    saved = _new_models.get(current_user.id)
    if saved and saved[1] == _key_hint(key) and time.monotonic() - saved[0] < NEW_MODELS_EVERY:
        return {"models": saved[2]}
    try:
        client = summaries._client(key).with_options(timeout=8.0, max_retries=0)
        found = summaries.newer_models(client.models.list(limit=100))
    except Exception:  # only a notice, so never show an error for it
        return {"models": []}
    _new_models[current_user.id] = (time.monotonic(), _key_hint(key), found)
    return {"models": found}


@router.put("/claude/settings")
def save_settings(payload: ClaudeSettingsIn, current_user: models.User = Depends(auth.get_current_user),
                  db: Session = Depends(get_db)):
    if payload.api_key is not None:
        key = payload.api_key.strip()
        if key and not key.startswith("sk-ant-"):
            raise HTTPException(status_code=400, detail="That doesn't look like an Anthropic API key (they start with sk-ant-).")
        current_user.anthropic_api_key = key
    if payload.summary_instructions is not None:
        text = payload.summary_instructions.strip()
        current_user.summary_instructions = "" if text == summaries.DEFAULT_INSTRUCTIONS.strip() else text
    if payload.credit_warn_below is not None:
        current_user.credit_warn_below = payload.credit_warn_below
    if payload.summary_model is not None:
        if payload.summary_model not in summaries.MODELS:
            raise HTTPException(status_code=400, detail="Pick one of the listed models.")
        current_user.summary_model = payload.summary_model
    if payload.auto_topics is not None:
        current_user.auto_topics = payload.auto_topics
    if payload.summary_mode is not None:
        if payload.summary_mode not in summaries.MODES:
            raise HTTPException(status_code=400, detail="Pick batch or standard.")
        current_user.summary_mode = payload.summary_mode
    db.commit()
    return _settings_out(current_user, db)


# ---------- summaries ----------

class SummarizeIn(BaseModel):
    instructions: Optional[str] = None  # one-off instructions for this recording
    model: Optional[str] = None  # left out = the account default
    mode: Optional[str] = None  # batch or standard; left out = the account default
    with_topics: Optional[bool] = None  # also tag topics; left out = the account default


@router.get("/recordings/{recording_id}/summary/estimate")
def summary_estimate(recording_id: str, current_user: models.User = Depends(auth.get_current_user),
                     db: Session = Depends(get_db)):
    rec = get_owned_recording(recording_id, db, current_user)
    model, mode = summaries.choice_for(current_user, None, None)
    from .. import topics
    est = Estimator(current_user, db)
    tin, tout = topics.estimate_tokens(rec, est)
    return {**summaries.estimate(rec, est, model, mode), "model": model, "mode": mode,
            "topics": {"input_tokens": tin, "output_tokens": tout, "status": rec.topics_status or "none",
                       "auto": current_user.auto_topics is not False},
            "instructions_source": summaries.instructions_source(rec, current_user, db), "instructions": summaries.instructions_for(rec, current_user, db,
                                                                                 rec.summary_instructions)}


@router.post("/recordings/{recording_id}/summarize")
def summarize(recording_id: str, payload: SummarizeIn, current_user: models.User = Depends(auth.get_current_user),
              db: Session = Depends(get_db)):
    rec = get_owned_recording(recording_id, db, current_user)
    try:
        summaries.start(rec, current_user, db, payload.instructions, payload.model, payload.mode, payload.with_topics)
    except summaries.SummaryError as e:
        raise HTTPException(status_code=400, detail=str(e))
    db.refresh(rec)
    return _recording_out(rec)


@router.post("/recordings/{recording_id}/summary/check")
def check_summary(recording_id: str, current_user: models.User = Depends(auth.get_current_user),
                  db: Session = Depends(get_db)):
    """Check now instead of waiting for the next background check."""
    rec = get_owned_recording(recording_id, db, current_user)
    jobs = db.query(models.SummaryJob).filter(models.SummaryJob.recording_id == rec.id,
                                              models.SummaryJob.status == "queued").all()
    for job in jobs:
        if (job.mode or "batch") != "batch" or not family.job_key(job, db):
            continue
        try:
            summaries.check_job(job, db)
        except Exception:
            pass
    db.refresh(rec)
    return _recording_out(rec)


@router.get("/recordings/{recording_id}/summary/jobs")
def summary_jobs(recording_id: str, current_user: models.User = Depends(auth.get_current_user),
                 db: Session = Depends(get_db)):
    rec = get_owned_recording(recording_id, db, current_user)
    jobs = db.query(models.SummaryJob).filter(models.SummaryJob.recording_id == rec.id,
                                              or_(models.SummaryJob.kind == "summary", models.SummaryJob.kind.is_(None))) \
        .order_by(models.SummaryJob.created_at.desc()).all()
    return [_job_out(j) for j in jobs]


# ---------- usage and credit ----------

def _job_out(j: models.SummaryJob) -> dict:
    return {
        "id": j.id, "kind": "study_guide" if j.study_guide_id else (j.kind or "summary"), "recording_id": j.recording_id, "study_guide_id": j.study_guide_id,
        "recording_title": j.recording_title, "model": j.model,
        "mode": j.mode or "batch", "status": j.status, "error": j.error or "", "input_tokens": j.input_tokens or 0,
        "output_tokens": j.output_tokens or 0, "cost_usd": j.cost_usd or 0.0, "created_at": j.created_at,
        "ended_at": j.ended_at,
    }


class TopUpIn(BaseModel):
    amount_usd: float = Field(gt=0, le=10000)
    date: datetime.date
    note: str = ""


@router.get("/claude/usage")
def usage(current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    jobs = db.query(models.SummaryJob).filter(models.SummaryJob.owner_id == current_user.id) \
        .order_by(models.SummaryJob.created_at.desc()).all()
    topups = db.query(models.CreditTopUp).filter(models.CreditTopUp.owner_id == current_user.id) \
        .order_by(models.CreditTopUp.date.desc(), models.CreditTopUp.created_at.desc()).all()
    # On your own key, "spent" is everything it paid for, your family's requests included.
    # On someone else's, it's what your own requests cost them, and your credit isn't touched.
    billed = db.query(models.SummaryJob).filter(family.billed_to(current_user)).all()
    payer = family.payer(current_user, db)
    shared = payer is not None and payer.id != current_user.id
    counted = jobs if shared else billed
    spent = round(sum(j.cost_usd or 0 for j in counted), 6)
    by_person = defaultdict(lambda: {"spent_usd": 0.0, "requests": 0})
    for j in billed:
        if j.owner_id != current_user.id:
            by_person[j.owner_id]["spent_usd"] += j.cost_usd or 0
            by_person[j.owner_id]["requests"] += 1
    people = {u.id: u.name for u in db.query(models.User).filter(models.User.id.in_(list(by_person)))} if by_person else {}
    added = round(sum(t.amount_usd for t in topups), 2)
    by_month = defaultdict(lambda: {"cost_usd": 0.0, "input_tokens": 0, "output_tokens": 0, "summaries": 0})
    for j in counted:
        if j.status != "done" and not j.cost_usd:
            continue
        m = by_month[(j.created_at or datetime.datetime.utcnow()).strftime("%Y-%m")]
        m["cost_usd"] += j.cost_usd or 0
        m["input_tokens"] += j.input_tokens or 0
        m["output_tokens"] += j.output_tokens or 0
        m["summaries"] += 1
    warn_below = current_user.credit_warn_below if current_user.credit_warn_below is not None else 2.0
    remaining = round(added - sum(j.cost_usd or 0 for j in billed), 4) if topups else None
    done = [j for j in jobs if j.status == "done" and (j.kind or "summary") == "summary" and not j.study_guide_id]
    return {
        "jobs": [_job_out(j) for j in jobs],
        "topups": [{"id": t.id, "amount_usd": t.amount_usd, "date": t.date, "note": t.note or ""} for t in topups],
        "spent_usd": spent,
        "shared_key_from": payer.name if shared else "",
        # Totals only: what they asked about stays private to them.
        "family": [{"name": people.get(k, "Someone"), **v, "spent_usd": round(v["spent_usd"], 6)}
                   for k, v in by_person.items()],
        "added_usd": added,
        "remaining_usd": remaining,
        "warn_below": warn_below,
        "low": remaining is not None and remaining < warn_below,
        "average_cost_usd": round(sum(j.cost_usd for j in done) / len(done), 6) if done else None,
        "input_tokens": sum(j.input_tokens or 0 for j in counted),
        "output_tokens": sum(j.output_tokens or 0 for j in counted),
        "by_month": [{"month": k, **v} for k, v in sorted(by_month.items())],
    }


@router.post("/claude/topups")
def add_topup(payload: TopUpIn, current_user: models.User = Depends(auth.get_current_user),
              db: Session = Depends(get_db)):
    t = models.CreditTopUp(owner_id=current_user.id, amount_usd=round(payload.amount_usd, 2), date=payload.date,
                           note=payload.note.strip()[:200])
    db.add(t)
    db.commit()
    return {"id": t.id, "amount_usd": t.amount_usd, "date": t.date, "note": t.note}


@router.delete("/claude/topups/{topup_id}")
def delete_topup(topup_id: str, current_user: models.User = Depends(auth.get_current_user),
                 db: Session = Depends(get_db)):
    t = db.get(models.CreditTopUp, topup_id)
    if not t or t.owner_id != current_user.id:
        raise HTTPException(status_code=404, detail="Not found")
    db.delete(t)
    db.commit()
    return {"ok": True}
