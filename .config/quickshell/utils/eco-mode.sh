#!/usr/bin/env bash
# Z13 eco mode: everything that drains the battery without being needed, cut in one go
# from the dashboard button (lib/EcoMode.qml), and restored as it was on the way back.
#   eco-mode.sh on|off|toggle|status|config
# What "on" does (each action can be turned off in the settings panel):
#   - internal screen at 60 Hz (same resolution)
#   - keyboard backlight off (the lightbar follows, niri/scripts/lightbar.py)
#   - screen brightness capped at ECO_BRIGHTNESS % (if it is above)
#   - power-saver profile (power-profiles-daemon)
#   - panel power saving (ABM) at 3, if z13/install-panel-power.sh has been run
#     (applied on a refresh rate change: without one, no effect until the next)
# Neither Bluetooth nor apps are touched (Discord notifications, BT mouse).
# The previous state is kept in $XDG_RUNTIME_DIR, so it is forgotten on reboot
# (and a reboot puts the screen back to its niri config refresh rate anyway).
set -uo pipefail

# Values from the settings panel (Eco mode section); ECO_* variables take precedence.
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

# "2560x1600@180.000" for the screen's current mode
current_mode() {
    niri msg -j outputs 2>/dev/null | python3 -c '
import json, sys
o = json.load(sys.stdin).get(sys.argv[1])
m = o and o["current_mode"] is not None and o["modes"][o["current_mode"]]
if m: print("%dx%d@%.3f" % (m["width"], m["height"], m["refresh_rate"] / 1000))
' "$OUTPUT"
}

# the mode closest to ECO_HZ at the current resolution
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

    # ABM before the refresh rate: amdgpu only applies it on a screen mode change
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

    [[ -n "$abm" && -w "$ABM_FILE" ]] && echo "$abm" > "$ABM_FILE"   # before the refresh rate, as when turning on
    [[ -n "$mode" ]] && niri msg output "$OUTPUT" mode "$mode"
    [[ -n "$kbd" ]] && asusctl leds set "$kbd" >/dev/null 2>&1
    # brightness is only restored if it hasn't moved since (otherwise keep the choice made in between)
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
