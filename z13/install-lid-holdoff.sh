#!/bin/bash
# Lid: go back to sleep 5 s after waking with the lid closed (see etc/systemd/logind.conf.d/z13-lid-holdoff.conf).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
sudo install -Dm644 "$here/etc/systemd/logind.conf.d/z13-lid-holdoff.conf" /etc/systemd/logind.conf.d/z13-lid-holdoff.conf
sudo systemctl reload systemd-logind  # rereads the config without ending the session
holdoff=$(busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager HoldoffTimeoutUSec)
echo "logind HoldoffTimeoutUSec = $holdoff"
[ "$holdoff" = 't 5000000' ] && echo "OK: back to sleep 5 s after waking with the lid closed"
