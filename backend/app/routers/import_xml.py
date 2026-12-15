import datetime

from defusedxml import ElementTree as DefusedET
from fastapi import APIRouter, Depends, File, HTTPException, UploadFile
from sqlalchemy.orm import Session

from .. import models, auth
from ..database import get_db
from .classes import get_owned_class

router = APIRouter(prefix="/api/import", tags=["import"])

ALLOWED_TYPES = {"homework", "reading", "exam", "project", "quiz", "other"}


def _text(el, tag, default=""):
    child = el.find(tag)
    if child is None or child.text is None:
        return default
    return child.text.strip()


def _parse_date(value: str, field_name: str):
    if not value:
        return None
    try:
        return datetime.date.fromisoformat(value.strip())
    except ValueError:
        raise HTTPException(status_code=400, detail=f"Invalid {field_name} '{value}'. Use YYYY-MM-DD.")


@router.post("/class/{class_id}/xml")
async def import_class_xml(
    class_id: str,
    file: UploadFile = File(...),
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    get_owned_class(class_id, db, current_user)

    raw = await file.read()
    try:
        root = DefusedET.fromstring(raw)
    except Exception:
        raise HTTPException(status_code=400, detail="Could not parse XML file. Check the file is valid XML.")

    nodes = root.findall(".//assignment")
    if not nodes:
        raise HTTPException(status_code=400, detail="No <assignment> elements found in the file.")

    created = []
    errors = []

    for idx, node in enumerate(nodes, start=1):
        name = _text(node, "name") or _text(node, "title")
        if not name:
            errors.append(f"Row {idx}: missing <name>, skipped.")
            continue

        due_date_raw = _text(node, "due_date")
        if not due_date_raw:
            errors.append(f"Row {idx} ('{name}'): missing <due_date>, skipped.")
            continue
        due_date = _parse_date(due_date_raw, "due_date")

        a_type = _text(node, "type", "homework").lower()
        if a_type not in ALLOWED_TYPES:
            a_type = "other"

        preferred_raw = _text(node, "preferred_due_date") or _text(node, "preferred_date")
        preferred_date = _parse_date(preferred_raw, "preferred_due_date") if preferred_raw else None

        assignment = models.Assignment(
            class_id=class_id,
            owner_id=current_user.id,
            title=name,
            type=a_type,
            description=_text(node, "description"),
            due_date=due_date,
            due_time=_text(node, "due_time"),
            preferred_date=preferred_date,
            scheduled_date=preferred_date or due_date,
            points=_text(node, "points"),
        )
        db.add(assignment)
        created.append(name)

    db.commit()
    return {"created": len(created), "titles": created, "errors": errors}
