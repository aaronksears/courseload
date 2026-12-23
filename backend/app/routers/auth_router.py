import logging
import os

from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Request, Response
from pydantic import BaseModel
from sqlalchemy.orm import Session

from .. import family, models, push, schemas, auth
from ..database import SessionLocal, get_db
from .update import admins, is_admin, require_admin

router = APIRouter(prefix="/api/auth", tags=["auth"])

COOKIE_MAX_AGE = 60 * 60 * 24 * 30  # 30 days
MAX_REQUESTS = 10  # waiting at once, so a stranger can't fill the owner's list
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
    """Public: whether the sign-in page offers an account right away or a request for one."""
    return {"open": registration_open(db)}


def _checked(payload: schemas.RegisterIn) -> tuple[str, str]:
    username, name = payload.username.strip().lower(), payload.name.strip()
    if not username or not payload.password or not name:
        raise HTTPException(status_code=400, detail="Username, name, and password are required")
    if len(username) > 40 or len(name) > 80 or len(payload.password) > 200:
        raise HTTPException(status_code=400, detail="That's too long")
    if len(payload.password) < MIN_PASSWORD:
        raise HTTPException(status_code=400, detail=f"Password must be at least {MIN_PASSWORD} characters")
    return username, name


@router.post("/register", response_model=schemas.UserOut)
def register(payload: schemas.RegisterIn, request: Request, response: Response, db: Session = Depends(get_db)):
    # Checked first, so a closed server doesn't reveal which usernames exist.
    if not registration_open(db):
        raise HTTPException(status_code=403, detail="New accounts on this server need its owner's approval. Request one instead.")
    username, name = _checked(payload)
    existing = db.query(models.User).filter(models.User.username == username).first()
    if existing:
        raise HTTPException(status_code=400, detail="That username is already taken")
    user = models.User(
        username=username,
        name=name,
        password_hash=auth.hash_password(payload.password),
    )
    db.add(user)
    db.commit()
    db.refresh(user)
    set_session_cookie(request, response, user.id)
    return _me(user, db)


# ---------- asking for an account ----------

def _notify_owner(user_ids: list[str], name: str) -> None:
    db = SessionLocal()
    try:
        for uid in user_ids:
            user = db.get(models.User, uid)
            if user:
                push.send_to_user(db, user, {"title": "Someone wants an account", "tag": "account-request",
                                             "body": f"{name} is waiting for your approval.", "path": "/settings#people"})
    except Exception:
        logging.getLogger("homework_tracker.accounts").exception("Couldn't send the account request notification")
    finally:
        db.close()


@router.post("/request")
def request_account(payload: schemas.RegisterIn, background: BackgroundTasks, db: Session = Depends(get_db)):
    """Ask the app's owner for an account. The answer is the same whether or not the
    username is taken, so usernames can't be probed; the owner's list shows that."""
    if registration_open(db):
        raise HTTPException(status_code=409, detail="You can create an account right away. Reload the page.")
    username, name = _checked(payload)
    if db.query(models.AccountRequest).count() >= MAX_REQUESTS:
        raise HTTPException(status_code=429, detail="Too many requests are waiting. Ask the server's owner to look at them.")
    db.add(models.AccountRequest(username=username, name=name, password_hash=auth.hash_password(payload.password)))
    db.commit()
    background.add_task(_notify_owner, [u.id for u in admins(db)], name)
    return {"ok": True}


class ApproveIn(BaseModel):
    family: bool = False  # also share the owner's Claude key and Mac


def _requests_out(db: Session) -> list[dict]:
    rows = db.query(models.AccountRequest).order_by(models.AccountRequest.created_at).all()
    taken = {u for (u,) in db.query(models.User.username).filter(models.User.username.in_([r.username for r in rows]))}
    names = [r.username for r in rows]
    return [{"id": r.id, "username": r.username, "name": r.name, "created_at": r.created_at,
             "taken": r.username in taken, "repeated": names.count(r.username) > 1} for r in rows]


def _request(request_id: str, db: Session) -> models.AccountRequest:
    row = db.get(models.AccountRequest, request_id)
    if not row:
        raise HTTPException(status_code=404, detail="That request is gone.")
    return row


@router.get("/requests")
def list_requests(_: models.User = Depends(require_admin), db: Session = Depends(get_db)):
    return _requests_out(db)


@router.post("/requests/{request_id}/approve")
def approve_request(request_id: str, payload: ApproveIn, owner: models.User = Depends(require_admin),
                    db: Session = Depends(get_db)):
    row = _request(request_id, db)
    if db.query(models.User.id).filter(models.User.username == row.username).first():
        raise HTTPException(status_code=409, detail="That username is taken. Decline this and ask them to pick another.")
    user = models.User(username=row.username, name=row.name, password_hash=row.password_hash)
    db.add(user)
    db.flush()
    if payload.family:
        db.add(models.FamilyMember(owner_id=owner.id, member_id=user.id, status=family.JOINED))
    db.delete(row)
    db.commit()
    return _requests_out(db)


@router.delete("/requests/{request_id}")
def decline_request(request_id: str, _: models.User = Depends(require_admin), db: Session = Depends(get_db)):
    db.delete(_request(request_id, db))
    db.commit()
    return _requests_out(db)


# ---------- signing in ----------

def _me(user: models.User, db: Session) -> dict:
    admin = is_admin(user, db)
    owner = family.owner_of(user, db)
    return {"id": user.id, "username": user.username, "name": user.name, "is_admin": admin,
            "mac_owner": owner.name if owner else "",
            "account_requests": db.query(models.AccountRequest).count() if admin else 0}


def _sign_in(payload: schemas.LoginIn, db: Session) -> models.User:
    username = payload.username.strip().lower()
    user = db.query(models.User).filter(models.User.username == username).first()
    if user and auth.verify_password(payload.password, user.password_hash):
        return user
    # Only someone who knows the password they asked with is told it's still waiting.
    for r in db.query(models.AccountRequest).filter(models.AccountRequest.username == username):
        if auth.verify_password(payload.password, r.password_hash):
            raise HTTPException(status_code=403, detail="Your account is still waiting for approval. Try again once the server's owner has said yes.")
    raise HTTPException(status_code=401, detail="Invalid username or password")


@router.post("/login", response_model=schemas.UserOut)
def login(payload: schemas.LoginIn, request: Request, response: Response, db: Session = Depends(get_db)):
    user = _sign_in(payload, db)
    set_session_cookie(request, response, user.id)
    return _me(user, db)


@router.post("/token")
def app_token(payload: schemas.LoginIn, db: Session = Depends(get_db)):
    """Sign-in for the iPhone app: returns a token it sends as "Authorization: Bearer".
    It lasts a year, so the app and its widget don't sign you out mid-semester."""
    user = _sign_in(payload, db)
    return {
        "token": auth.create_access_token(user.id, days=auth.APP_TOKEN_EXPIRE_DAYS),
        "user": {"id": user.id, "username": user.username, "name": user.name},
    }


@router.post("/logout")
def logout(response: Response):
    response.delete_cookie(auth.COOKIE_NAME, path="/")
    return {"ok": True}


@router.get("/me", response_model=schemas.UserOut)
def me(current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    return _me(current_user, db)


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
