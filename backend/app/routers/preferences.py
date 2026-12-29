"""Settings kept on the server so every device you sign in on shares them."""
import json

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from .. import models, schemas, auth
from ..database import get_db

router = APIRouter(prefix="/api/preferences", tags=["preferences"])


def _palettes(user: models.User) -> list:
    try:
        return json.loads(user.custom_palettes or "[]")
    except ValueError:
        return []


@router.get("/palettes")
def get_palettes(current_user: models.User = Depends(auth.get_current_user)):
    return {"palettes": _palettes(current_user)}


@router.put("/palettes")
def save_palettes(
    payload: schemas.CustomPalettesIn,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    current_user.custom_palettes = json.dumps([p.model_dump() for p in payload.palettes])
    db.commit()
    return {"palettes": _palettes(current_user)}


def _glass(user: models.User) -> dict:
    try:
        return {"palettes": json.loads(user.glass_palettes or "[]")}
    except ValueError:
        return {"palettes": []}


@router.get("/glass-palettes")
def get_glass_palettes(current_user: models.User = Depends(auth.get_current_user)):
    return _glass(current_user)


@router.put("/glass-palettes")
def save_glass_palettes(
    payload: schemas.GlassPalettesIn,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    current_user.glass_palettes = json.dumps([p.model_dump() for p in payload.palettes])
    db.commit()
    return _glass(current_user)
