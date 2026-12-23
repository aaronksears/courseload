"""Shared test setup. Run from backend/:  python -m pytest

Each test session gets its own empty data folder, so tests never touch a real
database. DATA_DIR must be set before the app is imported.
"""
import os
import shutil
import tempfile
import uuid

import pytest

_DATA = tempfile.mkdtemp(prefix="courseload-test-")
os.environ["DATA_DIR"] = _DATA
os.environ["ALLOW_REGISTRATION"] = "true"  # the fixtures below sign up many users
os.environ["SYNC_INTERVAL_HOURS"] = "0"
os.environ["CALENDAR_REFRESH_MINUTES"] = "0"
os.environ["SUMMARY_CHECK_SECONDS"] = "0"
os.environ["CLOCK_CHECK_SECONDS"] = "0"
os.environ.setdefault("STATIC_DIR", os.path.join(_DATA, "no-static"))

from fastapi.testclient import TestClient  # noqa: E402

from app.main import app  # noqa: E402


def pytest_sessionfinish(session, exitstatus):
    shutil.rmtree(_DATA, ignore_errors=True)


def _signed_in(name: str) -> TestClient:
    c = TestClient(app)
    username = f"{name}-{uuid.uuid4().hex[:8]}"
    r = c.post("/api/auth/register", json={"username": username, "name": name.title(), "password": "secret123"})
    assert r.status_code == 200, r.text
    return c


@pytest.fixture
def client() -> TestClient:
    return _signed_in("alice")


@pytest.fixture
def other_client() -> TestClient:
    return _signed_in("bob")


@pytest.fixture
def data_dir() -> str:
    return _DATA


def make_class(client: TestClient, **fields) -> dict:
    body = {"name": "Biology 210", "term": "Winter 2027", "meeting_days": "MWF",
            "start_time": "10:00", "end_time": "10:50", **fields}
    r = client.post("/api/classes", json=body)
    assert r.status_code == 200, r.text
    return r.json()


@pytest.fixture
def new_class():
    return make_class
