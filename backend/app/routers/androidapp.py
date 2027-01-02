"""Android app downloads and updates.

`bash android/build-apk.sh --publish` builds a signed CourseLoad.apk and uploads it
here (only the app's owner may). The server keeps the newest one in
DATA_DIR/android/ and offers it two ways:

- GET /api/android/latest (signed in): the newest build number, so the app can say
  "Build 12 is ready".
- GET /android/CourseLoad.apk (no sign-in): the download, for installing it on a
  new phone. The app is built from this public repository and holds no secrets or
  data of yours.
"""
import datetime
import hashlib
import json
import os
import tempfile
import zipfile

from fastapi import APIRouter, Depends, File, Form, HTTPException, Request, UploadFile
from fastapi.responses import FileResponse

from .. import auth, models
from ..database import DATA_DIR
from .iosapp import _base
from .update import require_admin

router = APIRouter(prefix="/api/android", tags=["android"])
public = APIRouter(prefix="/android", tags=["android"])

ANDROID_DIR = os.path.join(DATA_DIR, "android")
APK_PATH = os.path.join(ANDROID_DIR, "CourseLoad.apk")
META_PATH = os.path.join(ANDROID_DIR, "meta.json")
MAX_APK_BYTES = 200 * 1024 * 1024


def _meta() -> dict | None:
    try:
        with open(META_PATH) as f:
            meta = json.load(f)
    except (OSError, ValueError):
        return None
    return meta if os.path.exists(APK_PATH) else None


@router.post("/build")
async def upload_build(
    apk: UploadFile = File(...),
    build: int = Form(...),
    version: str = Form("1.0"),
    notes: str = Form(""),
    user: models.User = Depends(require_admin),
):
    if build < 1:
        raise HTTPException(status_code=400, detail="The build number must be 1 or more.")
    current = _meta()
    if current and build < current["build"]:
        # Android refuses to install an older build over a newer one.
        raise HTTPException(status_code=400, detail=f"Build {current['build']} is already published, and this one is older.")
    os.makedirs(ANDROID_DIR, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=ANDROID_DIR, suffix=".apk")
    size = 0
    digest = hashlib.sha256()
    try:
        with os.fdopen(fd, "wb") as out:
            while chunk := await apk.read(1024 * 1024):
                size += len(chunk)
                if size > MAX_APK_BYTES:
                    raise HTTPException(status_code=413, detail="That file is too big for an app.")
                digest.update(chunk)
                out.write(chunk)
        try:
            with zipfile.ZipFile(tmp) as z:
                names = z.namelist()
        except zipfile.BadZipFile:
            raise HTTPException(status_code=400, detail="That isn't an .apk file.")
        if "AndroidManifest.xml" not in names:
            raise HTTPException(status_code=400, detail="That .apk has no app inside.")
        os.replace(tmp, APK_PATH)
    finally:
        if os.path.exists(tmp):
            os.remove(tmp)
    meta = {
        "build": build,
        "version": version.strip() or "1.0",
        "notes": notes.strip(),
        "size": size,
        "sha256": digest.hexdigest(),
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
    return {**meta, "apk_url": f"{_base(request)}/android/CourseLoad.apk?build={meta['build']}"}


@public.get("/CourseLoad.apk")
def download_apk():
    meta = _meta()
    if not meta:
        raise HTTPException(status_code=404, detail="No Android build has been uploaded yet.")
    # Cloudflare keeps .apk files for hours unless told not to, and would hand out the old build.
    return FileResponse(APK_PATH, media_type="application/vnd.android.package-archive", filename=f"CourseLoad-{meta['build']}.apk",
                        headers={"Cache-Control": "no-store"})
