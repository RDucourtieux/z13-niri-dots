#!/bin/bash
# Fn keys the kernel drops (Fn+F12 airplane, Fn+Esc Fn lock, Fn+F10 touchpad):
# small root service that reads them on the keyboard's hidraw node. sudo.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
sudo install -Dm755 "$here/fnkeys/z13-fnkeys.py" /usr/local/lib/z13/z13-fnkeys.py
sudo install -Dm644 "$here/etc/systemd/system/z13-fnkeys.service" /etc/systemd/system/z13-fnkeys.service
sudo systemctl daemon-reload
sudo systemctl enable z13-fnkeys.service
sudo systemctl restart z13-fnkeys.service
sleep 1
systemctl is-active --quiet z13-fnkeys.service && echo "OK: z13-fnkeys running" \
    || { echo "FAILED: see journalctl -u z13-fnkeys"; exit 1; }
journalctl -u z13-fnkeys -n 3 --no-pager -o cat
