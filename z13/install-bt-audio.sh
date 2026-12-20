#!/bin/bash
# Bluetooth audio that comes back from suspend over LE only (connected, no sound):
# user service that reconnects the classic A2DP profile. No sudo.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
install -Dm755 "$here/bt-audio/bt-a2dp-guard.sh" "$HOME/.local/lib/z13/bt-a2dp-guard.sh"
install -Dm644 "$here/bt-audio/bt-a2dp-guard.service" "$HOME/.config/systemd/user/bt-a2dp-guard.service"
systemctl --user daemon-reload
systemctl --user enable bt-a2dp-guard.service
systemctl --user restart bt-a2dp-guard.service
sleep 1
systemctl --user is-active --quiet bt-a2dp-guard.service && echo "OK: bt-a2dp-guard running" \
    || { echo "FAILED: see journalctl --user -u bt-a2dp-guard"; exit 1; }
