"""The Android app's downloads: owner-only upload, latest build, public .apk."""
import hashlib
import io
import os
import shutil
import zipfile

import pytest


def _apk(app_inside: bool = True) -> bytes:
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        z.writestr("AndroidManifest.xml" if app_inside else "readme.txt", "x")
    return buf.getvalue()


@pytest.fixture(autouse=True)
def _no_build(client, data_dir):
    shutil.rmtree(os.path.join(data_dir, "android"), ignore_errors=True)


def _make_admin(client, monkeypatch):
    monkeypatch.setenv("UPDATE_ADMINS", client.get("/api/auth/me").json()["username"])


def _upload(c, build, body):
    return c.post("/api/android/build", data={"build": str(build), "notes": "Recorder"},
                  files={"apk": ("CourseLoad.apk", body, "application/octet-stream")})


def test_no_build_yet(client):
    assert client.get("/api/android/latest").json() == {"build": None}
    assert client.get("/android/CourseLoad.apk").status_code == 404


def test_only_the_owner_uploads(client, other_client, monkeypatch):
    _make_admin(client, monkeypatch)
    assert _upload(other_client, 5, _apk()).status_code == 403


def test_rejects_a_file_that_is_not_an_app(client, monkeypatch):
    _make_admin(client, monkeypatch)
    assert _upload(client, 5, b"not a zip").status_code == 400
    assert _upload(client, 5, _apk(app_inside=False)).status_code == 400
    assert client.get("/api/android/latest").json() == {"build": None}


def test_upload_then_download(client, other_client, monkeypatch):
    _make_admin(client, monkeypatch)
    body = _apk()
    assert _upload(client, 7, body).status_code == 200

    latest = other_client.get("/api/android/latest").json()
    assert latest["build"] == 7 and latest["notes"] == "Recorder"
    assert latest["sha256"] == hashlib.sha256(body).hexdigest()
    assert latest["apk_url"].endswith("/android/CourseLoad.apk?build=7")

    from fastapi.testclient import TestClient
    from app.main import app
    anon = TestClient(app)
    assert anon.get("/api/android/latest").status_code == 401
    got = anon.get("/android/CourseLoad.apk")
    assert got.status_code == 200 and got.content == body
    assert got.headers["content-type"] == "application/vnd.android.package-archive"
    # Cloudflare would otherwise keep an old build and hand it out for hours.
    assert got.headers["cache-control"] == "no-store"
    assert "CourseLoad-7.apk" in got.headers["content-disposition"]

    # An older build can't replace a newer one; the same or a newer one can.
    assert _upload(client, 6, body).status_code == 400
    assert _upload(client, 8, body).status_code == 200


def test_recordings_from_android_keep_their_source(client):
    rec = client.post("/api/recordings", json={"title": "Lecture", "kind": "lecture", "date": "2027-01-14"}).json()
    part = client.post(f"/api/recordings/{rec['id']}/parts",
                       json={"source": "android", "original_name": "recording.aac", "content_type": "audio/aac"}).json()
    assert part["source"] == "android"
    client.delete(f"/api/recordings/{rec['id']}")
