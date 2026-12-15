#!/usr/bin/env bash
# One-time setup for the "Update now" button in Settings. Run on the server,
# from the project folder:  sudo bash scripts/install-updater.sh
#
# It installs two systemd units. The .path unit watches for the file the app
# writes when you click "Update now", and starts the .service unit, which runs
# scripts/update.sh on the server. The app itself never gets access to Docker.
set -euo pipefail

if [[ $EUID -ne 0 ]]; then echo "Run this with sudo, or as root."; exit 1; fi
command -v systemctl >/dev/null || { echo "This needs systemd."; exit 1; }
command -v flock >/dev/null || { echo "This needs flock (apt install util-linux)."; exit 1; }
docker compose version >/dev/null || { echo "This needs Docker with the Compose plugin."; exit 1; }

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NAME="homework-tracker-updater"
mkdir -p "$APP_DIR/data/update" "$APP_DIR/data/backups"

cat >/etc/systemd/system/$NAME.service <<EOF
[Unit]
Description=Update Homework Tracker from GitHub
After=docker.service network-online.target
Wants=network-online.target

[Service]
Type=oneshot
User=root
Environment=HOME=/root
WorkingDirectory=$APP_DIR
ExecStart=/bin/bash $APP_DIR/scripts/update.sh
TimeoutStartSec=45min
EOF

cat >/etc/systemd/system/$NAME.path <<EOF
[Unit]
Description=Watch for Homework Tracker update requests

[Path]
PathExists=$APP_DIR/data/update/request.json
Unit=$NAME.service
MakeDirectory=yes

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now $NAME.path
touch "$APP_DIR/data/update/installed"

echo "Updater installed. Rebuilding once now so the app knows which version it's running…"
systemctl start $NAME.service || true
cat "$APP_DIR/data/update/status.json" 2>/dev/null || true
echo
echo "Done. From now on, use Settings > App updates > Update now."
