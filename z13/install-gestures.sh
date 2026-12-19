#!/usr/bin/env bash
# Touch gestures: installs python-evdev and the udev rule that grants access to the touchscreen.
set -euo pipefail
cd "$(dirname "$0")"

# touchd (~/.config/niri/scripts/touchd) reads the touchscreen with python-evdev;
# /dev/uinput (virtual touchscreen and trackpad) is already accessible to the session.
sudo pacman -S --needed python-evdev

sudo install -Dm644 etc/udev/rules.d/70-z13-touchscreen.rules /etc/udev/rules.d/70-z13-touchscreen.rules
sudo udevadm control --reload-rules
sudo udevadm trigger --action=change --subsystem-match=input
sudo udevadm settle

echo
ls -l /dev/input/z13-touchscreen
getfacl -p "$(readlink -f /dev/input/z13-touchscreen)" | grep "^user:$USER" && echo "OK: touchscreen access" || echo "FAILED: no access"
