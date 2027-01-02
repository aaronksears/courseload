"""Windows app downloads and updates.

`bash windows/publish.sh` takes the installer GitHub built and uploads it here (only
the app's owner may). The server keeps the newest one in DATA_DIR/windows/ and offers
it two ways:

- GET /api/windows/latest (signed in): the newest build number, so the app can offer
  to update itself.
- GET /windows/CourseLoad.msi (no sign-in): the download, for installing it on a PC.
  The app is built from this public repository and holds no secrets or data of yours.
"""
import datetime
import hashlib
import json
import os
import tempfile

from fastapi import APIRouter, Depends, File, Form, HTTPException, Request, UploadFile
from fastapi.responses import FileResponse

from .. import auth, models
from ..database import DATA_DIR
from .iosapp import _base
from .update import require_admin

router = APIRouter(prefix="/api/windows", tags=["windows"])
public = APIRouter(prefix="/windows", tags=["windows"])

WINDOWS_DIR = os.path.join(DATA_DIR, "windows")
MSI_PATH = os.path.join(WINDOWS_DIR, "CourseLoad.msi")
META_PATH = os.path.join(WINDOWS_DIR, "meta.json")
MAX_MSI_BYTES = 400 * 1024 * 1024
# How every .msi starts.
MSI_START = bytes.fromhex("d0cf11e0a1b11ae1")


def _meta() -> dict | None:
    try:
        with open(META_PATH) as f:
            meta = json.load(f)
    except (OSError, ValueError):
        return None
    return meta if os.path.exists(MSI_PATH) else None


@router.post("/build")
async def upload_build(
    msi: UploadFile = File(...),
    build: int = Form(...),
    version: str = Form("1.0"),
    notes: str = Form(""),
    user: models.User = Depends(require_admin),
):
    if build < 1:
        raise HTTPException(status_code=400, detail="The build number must be 1 or more.")
    current = _meta()
    if current and build < current["build"]:
        # Windows refuses to install an older build over a newer one.
        raise HTTPException(status_code=400, detail=f"Build {current['build']} is already published, and this one is older.")
    os.makedirs(WINDOWS_DIR, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=WINDOWS_DIR, suffix=".msi")
    size = 0
    digest = hashlib.sha256()
    try:
        with os.fdopen(fd, "wb") as out:
            while chunk := await msi.read(1024 * 1024):
                size += len(chunk)
                if size > MAX_MSI_BYTES:
                    raise HTTPException(status_code=413, detail="That file is too big for an app.")
                digest.update(chunk)
                out.write(chunk)
        with open(tmp, "rb") as f:
            if f.read(8) != MSI_START:
                raise HTTPException(status_code=400, detail="That isn't a Windows installer (.msi).")
        os.replace(tmp, MSI_PATH)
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
    return {**meta, "msi_url": f"{_base(request)}/windows/CourseLoad.msi?build={meta['build']}"}


@public.get("/CourseLoad.msi")
def download_msi():
    meta = _meta()
    if not meta:
        raise HTTPException(status_code=404, detail="No Windows build has been uploaded yet.")
    # Cloudflare may keep installers for hours unless told not to, and would hand out the old build.
    return FileResponse(MSI_PATH, media_type="application/x-msi", filename=f"CourseLoad-{meta['build']}.msi",
                        headers={"Cache-Control": "no-store"})
