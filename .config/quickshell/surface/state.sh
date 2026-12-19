#!/bin/bash
# ROG Flow Z13 panel backend, no root needed.
#   state.sh                 -> key=value lines (read by Surface.qml)
#   state.sh set <key> <val> -> apply one setting; exit 2 on a bad key/value
set -u

BAT=/sys/class/power_supply/BAT0
RUN="${XDG_RUNTIME_DIR:-/tmp}"
SCRIPTS="$HOME/.config/niri/scripts"
ROT_LOCK="$RUN/niri-rotation-lock"
OSK_STATE="$RUN/osk-visible"

hwmon() { # hwmon <name> <file> -> first match
    local h
    for h in /sys/class/hwmon/hwmon*; do
        [[ $(cat "$h/name" 2>/dev/null) == "$1" && -r $h/$2 ]] && { cat "$h/$2"; return; }
    done
    return 1
}

if [[ ${1:-} == set ]]; then
    key=${2:-} val=${3:-}
    case $key in
        profile)
            [[ $val =~ ^(power-saver|balanced|performance)$ ]] || { echo "profil inconnu : $val" >&2; exit 2; }
            exec powerprofilesctl set "$val" ;;
        limit)
            [[ $val =~ ^(60|80|100)$ ]] || { echo "limite refusée : $val (60, 80 ou 100)" >&2; exit 2; }
            exec asusctl battery limit "$val" ;;
        rotation)
            [[ $val =~ ^(auto|locked)$ ]] || { echo "rotation inconnue : $val" >&2; exit 2; }
            cur=auto; [[ -e $ROT_LOCK ]] && cur=locked
            [[ $cur == "$val" ]] || exec "$SCRIPTS/autorotate.sh" --toggle-lock
            exit 0 ;;
        osk)
            [[ $val =~ ^(on|off)$ ]] || { echo "clavier : on ou off" >&2; exit 2; }
            [[ $val == on ]] && exec "$SCRIPTS/osk.sh" --show
            exec "$SCRIPTS/osk.sh" --hide ;;
        *)
            echo "clé inconnue : $key" >&2; exit 2 ;;
    esac
fi

echo "profile=$(powerprofilesctl get 2>/dev/null || echo balanced)"
stop=$(cat $BAT/charge_control_end_threshold 2>/dev/null || echo 100)
echo "limit=$stop"
[[ -e $ROT_LOCK ]] && echo "rotation=locked" || echo "rotation=auto"
[[ $(cat "$OSK_STATE" 2>/dev/null) == on ]] && echo "osk=on" || echo "osk=off"

status=$(cat $BAT/status)
echo "status=$status"
echo "pct=$(cat $BAT/capacity)"
echo "stop=$stop"
# The Z13 reports energy (µWh) and power (µW), not charge/current
awk -v now="$(cat $BAT/energy_now)" -v full="$(cat $BAT/energy_full)" \
    -v pw="$(cat $BAT/power_now)" -v stop="$stop" -v st="$status" 'BEGIN {
  printf "watts=%.1f\n", pw / 1e6
  if (pw <= 0) { print "hours=-1"; exit }
  if (st == "Discharging") printf "hours=%.3f\n", now / pw
  else printf "hours=%.3f\n", (full * stop / 100 - now) / pw
}'

t=$(hwmon k10temp temp1_input); echo "temp=$(( ${t:-0} / 1000 ))"
g=$(hwmon amdgpu temp1_input);  echo "gpu=$(( ${g:-0} / 1000 ))"
echo "fan=$(hwmon asus fan1_input || echo 0)"
echo "fan2=$(hwmon asus fan2_input || echo 0)"
awk '/^MemTotal/ { t = $2 } /^MemAvailable/ { a = $2 } END { printf "mem=%.1f\n", (t - a) / 1048576 }' /proc/meminfo
