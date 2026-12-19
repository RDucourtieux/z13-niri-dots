#!/bin/bash
# Clapet : se rendormir 5 s après un réveil clapet fermé (voir etc/systemd/logind.conf.d/z13-lid-holdoff.conf).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
sudo install -Dm644 "$here/etc/systemd/logind.conf.d/z13-lid-holdoff.conf" /etc/systemd/logind.conf.d/z13-lid-holdoff.conf
sudo systemctl reload systemd-logind  # relit la config sans fermer la session
holdoff=$(busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager HoldoffTimeoutUSec)
echo "logind HoldoffTimeoutUSec = $holdoff"
[ "$holdoff" = 't 5000000' ] && echo "OK : rendormi 5 s après un réveil clapet fermé"
