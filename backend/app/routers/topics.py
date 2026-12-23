"""Lecture topics, the concept map, lecture links on assignments, "Explain it
simpler", and the Obsidian export."""
import datetime
import json
import re
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, Request, Response
from pydantic import BaseModel
from sqlalchemy.orm import Session

from .. import auth, explain, models, summaries, topics, vault
from ..database import get_db
from ..estimates import Estimator
from .recordings import _attachment, get_owned_recording

router = APIRouter(prefix="/api", tags=["topics"])


class ChoiceIn(BaseModel):
    model: Optional[str] = None
    mode: Optional[str] = None
    retag: bool = False  # class: tag every lecture again, not just new ones


def _owned_class(class_id: str, db: Session, user: models.User) -> models.ClassModel:
    k = db.query(models.ClassModel).filter(models.ClassModel.id == class_id, models.ClassModel.owner_id == user.id).first()
    if not k:
        raise HTTPException(status_code=404, detail="Class not found")
    return k


def _owned_assignment(assignment_id: str, db: Session, user: models.User) -> models.Assignment:
    a = db.query(models.Assignment).filter(models.Assignment.id == assignment_id,
                                           models.Assignment.owner_id == user.id).first()
    if not a:
        raise HTTPException(status_code=404, detail="Assignment not found")
    return a


def _bad(e: Exception):
    raise HTTPException(status_code=400, detail=str(e))


def _last_error(db: Session, rec_ids: list[str]) -> str:
    if not rec_ids:
        return ""
    j = db.query(models.SummaryJob).filter(models.SummaryJob.recording_id.in_(rec_ids), models.SummaryJob.kind == "topics") \
        .order_by(models.SummaryJob.created_at.desc()).first()
    return j.error if j and j.status == "failed" else ""


def _check_queued(db: Session, user: models.User, rec_ids: list[str]) -> None:
    """Look at Claude's batches now instead of waiting for the background check."""
    if not rec_ids or not (user.anthropic_api_key or "").strip():
        return
    jobs = db.query(models.SummaryJob).filter(models.SummaryJob.recording_id.in_(rec_ids),
                                              models.SummaryJob.status == "queued").all()
    for job in jobs:
        if (job.mode or "batch") == "batch" and job.batch_id:
            try:
                summaries.check_job(job, user, db)
            except Exception:
                pass


# ---------- one lecture ----------

def _recording_topics(rec: models.Recording, db: Session) -> dict:
    tags = sorted(rec.topic_tags, key=lambda g: (-(g.emphasis or 0), g.position or 0))
    tin, tout = topics.estimate_tokens(rec, Estimator(db.get(models.User, rec.owner_id), db))
    return {
        "status": rec.topics_status or "none",
        "tags": [topics.tag_out(g) for g in tags],
        "estimate": {"input_tokens": tin, "output_tokens": tout},
        "error": _last_error(db, [rec.id]) if rec.topics_status == "failed" else "",
        "class_id": rec.class_id,
    }


@router.get("/recordings/{recording_id}/topics")
def recording_topics(recording_id: str, current_user: models.User = Depends(auth.get_current_user),
                     db: Session = Depends(get_db)):
    return _recording_topics(get_owned_recording(recording_id, db, current_user), db)


@router.post("/recordings/{recording_id}/topics")
def tag_recording(recording_id: str, payload: ChoiceIn, current_user: models.User = Depends(auth.get_current_user),
                  db: Session = Depends(get_db)):
    rec = get_owned_recording(recording_id, db, current_user)
    try:
        summaries.start_topics([rec], current_user, db, payload.model, payload.mode)
    except summaries.SummaryError as e:
        _bad(e)
    db.refresh(rec)
    return _recording_topics(rec, db)


@router.post("/recordings/{recording_id}/topics/check")
def check_recording_topics(recording_id: str, current_user: models.User = Depends(auth.get_current_user),
                           db: Session = Depends(get_db)):
    rec = get_owned_recording(recording_id, db, current_user)
    _check_queued(db, current_user, [rec.id])
    db.refresh(rec)
    return _recording_topics(rec, db)


@router.delete("/recordings/{recording_id}/topics/{topic_id}")
def untag_recording(recording_id: str, topic_id: str, current_user: models.User = Depends(auth.get_current_user),
                    db: Session = Depends(get_db)):
    rec = get_owned_recording(recording_id, db, current_user)
    for g in list(rec.topic_tags):
        if g.topic_id == topic_id:
            rec.topic_tags.remove(g)
    for p in list(rec.topic_pairs):
        if topic_id in (p.a_id, p.b_id):
            rec.topic_pairs.remove(p)
    topics.prune(db, current_user.id)
    db.commit()
    db.refresh(rec)
    return _recording_topics(rec, db)


# ---------- a class ----------

def _class_recordings(db: Session, user: models.User, class_id: Optional[str]) -> list[models.Recording]:
    return db.query(models.Recording).filter(models.Recording.owner_id == user.id,
                                             models.Recording.class_id == class_id).all()


def _class_out(db: Session, user: models.User, class_id: Optional[str]) -> dict:
    recs = _class_recordings(db, user, class_id)
    with_text = [r for r in recs if any(p.lines for p in r.parts)]
    untagged = [r for r in with_text if not r.topic_tags and r.topics_status != "queued"]
    queued = [r for r in recs if r.topics_status == "queued"]
    est = Estimator(user, db)
    ready = [r for r in with_text if r.topics_status != "queued"]
    sizes = {r.id: topics.estimate_tokens(r, est) for r in ready}
    est_new = summaries.topics_estimate(untagged, sizes)
    est_all = summaries.topics_estimate(ready, sizes)
    return {
        **topics.overview(db, user.id, class_id),
        "transcribed": len(with_text),
        "untagged": len(untagged),
        "queued": len(queued),
        "estimate_new": {k: est_new[k] for k in ("input_tokens", "output_tokens", "count")},
        "estimate_all": {k: est_all[k] for k in ("input_tokens", "output_tokens", "count")},
        "error": _last_error(db, [r.id for r in recs if r.topics_status == "failed"]),
    }


@router.get("/classes/{class_id}/topics")
def class_topics(class_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    _owned_class(class_id, db, current_user)
    return _class_out(db, current_user, class_id)


@router.post("/classes/{class_id}/topics")
def tag_class(class_id: str, payload: ChoiceIn, current_user: models.User = Depends(auth.get_current_user),
              db: Session = Depends(get_db)):
    _owned_class(class_id, db, current_user)
    recs = [r for r in _class_recordings(db, current_user, class_id) if any(p.lines for p in r.parts)]
    if not payload.retag:
        recs = [r for r in recs if not r.topic_tags]
    try:
        summaries.start_topics(sorted(recs, key=lambda r: r.date), current_user, db, payload.model, payload.mode)
    except summaries.SummaryError as e:
        _bad(e)
    return _class_out(db, current_user, class_id)


@router.post("/classes/{class_id}/topics/check")
def check_class_topics(class_id: str, current_user: models.User = Depends(auth.get_current_user),
                       db: Session = Depends(get_db)):
    _owned_class(class_id, db, current_user)
    recs = _class_recordings(db, current_user, class_id)
    _check_queued(db, current_user, [r.id for r in recs if r.topics_status == "queued"])
    return _class_out(db, current_user, class_id)


class TopicIn(BaseModel):
    name: Optional[str] = None
    description: Optional[str] = None


@router.patch("/topics/{topic_id}")
def edit_topic(topic_id: str, payload: TopicIn, current_user: models.User = Depends(auth.get_current_user),
               db: Session = Depends(get_db)):
    """Rename a topic. Renaming it to another topic's name merges the two."""
    t = db.query(models.Topic).filter(models.Topic.id == topic_id, models.Topic.owner_id == current_user.id).first()
    if not t:
        raise HTTPException(status_code=404, detail="Topic not found")
    if payload.description is not None:
        t.description = payload.description.strip()[:400]
    merged_into = None
    if payload.name is not None:
        name = topics.clean_name(payload.name)
        if not name:
            raise HTTPException(status_code=400, detail="Give the topic a name.")
        other = db.query(models.Topic).filter(models.Topic.owner_id == current_user.id, models.Topic.class_id == t.class_id,
                                              models.Topic.key == topics.key_for(name), models.Topic.id != t.id).first()
        if other:
            _merge(db, t, other)
            merged_into = other.id
        else:
            t.name, t.key = name, topics.key_for(name)
    db.commit()
    return {"ok": True, "id": merged_into or t.id, "merged": bool(merged_into)}


def _merge(db: Session, src: models.Topic, dst: models.Topic) -> None:
    for g in list(src.tags):
        dup = next((x for x in dst.tags if x.recording_id == g.recording_id), None)
        if dup:
            dup.emphasis = max(dup.emphasis or 0, g.emphasis or 0)
            dup.minutes = (dup.minutes or 0) + (g.minutes or 0)
            dup.exam = dup.exam or g.exam
            dup.moments = json.dumps(sorted(topics.moments_of(dup) + topics.moments_of(g), key=lambda m: m["t"])[:6])
            db.delete(g)
        else:
            g.topic_id = dst.id
    for p in db.query(models.TopicPair).filter((models.TopicPair.a_id == src.id) | (models.TopicPair.b_id == src.id)):
        a = dst.id if p.a_id == src.id else p.a_id
        b = dst.id if p.b_id == src.id else p.b_id
        if a == b:
            db.delete(p)
        else:
            p.a_id, p.b_id = sorted((a, b))
    for at in db.query(models.AssignmentTopic).filter(models.AssignmentTopic.topic_id == src.id):
        at.topic_id = dst.id
    if src.description and not dst.description:
        dst.description = src.description
    db.flush()
    db.delete(src)


# ---------- assignments ----------

@router.get("/assignments/{assignment_id}/lectures")
def assignment_lectures(assignment_id: str, current_user: models.User = Depends(auth.get_current_user),
                        db: Session = Depends(get_db)):
    a = _owned_assignment(assignment_id, db, current_user)
    out = topics.lecture_links(db, a)
    cls_topics = [t for t in topics.class_topics(db, current_user.id, a.class_id) if t.tags]
    tin, tout = topics.match_tokens(a, cls_topics, Estimator(current_user, db))
    out["estimate"] = {"input_tokens": tin, "output_tokens": tout}
    return out


class PickIn(BaseModel):
    topic_id: str


@router.post("/assignments/{assignment_id}/topics")
def pick_topic(assignment_id: str, payload: PickIn, current_user: models.User = Depends(auth.get_current_user),
               db: Session = Depends(get_db)):
    a = _owned_assignment(assignment_id, db, current_user)
    t = db.query(models.Topic).filter(models.Topic.id == payload.topic_id, models.Topic.owner_id == current_user.id).first()
    if not t:
        raise HTTPException(status_code=404, detail="Topic not found")
    db.query(models.AssignmentTopic).filter(models.AssignmentTopic.assignment_id == a.id,
                                            models.AssignmentTopic.topic_id == t.id).delete()
    db.add(models.AssignmentTopic(assignment_id=a.id, topic_id=t.id, source="manual"))
    db.commit()
    return assignment_lectures(assignment_id, current_user, db)


@router.delete("/assignments/{assignment_id}/topics/{topic_id}")
def drop_topic(assignment_id: str, topic_id: str, current_user: models.User = Depends(auth.get_current_user),
               db: Session = Depends(get_db)):
    """Take a topic off an assignment. Automatic matches stay hidden afterwards."""
    a = _owned_assignment(assignment_id, db, current_user)
    db.query(models.AssignmentTopic).filter(models.AssignmentTopic.assignment_id == a.id,
                                            models.AssignmentTopic.topic_id == topic_id).delete()
    db.add(models.AssignmentTopic(assignment_id=a.id, topic_id=topic_id, source="hidden"))
    db.commit()
    return assignment_lectures(assignment_id, current_user, db)


class MatchIn(BaseModel):
    model: Optional[str] = None


@router.post("/assignments/{assignment_id}/lectures/match")
def match_with_claude(assignment_id: str, payload: MatchIn, current_user: models.User = Depends(auth.get_current_user),
                      db: Session = Depends(get_db)):
    """Ask Claude which of the class's topics fit the assignment (a few hundredths of a cent with Haiku)."""
    a = _owned_assignment(assignment_id, db, current_user)
    cls_topics = [t for t in topics.class_topics(db, current_user.id, a.class_id) if t.tags]
    if not cls_topics:
        raise HTTPException(status_code=400, detail="Tag this class's lectures with topics first.")
    params = {
        "model": payload.model or "claude-haiku-5-5",
        "max_tokens": 4000,
        "messages": [{"role": "user", "content": topics.match_prompt(a, cls_topics)}],
        "output_config": {"effort": "low", "format": {"type": "json_schema", "schema": topics.MATCH_SCHEMA}},
    }
    try:
        text, _ = summaries.ask_now(current_user, params, "match", a.title, None, db)
    except summaries.SummaryError as e:
        _bad(e)
    try:
        names = json.loads(text).get("topics") or []
    except (ValueError, AttributeError):
        names = []
    by_key = {t.key: t for t in cls_topics}
    db.query(models.AssignmentTopic).filter(models.AssignmentTopic.assignment_id == a.id,
                                            models.AssignmentTopic.source == "claude").delete()
    have = {x.topic_id for x in db.query(models.AssignmentTopic).filter(models.AssignmentTopic.assignment_id == a.id)}
    found = 0
    for n in names[:6]:
        t = by_key.get(topics.key_for(n))
        if t and t.id not in have:
            db.add(models.AssignmentTopic(assignment_id=a.id, topic_id=t.id, source="claude"))
            have.add(t.id)
            found += 1
    db.commit()
    out = assignment_lectures(assignment_id, current_user, db)
    out["matched"] = found
    return out


# ---------- explain it simpler ----------

class ExplainIn(BaseModel):
    passage: str
    style: str = "simpler"
    model: Optional[str] = None
    source: str = "summary"  # summary or transcript


@router.get("/recordings/{recording_id}/explanations")
def list_explanations(recording_id: str, current_user: models.User = Depends(auth.get_current_user),
                      db: Session = Depends(get_db)):
    rec = get_owned_recording(recording_id, db, current_user)
    est = Estimator(current_user, db)
    return {"items": [explain.out(e) for e in rec.explanations], "estimate": explain.estimate_tokens(rec, est),
            "estimate_transcript": explain.estimate_tokens(rec, est, "transcript"),
            "model": current_user.summary_model or explain.DEFAULT_MODEL}


@router.post("/recordings/{recording_id}/explain")
def explain_passage(recording_id: str, payload: ExplainIn, current_user: models.User = Depends(auth.get_current_user),
                    db: Session = Depends(get_db)):
    rec = get_owned_recording(recording_id, db, current_user)
    try:
        ex = explain.explain(rec, current_user, db, payload.passage, payload.style, payload.model, payload.source)
    except summaries.SummaryError as e:
        _bad(e)
    return explain.out(ex)


@router.delete("/explanations/{explanation_id}")
def delete_explanation(explanation_id: str, current_user: models.User = Depends(auth.get_current_user),
                       db: Session = Depends(get_db)):
    e = db.query(models.Explanation).filter(models.Explanation.id == explanation_id,
                                            models.Explanation.owner_id == current_user.id).first()
    if not e:
        raise HTTPException(status_code=404, detail="Not found")
    db.delete(e)
    db.commit()
    return {"ok": True}


# ---------- Obsidian ----------

def _base_url(request: Request) -> str:
    proto = request.headers.get("x-forwarded-proto") or request.url.scheme
    host = request.headers.get("x-forwarded-host") or request.headers.get("host") or request.url.netloc
    return f"{proto}://{host}"


def _zip_response(v: vault.Vault, name: str) -> Response:
    if not v.files:
        raise HTTPException(status_code=404, detail="There are no transcribed lectures to export yet.")
    return Response(v.zip_bytes(), media_type="application/zip", headers=_attachment(name))


@router.get("/classes/{class_id}/obsidian.zip")
def class_vault(class_id: str, request: Request, transcripts: bool = False,
                current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    k = _owned_class(class_id, db, current_user)
    v = vault.build(db, current_user, [k.id], _base_url(request), transcripts)
    return _zip_response(v, f"{k.name} - Obsidian.zip")


@router.get("/obsidian/sync")
def vault_sync(request: Request, transcripts: bool = False, since: str = "",
               current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """Every note of the vault as text, for the Mac app to keep a folder up to date.
    Pass the last stamp as `since`; if nothing changed, the notes aren't sent again."""
    import hashlib

    ids = [k.id for k in db.query(models.ClassModel).filter(models.ClassModel.owner_id == current_user.id)
           .order_by(models.ClassModel.name)] + [None]
    v = vault.build(db, current_user, ids, _base_url(request), transcripts)
    h = hashlib.sha256()
    for path in sorted(v.files):
        h.update(path.encode() + b"\0" + v.files[path].encode() + b"\0")
    stamp = h.hexdigest()[:32]
    if since and since == stamp:
        return {"stamp": stamp, "changed": False}
    return {"stamp": stamp, "changed": True, "files": v.files}


@router.get("/obsidian.zip")
def full_vault(request: Request, transcripts: bool = False, term: Optional[str] = None,
               current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    q = db.query(models.ClassModel).filter(models.ClassModel.owner_id == current_user.id)
    if term:
        q = q.filter(models.ClassModel.term == term)
    ids = [k.id for k in q.order_by(models.ClassModel.name)]
    if not term:
        ids.append(None)
    v = vault.build(db, current_user, ids, _base_url(request), transcripts)
    label = re.sub(r"[^\w -]", "", term or "").strip() or datetime.date.today().isoformat()
    return _zip_response(v, f"CourseLoad vault {label}.zip")
