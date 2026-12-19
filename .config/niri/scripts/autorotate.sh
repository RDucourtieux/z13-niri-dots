#!/usr/bin/env bash
# Auto-rotation of the Z13's internal screen for niri.
# Reads the orientation from iio-sensor-proxy (monitor-sensor) and applies
# it with `niri msg output`. Touch and pen follow
# (map-to-output in cfg/input.kdl).
#
#   autorotate.sh                -> watches the sensor (started with niri)
#   autorotate.sh --toggle-lock  -> locks / unlocks rotation (Mod+Alt+R)

OUTPUT="eDP-1"
LOCK="${XDG_RUNTIME_DIR:-/tmp}/niri-rotation-lock"
STATE="${XDG_RUNTIME_DIR:-/tmp}/niri-rotation-last"

apply() {
    local t
    case "$1" in
        normal)    t=normal ;;
        bottom-up) t=180 ;;
        left-up)   t=90 ;;
        right-up)  t=270 ;;
        *)         return ;;
    esac
    niri msg output "$OUTPUT" transform "$t"
}

if [[ $1 == --toggle-lock ]]; then
    if [[ -e $LOCK ]]; then
        rm -f "$LOCK"
        notify-send -a "Rotation" -t 1500 "Auto-rotation enabled"
        [[ -s $STATE ]] && apply "$(<"$STATE")"
    else
        touch "$LOCK"
        notify-send -a "Rotation" -t 1500 "Rotation locked"
    fi
    exit 0
fi

# Single instance (in case niri reruns autostart)
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/niri-autorotate.pid"
flock -n 9 || exit 0

monitor-sensor --accel | while read -r line; do
    case "$line" in
        *"orientation changed:"*)
            o="${line##*: }"
            echo "$o" >"$STATE"
            [[ -e $LOCK ]] || apply "$o"
            ;;
    esac
done
