"""Closed registration on new and existing installs."""
import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from app.database import Base, get_db
from app.main import app

ANA = {"username": "ana", "name": "Ana", "password": "secret123"}
BEN = {"username": "ben", "name": "Ben", "password": "secret123"}


@pytest.fixture
def fresh(monkeypatch):
    """A client on an empty database, as on a new install, with default settings."""
    monkeypatch.delenv("ALLOW_REGISTRATION", raising=False)
    engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
    Base.metadata.create_all(engine)
    Session = sessionmaker(bind=engine)

    def db():
        s = Session()
        try:
            yield s
        finally:
            s.close()

    app.dependency_overrides[get_db] = db
    yield TestClient(app)
    app.dependency_overrides.pop(get_db)


def _open(c):
    return c.get("/api/auth/registration").json()["open"]


def test_only_the_first_account_can_sign_up_by_default(fresh):
    assert _open(fresh) is True
    assert fresh.post("/api/auth/register", json=ANA).status_code == 200
    assert _open(fresh) is False
    r = fresh.post("/api/auth/register", json=BEN)
    assert r.status_code == 403
    assert "new accounts" in r.json()["detail"]
    # The same answer for a taken name, so usernames can't be probed.
    assert fresh.post("/api/auth/register", json=ANA).json() == r.json()
    # The existing account still signs in both ways; the refused one doesn't exist.
    assert fresh.post("/api/auth/login", json=ANA).status_code == 200
    assert fresh.post("/api/auth/token", json=ANA).status_code == 200
    assert fresh.post("/api/auth/login", json=BEN).status_code == 401


@pytest.mark.parametrize("value,allowed", [("true", True), ("1", True), (" Yes ", True),
                                           ("false", False), ("0", False), ("", False)])
def test_setting_opens_registration(fresh, monkeypatch, value, allowed):
    fresh.post("/api/auth/register", json=ANA)
    monkeypatch.setenv("ALLOW_REGISTRATION", value)
    assert _open(fresh) is allowed
    assert fresh.post("/api/auth/register", json=BEN).status_code == (200 if allowed else 403)


@pytest.mark.parametrize("path", ["login", "register"])
@pytest.mark.parametrize("proto,secure", [(None, False), ("http", False), ("https", True)])
def test_cookie_is_secure_only_over_https(fresh, monkeypatch, path, proto, secure):
    monkeypatch.setenv("ALLOW_REGISTRATION", "true")
    fresh.post("/api/auth/register", json=ANA)
    headers = {"X-Forwarded-Proto": proto} if proto else {}
    r = fresh.post(f"/api/auth/{path}", json=ANA if path == "login" else BEN, headers=headers)
    assert r.status_code == 200
    assert ("secure" in r.headers["set-cookie"].lower()) is secure


def test_new_passwords_need_eight_characters(fresh):
    assert fresh.post("/api/auth/register", json={**ANA, "password": "seven77"}).status_code == 400
    assert fresh.post("/api/auth/register", json=ANA).status_code == 200
    change = {"current_password": ANA["password"], "new_password": "seven77"}
    assert fresh.post("/api/auth/change-password", json=change).status_code == 400
    assert fresh.post("/api/auth/change-password", json={**change, "new_password": "eight888"}).status_code == 200


def test_short_passwords_made_earlier_still_sign_in(fresh):
    from app import auth, models
    db = next(app.dependency_overrides[get_db]())
    db.add(models.User(username="old", name="Old", password_hash=auth.hash_password("sixsix")))
    db.commit()
    assert fresh.post("/api/auth/login", json={"username": "old", "password": "sixsix"}).status_code == 200
