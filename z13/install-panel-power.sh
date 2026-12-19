#!/bin/bash
# Eco mode: makes the panel's ABM (panel_power_savings) writable by the video group
# (see etc/udev/rules.d/70-z13-panel-power.rules).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
sudo install -Dm644 "$here/etc/udev/rules.d/70-z13-panel-power.rules" /etc/udev/rules.d/70-z13-panel-power.rules
sudo udevadm control --reload
sudo udevadm trigger --subsystem-match=drm --action=change
sudo udevadm settle  # wait for the rule to be applied before checking
f=$(ls /sys/class/drm/card*-eDP-*/amdgpu/panel_power_savings | head -1)
stat -c '%n %U:%G %a' "$f"
[ -w "$f" ] && echo "OK: eco mode can set the ABM" || echo "Not writable yet (is the video group active in your session?)"
