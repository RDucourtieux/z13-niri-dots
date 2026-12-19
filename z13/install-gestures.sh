#!/usr/bin/env bash
# Gestes tactiles : installe python-evdev et la règle udev qui donne accès à l'écran tactile.
set -euo pipefail
cd "$(dirname "$0")"

# touchd (~/.config/niri/scripts/touchd) lit l'écran tactile avec python-evdev ;
# /dev/uinput (écran tactile et trackpad virtuels) est déjà accessible à la session.
sudo pacman -S --needed python-evdev

sudo install -Dm644 etc/udev/rules.d/70-z13-touchscreen.rules /etc/udev/rules.d/70-z13-touchscreen.rules
sudo udevadm control --reload-rules
sudo udevadm trigger --action=change --subsystem-match=input
sudo udevadm settle

echo
ls -l /dev/input/z13-touchscreen
getfacl -p "$(readlink -f /dev/input/z13-touchscreen)" | grep "^user:$USER" && echo "OK : accès à l'écran tactile" || echo "ÉCHEC : pas d'accès"
