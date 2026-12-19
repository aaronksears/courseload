"""iPhone app updates.

`bash ios/build-ipa.sh --publish` builds an unsigned CourseLoad.ipa and uploads it
here (only the app's owner may). The server keeps the newest one in
DATA_DIR/ios/ and publishes it two ways:

- GET /api/ios/latest (signed in): the newest build number, so the app can say
  "Build 214 is ready".
- GET /ios/source.json and /ios/CourseLoad.ipa (no sign-in): a SideStore/AltStore
  source. SideStore can't send a sign-in, so these are public. The app is built
  from this public repository and holds no secrets or data of yours.
"""
import datetime
import json
import os
import tempfile
import zipfile

from fastapi import APIRouter, Depends, File, Form, HTTPException, Request, UploadFile
from fastapi.responses import FileResponse

from .. import auth, models
from ..database import DATA_DIR
from .update import require_admin

router = APIRouter(prefix="/api/ios", tags=["ios"])
public = APIRouter(prefix="/ios", tags=["ios"])

IOS_DIR = os.path.join(DATA_DIR, "ios")
IPA_PATH = os.path.join(IOS_DIR, "CourseLoad.ipa")
META_PATH = os.path.join(IOS_DIR, "meta.json")
BUNDLE_ID = "com.aaronksears.courseload"
MAX_IPA_BYTES = 300 * 1024 * 1024


def _meta() -> dict | None:
    try:
        with open(META_PATH) as f:
            meta = json.load(f)
    except (OSError, ValueError):
        return None
    return meta if os.path.exists(IPA_PATH) else None


def _base(request: Request) -> str:
    # Behind a proxy, X-Forwarded-Proto says whether the phone used https.
    base = str(request.base_url).rstrip("/")
    proto = request.headers.get("x-forwarded-proto")
    if proto and base.startswith("http://") and proto == "https":
        base = "https://" + base[len("http://"):]
    return base


@router.post("/build")
async def upload_build(
    ipa: UploadFile = File(...),
    build: int = Form(...),
    version: str = Form("1.0"),
    notes: str = Form(""),
    user: models.User = Depends(require_admin),
):
    if build < 1:
        raise HTTPException(status_code=400, detail="The build number must be 1 or more.")
    os.makedirs(IOS_DIR, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=IOS_DIR, suffix=".ipa")
    size = 0
    try:
        with os.fdopen(fd, "wb") as out:
            while chunk := await ipa.read(1024 * 1024):
                size += len(chunk)
                if size > MAX_IPA_BYTES:
                    raise HTTPException(status_code=413, detail="That file is too big for an app.")
                out.write(chunk)
        try:
            with zipfile.ZipFile(tmp) as z:
                names = z.namelist()
        except zipfile.BadZipFile:
            raise HTTPException(status_code=400, detail="That isn't an .ipa file.")
        if not any(n.startswith("Payload/") and ".app/" in n for n in names):
            raise HTTPException(status_code=400, detail="That .ipa has no app inside.")
        os.replace(tmp, IPA_PATH)
    finally:
        if os.path.exists(tmp):
            os.remove(tmp)
    meta = {
        "build": build,
        "version": version.strip() or "1.0",
        "notes": notes.strip(),
        "size": size,
        "uploaded_at": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
    }
    with open(META_PATH, "w") as f:
        json.dump(meta, f)
    return meta


@router.get("/latest")
def latest(request: Request, user: models.User = Depends(auth.get_current_user)):
    meta = _meta()
    if not meta:
        return {"build": None}
    base = _base(request)
    return {**meta, "ipa_url": f"{base}/ios/CourseLoad.ipa", "source_url": f"{base}/ios/source.json"}


@public.get("/source.json")
def source(request: Request):
    base = _base(request)
    meta = _meta()
    versions = []
    if meta:
        versions.append({
            "version": meta["version"],
            "buildVersion": str(meta["build"]),
            "date": meta["uploaded_at"],
            "size": meta["size"],
            "downloadURL": f"{base}/ios/CourseLoad.ipa",
            "localizedDescription": meta["notes"] or f"Build {meta['build']}",
            "minOSVersion": "17.0",
        })
    app = {
        "name": "CourseLoad",
        "bundleIdentifier": BUNDLE_ID,
        "developerName": "CourseLoad",
        "subtitle": "Homework, lectures and study plans",
        "localizedDescription": "Your CourseLoad server's iPhone app.",
        "iconURL": f"{base}/apple-touch-icon.png",
        "tintColor": "#5A6B3B",
        "versions": versions,
        "appPermissions": {"entitlements": [], "privacy": {}},
    }
    if meta:
        # Older AltStore-style readers look at these top-level fields.
        app.update({
            "version": meta["version"],
            "versionDate": meta["uploaded_at"],
            "downloadURL": f"{base}/ios/CourseLoad.ipa",
            "size": meta["size"],
        })
    return {
        "name": "CourseLoad",
        "identifier": "courseload.server",
        "sourceURL": f"{base}/ios/source.json",
        "apps": [app],
        "news": [],
    }


@public.get("/CourseLoad.ipa")
def download_ipa():
    if not _meta():
        raise HTTPException(status_code=404, detail="No iPhone build has been uploaded yet.")
    return FileResponse(IPA_PATH, media_type="application/octet-stream", filename="CourseLoad.ipa")
