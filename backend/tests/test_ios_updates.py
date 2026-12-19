"""The iPhone app's update feed: owner-only upload, latest build, SideStore source."""
import io
import zipfile


def _ipa(app_inside: bool = True) -> bytes:
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        z.writestr("Payload/CourseLoad.app/Info.plist" if app_inside else "readme.txt", "x")
    return buf.getvalue()


def _make_admin(client, monkeypatch):
    me = client.get("/api/auth/me").json()
    monkeypatch.setenv("UPDATE_ADMINS", me["username"])


def test_no_build_yet(client, data_dir):
    import os, shutil
    shutil.rmtree(os.path.join(data_dir, "ios"), ignore_errors=True)
    assert client.get("/api/ios/latest").json() == {"build": None}
    src = client.get("/ios/source.json").json()
    assert src["apps"][0]["versions"] == []
    assert client.get("/ios/CourseLoad.ipa").status_code == 404


def test_only_the_owner_uploads(client, other_client, monkeypatch):
    _make_admin(client, monkeypatch)
    r = other_client.post("/api/ios/build", data={"build": "5"},
                          files={"ipa": ("CourseLoad.ipa", _ipa(), "application/octet-stream")})
    assert r.status_code == 403


def test_rejects_a_file_that_is_not_an_app(client, monkeypatch):
    _make_admin(client, monkeypatch)
    r = client.post("/api/ios/build", data={"build": "5"},
                    files={"ipa": ("x.ipa", b"not a zip", "application/octet-stream")})
    assert r.status_code == 400
    r = client.post("/api/ios/build", data={"build": "5"},
                    files={"ipa": ("x.ipa", _ipa(app_inside=False), "application/octet-stream")})
    assert r.status_code == 400


def test_upload_then_publish(client, other_client, monkeypatch):
    _make_admin(client, monkeypatch)
    body = _ipa()
    r = client.post("/api/ios/build", data={"build": "214", "notes": "Native screens"},
                    files={"ipa": ("CourseLoad.ipa", body, "application/octet-stream")})
    assert r.status_code == 200, r.text
    assert r.json()["build"] == 214

    latest = other_client.get("/api/ios/latest").json()
    assert latest["build"] == 214 and latest["notes"] == "Native screens"
    assert latest["ipa_url"].endswith("/ios/CourseLoad.ipa")

    # SideStore reads the source and the .ipa without signing in.
    from fastapi.testclient import TestClient
    from app.main import app
    anon = TestClient(app)
    assert anon.get("/api/ios/latest").status_code == 401
    src = anon.get("/ios/source.json").json()
    v = src["apps"][0]["versions"][0]
    assert v["buildVersion"] == "214" and v["size"] == len(body)
    assert src["apps"][0]["bundleIdentifier"] == "com.aaronksears.courseload"
    got = anon.get("/ios/CourseLoad.ipa")
    assert got.status_code == 200 and got.content == body
