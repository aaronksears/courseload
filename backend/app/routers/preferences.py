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
