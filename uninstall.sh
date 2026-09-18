#!/usr/bin/env bash
set -euo pipefail

echo "Removing RTX power policy..."
sudo systemctl disable --now rtx-power-daemon.service 2>/dev/null || true
sudo rm -f /etc/systemd/system/rtx-power-daemon.service
sudo rm -f /usr/local/sbin/rtx-power-daemon
sudo systemctl daemon-reload
echo "Removed."
