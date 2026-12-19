#!/usr/bin/env bash
# Z13 tablet mode = detachable keyboard (USB 0b05:1a30) absent.
# The firmware sends no SW_TABLET_MODE, so we watch the USB device instead.
#   tablet-watch.sh --once  -> prints on|off and exits
#   tablet-watch.sh         -> prints the state, then each change (read by lib/TabletMode.qml)
ROOT="${TABLET_USB_ROOT:-/sys/bus/usb/devices}"
POLL="${TABLET_POLL:-1}"

state() {
    local d
    for d in "$ROOT"/*; do
        [[ -r $d/idVendor && -r $d/idProduct ]] || continue
        [[ $(<"$d/idVendor") == 0b05 && $(<"$d/idProduct") == 1a30 ]] && { echo off; return; }
    done
    echo on
}

if [[ ${1:-} == --once ]]; then state; exit 0; fi

last=""
while :; do
    cur=$(state)
    [[ $cur != "$last" ]] && { echo "$cur"; last=$cur; }
    sleep "$POLL"
done
