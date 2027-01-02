"""The Windows app's downloads: owner-only upload, latest build, public installer."""
import hashlib
import os
import shutil

import pytest


def _msi() -> bytes:
    return bytes.fromhex("d0cf11e0a1b11ae1") + b"installer"


@pytest.fixture(autouse=True)
def _no_build(client, data_dir):
    shutil.rmtree(os.path.join(data_dir, "windows"), ignore_errors=True)


def _make_admin(client, monkeypatch):
    monkeypatch.setenv("UPDATE_ADMINS", client.get("/api/auth/me").json()["username"])


def _upload(c, build, body):
    return c.post("/api/windows/build", data={"build": str(build), "notes": "Recorder"},
                  files={"msi": ("CourseLoad.msi", body, "application/octet-stream")})


def test_no_build_yet(client):
    assert client.get("/api/windows/latest").json() == {"build": None}
    assert client.get("/windows/CourseLoad.msi").status_code == 404


def test_only_the_owner_uploads(client, other_client, monkeypatch):
    _make_admin(client, monkeypatch)
    assert _upload(other_client, 5, _msi()).status_code == 403


def test_rejects_a_file_that_is_not_an_app(client, monkeypatch):
    _make_admin(client, monkeypatch)
    assert _upload(client, 5, b"MZ not an installer").status_code == 400
    assert client.get("/api/windows/latest").json() == {"build": None}


def test_upload_then_download(client, other_client, monkeypatch):
    _make_admin(client, monkeypatch)
    body = _msi()
    assert _upload(client, 7, body).status_code == 200

    latest = other_client.get("/api/windows/latest").json()
    assert latest["build"] == 7 and latest["notes"] == "Recorder"
    assert latest["sha256"] == hashlib.sha256(body).hexdigest()
    assert latest["msi_url"].endswith("/windows/CourseLoad.msi?build=7")

    from fastapi.testclient import TestClient
    from app.main import app
    anon = TestClient(app)
    assert anon.get("/api/windows/latest").status_code == 401
    got = anon.get("/windows/CourseLoad.msi")
    assert got.status_code == 200 and got.content == body
    assert got.headers["content-type"] == "application/x-msi"
    # Cloudflare would otherwise keep an old build and hand it out for hours.
    assert got.headers["cache-control"] == "no-store"
    assert "CourseLoad-7.msi" in got.headers["content-disposition"]

    # An older build can't replace a newer one; the same or a newer one can.
    assert _upload(client, 6, body).status_code == 400
    assert _upload(client, 8, body).status_code == 200


def test_recordings_from_windows_keep_their_source(client):
    rec = client.post("/api/recordings", json={"title": "Lecture", "kind": "lecture", "date": "2027-01-14"}).json()
    part = client.post(f"/api/recordings/{rec['id']}/parts",
                       json={"source": "windows", "original_name": "recording.aac", "content_type": "audio/aac"}).json()
    assert part["source"] == "windows"
    client.delete(f"/api/recordings/{rec['id']}")
