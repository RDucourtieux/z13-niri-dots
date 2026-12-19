#!/usr/bin/env bash
# Lets the session write to the Z13 window light (udev uaccess rule), sudo.
set -euo pipefail
here="$(dirname "$(readlink -f "$0")")"
sudo install -Dm644 "$here/etc/udev/rules.d/70-z13-lightbar.rules" /etc/udev/rules.d/70-z13-lightbar.rules
sudo udevadm control --reload
sudo udevadm trigger --subsystem-match=hidraw --action=change
sudo udevadm settle
sleep 1
for n in /dev/hidraw*; do
    [[ -w $n ]] && grep -qi 18C6 "/sys/class/hidraw/${n#/dev/}/device/uevent" && echo "ok : $n accessible"
done
for n in /dev/hidraw*; do
    grep -qi 18C6 "/sys/class/hidraw/${n#/dev/}/device/uevent" && [[ ! -w $n ]] && echo "ÉCHEC : $n pas accessible"
done
