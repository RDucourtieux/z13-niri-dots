#!/bin/bash
# Mode éco : rend l'ABM de la dalle (panel_power_savings) écrivable par le groupe video
# (voir etc/udev/rules.d/70-z13-panel-power.rules).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
sudo install -Dm644 "$here/etc/udev/rules.d/70-z13-panel-power.rules" /etc/udev/rules.d/70-z13-panel-power.rules
sudo udevadm control --reload
sudo udevadm trigger --subsystem-match=drm --action=change
sudo udevadm settle  # attend que la règle soit appliquée avant de vérifier
f=$(ls /sys/class/drm/card*-eDP-*/amdgpu/panel_power_savings | head -1)
stat -c '%n %U:%G %a' "$f"
[ -w "$f" ] && echo "OK : le mode éco peut régler l'ABM" || echo "Pas encore écrivable (le groupe video est-il actif dans la session ?)"
