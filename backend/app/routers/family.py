"""The family group (see app/family.py): who's in it, inviting, joining and leaving."""
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel
from sqlalchemy import func
from sqlalchemy.orm import Session

from .. import auth, family, models
from ..database import get_db
from .update import is_admin, require_admin

router = APIRouter(prefix="/api/family", tags=["family"])


class InviteIn(BaseModel):
    username: str


def _out(user: models.User, db: Session) -> dict:
    members = []
    rows = db.query(models.FamilyMember).filter(models.FamilyMember.owner_id == user.id) \
        .order_by(models.FamilyMember.created_at).all()
    for row in rows:
        person = db.get(models.User, row.member_id)
        if not person:
            continue
        spent = db.query(func.sum(models.SummaryJob.cost_usd)).filter(
            models.SummaryJob.owner_id == person.id, models.SummaryJob.billed_to == user.id).scalar()
        members.append({"id": row.id, "name": person.name, "username": person.username, "status": row.status,
                        "spent_usd": round(spent or 0, 6)})
    mine = db.query(models.FamilyMember).filter(models.FamilyMember.member_id == user.id).first()
    owner = db.get(models.User, mine.owner_id) if mine else None
    return {
        "can_invite": is_admin(user, db),
        "members": members,
        # The family this person is in, or has been invited to.
        "membership": {"id": mine.id, "owner_name": owner.name, "status": mine.status} if owner else None,
    }


@router.get("")
def get_family(current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    return _out(current_user, db)


@router.post("/invite")
def invite(payload: InviteIn, current_user: models.User = Depends(require_admin), db: Session = Depends(get_db)):
    username = payload.username.strip().lstrip("@").lower()
    person = db.query(models.User).filter(models.User.username == username).first()
    if not person:
        raise HTTPException(status_code=404, detail="There's no account with that username.")
    if person.id == current_user.id:
        raise HTTPException(status_code=400, detail="That's you.")
    if db.query(models.FamilyMember).filter(models.FamilyMember.member_id == person.id).first():
        raise HTTPException(status_code=409, detail=f"{person.name} is already in a family or has an invitation.")
    db.add(models.FamilyMember(owner_id=current_user.id, member_id=person.id, status=family.INVITED))
    db.commit()
    return _out(current_user, db)


@router.post("/accept")
def accept(current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    row = db.query(models.FamilyMember).filter(models.FamilyMember.member_id == current_user.id).first()
    if not row:
        raise HTTPException(status_code=404, detail="That invitation is gone.")
    row.status = family.JOINED
    db.commit()
    return _out(current_user, db)


@router.delete("/members/{row_id}")
def remove(row_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """The owner removes someone or cancels an invitation; a member leaves or declines one."""
    row = db.get(models.FamilyMember, row_id)
    if not row or current_user.id not in (row.owner_id, row.member_id):
        raise HTTPException(status_code=404, detail="Not found")
    family.end(row, db)
    return _out(current_user, db)
