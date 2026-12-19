#!/bin/bash
# Bouton power : veille gérée par logind (voir etc/systemd/logind.conf.d/z13-power-key.conf).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
sudo install -Dm644 "$here/etc/systemd/logind.conf.d/z13-power-key.conf" /etc/systemd/logind.conf.d/z13-power-key.conf
sudo systemctl reload systemd-logind  # relit la config sans fermer la session
action=$(busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager HandlePowerKey)
echo "logind HandlePowerKey = $action"
[ "$action" = 's "suspend"' ] && echo "OK : le bouton power met en veille via logind"
