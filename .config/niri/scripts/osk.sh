#!/usr/bin/env bash
# On-screen keyboard (wvkbd) for tablet mode.
#
#   osk.sh --start   -> starts wvkbd hidden (when niri starts)
#   osk.sh           -> shows / hides the keyboard (Mod+Alt+K)
#   osk.sh --show    -> shows the keyboard (Z13 panel)
#   osk.sh --hide    -> hides the keyboard (Z13 panel)
#
# The state (on/off) is written to $XDG_RUNTIME_DIR/osk-visible for the Z13 panel.
# Accents: Cmp key + letter (Cmp + e -> é è ê ë ...).

STATE="${XDG_RUNTIME_DIR:-/tmp}/osk-visible"

start() {
    wvkbd-mobintl --hidden \
        -H 400 -L 300 \
        -l full,special,emoji \
        --landscape-layers landscape,special,emoji \
        "$@" &
    disown
    echo off > "$STATE"
}

running() { pgrep -x wvkbd-mobintl >/dev/null; }

show() {
    # Not running yet: start it before showing it
    running || { start; sleep 0.3; }
    pkill -USR2 -x wvkbd-mobintl
    echo on > "$STATE"
}

hide() {
    running && pkill -USR1 -x wvkbd-mobintl
    echo off > "$STATE"
}

case ${1:-} in
    --start) running || start ;;
    --show)  show ;;
    --hide)  hide ;;
    *)       [[ $(cat "$STATE" 2>/dev/null) == on ]] && hide || show ;;
esac
exit 0
