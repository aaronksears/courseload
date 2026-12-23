"""The family group: people the app's owner shares their Claude key and Mac with.

A member's Claude requests use the owner's key (unless they save their own), and the
owner's Mac transcribes their recordings. Each person can also choose to share their schedule
with the group (see schedule.py). Everything else stays private to each account: nothing here
gives anyone access to another person's assignments, recordings or summaries.
"""
from typing import Optional

from sqlalchemy import and_, or_
from sqlalchemy.orm import Session

from . import models

INVITED, JOINED = "invited", "joined"


def _own_key(user: Optional[models.User]) -> str:
    return ((user.anthropic_api_key if user else "") or "").strip()


def owner_of(user: models.User, db: Session) -> Optional[models.User]:
    """Whose family this person has joined, if any."""
    row = db.query(models.FamilyMember).filter(
        models.FamilyMember.member_id == user.id, models.FamilyMember.status == JOINED).first()
    return db.get(models.User, row.owner_id) if row else None


def payer(user: models.User, db: Session) -> Optional[models.User]:
    """Whose Claude key this person's requests use: their own, or else the family owner's."""
    if _own_key(user):
        return user
    owner = owner_of(user, db)
    return owner if _own_key(owner) else None


def shared_key(user: models.User, db: Session) -> tuple[str, bool]:
    """The family owner's name and whether they have a key to share, even if this person uses their own."""
    owner = owner_of(user, db)
    return (owner.name, bool(_own_key(owner))) if owner else ("", False)


def api_key(user: models.User, db: Session) -> str:
    """The key to send this person's requests with, or "". Never return it to a browser."""
    return _own_key(payer(user, db))


def job_key(job: models.SummaryJob, db: Session) -> str:
    """The key a request was sent with. Only that account can fetch the result, so this
    still works after someone leaves the family or saves a key of their own."""
    return _own_key(db.get(models.User, job.billed_to or job.owner_id))


def billed_to(user: models.User):
    """Filter for the requests paid for with this person's key, whoever made them."""
    j = models.SummaryJob
    return or_(j.billed_to == user.id, and_(j.owner_id == user.id, or_(j.billed_to.is_(None), j.billed_to == "")))


def member_ids(user: models.User, db: Session) -> list[str]:
    """The people whose recordings this person's Mac transcribes, besides their own."""
    return [m for (m,) in db.query(models.FamilyMember.member_id).filter(
        models.FamilyMember.owner_id == user.id, models.FamilyMember.status == JOINED)]


def people(user: models.User, db: Session) -> list[models.User]:
    """Everyone else in this person's family group: the owner and all who have joined."""
    owner = owner_of(user, db) or user
    found = [db.get(models.User, i) for i in [owner.id, *member_ids(owner, db)] if i != user.id]
    return [p for p in found if p]


def _stop_sharing(user: Optional[models.User]) -> None:
    if user:
        user.share_classes = user.share_week = user.share_day = False


def end(row: models.FamilyMember, db: Session) -> None:
    """Take someone out of the family. Anything the owner's Mac was transcribing for them goes back in line."""
    for p in db.query(models.RecordingPart).filter(
        models.RecordingPart.owner_id == row.member_id, models.RecordingPart.claimed_by == row.owner_id,
        models.RecordingPart.status == "transcribing",
    ):
        p.status, p.progress, p.claimed_at, p.claimed_by = "waiting", 0, None, None
    owner = db.get(models.User, row.owner_id)
    _stop_sharing(db.get(models.User, row.member_id))
    db.delete(row)
    db.flush()
    if owner and not member_ids(owner, db):
        _stop_sharing(owner)  # so nobody added later sees it without being asked again
    db.commit()
