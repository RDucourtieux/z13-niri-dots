#!/usr/bin/env bash
# Mode éco du Z13 : tout ce qui use la batterie sans servir, coupé d'un coup
# depuis le bouton du dashboard (lib/EcoMode.qml), et remis comme avant au retour.
#   eco-mode.sh on|off|toggle|status|config
# Ce que fait "on" (chaque action se coupe dans le panneau de réglages) :
#   - écran interne en 60 Hz (même résolution)
#   - rétroéclairage clavier coupé (la vitre suit, niri/scripts/lightbar.py)
#   - luminosité de l'écran plafonnée à ECO_BRIGHTNESS % (si elle est au-dessus)
#   - profil power-saver (power-profiles-daemon)
#   - économie d'énergie de la dalle (ABM) à 3, si z13/install-panel-power.sh est passé
#     (pris en compte au changement de fréquence : sans lui, pas d'effet avant le prochain)
# Ni le Bluetooth ni les applis ne sont touchés (notifications Discord, souris BT).
# L'état d'avant est gardé dans $XDG_RUNTIME_DIR, donc oublié au redémarrage
# (et le redémarrage remet de toute façon l'écran à sa fréquence de la config niri).
set -uo pipefail

# Valeurs du panneau de réglages (section Mode éco) ; les variables ECO_* passent devant.
SETTING="$(dirname "$(readlink -f "$0")")/setting.sh"
OUTPUT="${ECO_OUTPUT:-eDP-1}"
ECO_HZ="${ECO_HZ:-$(bash "$SETTING" ecoRefreshHz 60)}"
ECO_BRIGHTNESS="${ECO_BRIGHTNESS:-$(bash "$SETTING" ecoBrightness 30)}"
ECO_KBD="${ECO_KBD:-$(bash "$SETTING" ecoKbdOff true)}"
ECO_PROFILE="${ECO_PROFILE:-$(bash "$SETTING" ecoPowerSaver true)}"
ECO_ABM_ON="${ECO_ABM_ON:-$(bash "$SETTING" ecoAbm true)}"
ECO_ABM="${ECO_ABM:-3}"
STATE="${ECO_STATE:-${XDG_RUNTIME_DIR:-/tmp}/z13-eco-mode.state}"
ABM_FILE="${ECO_ABM_FILE:-$(ls /sys/class/drm/card*-"$OUTPUT"/amdgpu/panel_power_savings 2>/dev/null | head -1)}"

is_on() { [[ -f "$STATE" ]]; }

# "2560x1600@180.000" pour le mode courant de l'écran
current_mode() {
    niri msg -j outputs 2>/dev/null | python3 -c '
import json, sys
o = json.load(sys.stdin).get(sys.argv[1])
m = o and o["current_mode"] is not None and o["modes"][o["current_mode"]]
if m: print("%dx%d@%.3f" % (m["width"], m["height"], m["refresh_rate"] / 1000))
' "$OUTPUT"
}

# le mode le plus proche de ECO_HZ à la résolution courante
eco_mode() {
    niri msg -j outputs 2>/dev/null | python3 -c '
import json, sys
o = json.load(sys.stdin).get(sys.argv[1])
if not o or o["current_mode"] is None: sys.exit()
cur = o["modes"][o["current_mode"]]
same = [m for m in o["modes"] if (m["width"], m["height"]) == (cur["width"], cur["height"])]
m = min(same, key=lambda m: abs(m["refresh_rate"] - float(sys.argv[2]) * 1000))
print("%dx%d@%.3f" % (m["width"], m["height"], m["refresh_rate"] / 1000))
' "$OUTPUT" "$ECO_HZ"
}

kbd_get() { asusctl leds get 2>/dev/null | grep -oiE 'off|low|med|high' | tail -1 | tr 'A-Z' 'a-z'; }

turn_on() {
    is_on && return 0
    local mode bri kbd profile abm=""
    mode=$(current_mode)
    bri=$(brightnessctl -c backlight get 2>/dev/null)
    kbd=$(kbd_get)
    profile=$(powerprofilesctl get 2>/dev/null)
    [[ -r "$ABM_FILE" ]] && abm=$(cat "$ABM_FILE")
    printf 'mode=%s\nbrightness=%s\nkbd=%s\nprofile=%s\nabm=%s\n' \
        "$mode" "$bri" "$kbd" "$profile" "$abm" > "$STATE"

    # l'ABM avant la fréquence : amdgpu ne l'applique qu'au changement de mode de l'écran
    [[ "$ECO_ABM_ON" == true && -w "$ABM_FILE" ]] && echo "$ECO_ABM" > "$ABM_FILE"
    local target; target=$(eco_mode)
    [[ -n "$target" && "$target" != "$mode" ]] && niri msg output "$OUTPUT" mode "$target"
    [[ "$ECO_KBD" == true ]] && asusctl leds set off >/dev/null 2>&1
    local pct; pct=$(brightnessctl -c backlight -m 2>/dev/null | cut -d, -f4 | tr -d '%')
    [[ -n "$pct" && "$pct" -gt "$ECO_BRIGHTNESS" ]] && brightnessctl -q -c backlight set "${ECO_BRIGHTNESS}%"
    echo "brightness_eco=$(brightnessctl -c backlight get 2>/dev/null)" >> "$STATE"
    [[ "$ECO_PROFILE" == true ]] && powerprofilesctl set power-saver
    return 0
}

turn_off() {
    is_on || return 0
    local mode="" brightness="" brightness_eco="" kbd="" profile="" abm=""
    while IFS='=' read -r k v; do
        case "$k" in mode|brightness|brightness_eco|kbd|profile|abm) printf -v "$k" '%s' "$v" ;; esac
    done < "$STATE"

    [[ -n "$abm" && -w "$ABM_FILE" ]] && echo "$abm" > "$ABM_FILE"   # avant la fréquence, comme à l'activation
    [[ -n "$mode" ]] && niri msg output "$OUTPUT" mode "$mode"
    [[ -n "$kbd" ]] && asusctl leds set "$kbd" >/dev/null 2>&1
    # la luminosité n'est remise que si elle n'a pas bougé depuis (sinon on garde le choix fait entre-temps)
    [[ -n "$brightness" && "$(brightnessctl -c backlight get 2>/dev/null)" == "$brightness_eco" ]] \
        && brightnessctl -q -c backlight set "$brightness"
    [[ -n "$profile" ]] && powerprofilesctl set "$profile"
    rm -f "$STATE"
}

case "${1:-status}" in
    on) turn_on ;;
    off) turn_off ;;
    toggle) if is_on; then turn_off; else turn_on; fi ;;
    status) is_on && echo on || echo off ;;
    config) echo "hz=$ECO_HZ brightness=$ECO_BRIGHTNESS kbd=$ECO_KBD profile=$ECO_PROFILE abm=$ECO_ABM_ON" ;;
    *) echo "usage: $0 on|off|toggle|status|config" >&2; exit 2 ;;
esac
