#!/usr/bin/env bash
# Installs the transcription engine: its own Python with Whisper (MLX, runs on
# the Apple GPU) and pyannote (speaker labels). About 3 GB, one time.
#
#   bash setup.sh <engine dir> <file with Hugging Face token>
#
# Lines starting with STEP are shown in the app; ERROR lines are the reason it stopped.
set -uo pipefail

ENGINE="$1"
TOKEN_FILE="$2"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export HF_HOME="$ENGINE/models"
export UV_CACHE_DIR="$ENGINE/uv-cache"
export UV_PYTHON_INSTALL_DIR="$ENGINE/python"
export PATH="$ENGINE/bin:$PATH:/opt/homebrew/bin:/usr/local/bin"
mkdir -p "$ENGINE/bin" "$HF_HOME"
rm -f "$ENGINE/ready"

fail() { echo "ERROR $*"; exit 1; }

[[ "$(uname -m)" == "arm64" ]] || fail "Transcription needs an Apple silicon Mac (M1 or later)."

echo "STEP Getting the Python installer"
if ! command -v uv >/dev/null 2>&1; then
  curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR="$ENGINE/bin" UV_NO_MODIFY_PATH=1 sh \
    || fail "Couldn't download uv (the Python installer). Check your internet connection."
fi

echo "STEP Installing Python"
uv venv --allow-existing --python 3.12 "$ENGINE/venv" || fail "Couldn't install Python."
PY="$ENGINE/venv/bin/python"

echo "STEP Installing Whisper and pyannote (a few minutes)"
uv pip install --python "$PY" -r "$HERE/requirements.txt" || fail "Couldn't install the transcription packages."

# Whisper and our script call `ffmpeg` to read audio; use the copy that came with imageio-ffmpeg.
FF="$("$PY" -c 'import imageio_ffmpeg; print(imageio_ffmpeg.get_ffmpeg_exe())')" || fail "ffmpeg is missing."
ln -sf "$FF" "$ENGINE/venv/bin/ffmpeg"

echo "STEP Downloading the Whisper model (1.6 GB)"
"$PY" - <<'PYEOF' || fail "Couldn't download the Whisper model."
from huggingface_hub import snapshot_download
snapshot_download("mlx-community/whisper-large-v3-turbo")
PYEOF

echo "STEP Downloading the speaker model"
"$PY" "$HERE/transcribe.py" --check --hf-token-file "$TOKEN_FILE" || exit 1

touch "$ENGINE/ready"
echo "STEP Ready"
