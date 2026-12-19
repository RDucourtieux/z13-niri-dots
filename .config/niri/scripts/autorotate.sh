#!/usr/bin/env bash
# Rotation automatique de l'écran interne du Z13 pour niri.
# Lit l'orientation via iio-sensor-proxy (monitor-sensor) et applique
# la rotation avec `niri msg output`. Le tactile et le stylet suivent
# (map-to-output dans cfg/input.kdl).
#
#   autorotate.sh                -> surveille le capteur (lancé au démarrage de niri)
#   autorotate.sh --toggle-lock  -> verrouille / déverrouille la rotation (Mod+Alt+R)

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
        notify-send -a "Rotation" -t 1500 "Rotation automatique activée"
        [[ -s $STATE ]] && apply "$(<"$STATE")"
    else
        touch "$LOCK"
        notify-send -a "Rotation" -t 1500 "Rotation verrouillée"
    fi
    exit 0
fi

# Une seule instance (au cas où niri recharge l'autostart)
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
