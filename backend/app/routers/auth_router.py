import os

from fastapi import APIRouter, Depends, HTTPException, Request, Response
from sqlalchemy.orm import Session

from .. import models, schemas, auth
from ..database import get_db

router = APIRouter(prefix="/api/auth", tags=["auth"])

COOKIE_MAX_AGE = 60 * 60 * 24 * 30  # 30 days
MIN_PASSWORD = 8  # for new passwords only; shorter ones made earlier still sign in


def registration_open(db: Session) -> bool:
    """Whether a new account can be made. Off unless ALLOW_REGISTRATION is on, except
    that a new install can always make its first account."""
    if os.environ.get("ALLOW_REGISTRATION", "").strip().lower() in ("1", "true", "yes", "on"):
        return True
    return db.query(models.User.id).first() is None


def _is_https(request: Request) -> bool:
    # The tunnel talks plain HTTP to the app and passes on what the browser used.
    proto = request.headers.get("x-forwarded-proto") or request.url.scheme
    return proto.split(",")[0].strip().lower() == "https"


def set_session_cookie(request: Request, response: Response, user_id: str):
    token = auth.create_access_token(user_id)
    response.set_cookie(
        key=auth.COOKIE_NAME,
        value=token,
        httponly=True,
        samesite="lax",
        secure=_is_https(request),  # plain HTTP at home still has to work
        max_age=COOKIE_MAX_AGE,
        path="/",
    )


@router.get("/registration")
def registration_status(db: Session = Depends(get_db)):
    """Public: lets the sign-in page show or hide "Create an account"."""
    return {"open": registration_open(db)}


@router.post("/register", response_model=schemas.UserOut)
def register(payload: schemas.RegisterIn, request: Request, response: Response, db: Session = Depends(get_db)):
    # Checked first, so a closed server doesn't reveal which usernames exist.
    if not registration_open(db):
        raise HTTPException(status_code=403, detail="This server isn't taking new accounts. Ask its owner to add you.")
    username = payload.username.strip().lower()
    if not username or not payload.password or not payload.name.strip():
        raise HTTPException(status_code=400, detail="Username, name, and password are required")
    if len(payload.password) < MIN_PASSWORD:
        raise HTTPException(status_code=400, detail=f"Password must be at least {MIN_PASSWORD} characters")
    existing = db.query(models.User).filter(models.User.username == username).first()
    if existing:
        raise HTTPException(status_code=400, detail="That username is already taken")
    user = models.User(
        username=username,
        name=payload.name.strip(),
        password_hash=auth.hash_password(payload.password),
    )
    db.add(user)
    db.commit()
    db.refresh(user)
    set_session_cookie(request, response, user.id)
    return user


@router.post("/login", response_model=schemas.UserOut)
def login(payload: schemas.LoginIn, request: Request, response: Response, db: Session = Depends(get_db)):
    username = payload.username.strip().lower()
    user = db.query(models.User).filter(models.User.username == username).first()
    if not user or not auth.verify_password(payload.password, user.password_hash):
        raise HTTPException(status_code=401, detail="Invalid username or password")
    set_session_cookie(request, response, user.id)
    return user


@router.post("/token")
def app_token(payload: schemas.LoginIn, db: Session = Depends(get_db)):
    """Sign-in for the iPhone app: returns a token it sends as "Authorization: Bearer".
    It lasts a year, so the app and its widget don't sign you out mid-semester."""
    username = payload.username.strip().lower()
    user = db.query(models.User).filter(models.User.username == username).first()
    if not user or not auth.verify_password(payload.password, user.password_hash):
        raise HTTPException(status_code=401, detail="Invalid username or password")
    return {
        "token": auth.create_access_token(user.id, days=auth.APP_TOKEN_EXPIRE_DAYS),
        "user": {"id": user.id, "username": user.username, "name": user.name},
    }


@router.post("/logout")
def logout(response: Response):
    response.delete_cookie(auth.COOKIE_NAME, path="/")
    return {"ok": True}


@router.get("/me", response_model=schemas.UserOut)
def me(current_user: models.User = Depends(auth.get_current_user)):
    return current_user


@router.post("/change-password")
def change_password(
    payload: schemas.ChangePasswordIn,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    if not auth.verify_password(payload.current_password, current_user.password_hash):
        raise HTTPException(status_code=400, detail="Current password is incorrect")
    if len(payload.new_password) < MIN_PASSWORD:
        raise HTTPException(status_code=400, detail=f"New password must be at least {MIN_PASSWORD} characters")
    current_user.password_hash = auth.hash_password(payload.new_password)
    db.commit()
    return {"ok": True}
