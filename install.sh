#!/usr/bin/env bash
set -euo pipefail
SRC_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

echo "Installing RTX power policy..."
sudo install -Dm755 "$SRC_DIR/rtx-power-daemon" /usr/local/sbin/rtx-power-daemon
sudo install -Dm644 "$SRC_DIR/rtx-power-daemon.service" /etc/systemd/system/rtx-power-daemon.service
sudo systemctl daemon-reload
sudo systemctl enable rtx-power-daemon.service
sudo systemctl restart rtx-power-daemon.service

echo
echo "Installed and started."
echo "Status: systemctl status rtx-power-daemon --no-pager"
echo "Logs:   sudo journalctl -f -t rtx-power"
