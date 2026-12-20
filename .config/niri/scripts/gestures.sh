#!/usr/bin/env bash
# Touch gestures for the "niri (surface)" session: starts touchd (scripts/touchd/)
# and restarts it if it stops. If touchd dies, the touchscreen works directly.
#   3 fingers ← → ↑ ↓ / 4 fingers ↑ ↓: niri touchpad gestures (the view follows the fingers)
#   3-finger tap: window menu (width, workspace, fullscreen, float, close) for the focused window
#   swipe from an edge: bottom ↑ on-screen keyboard · right ← hub · top ↓ Z13 panel · left → back (mouse "back" button)
# Requires: z13/install-gestures.sh (python-evdev + access to the touchscreen).
DIR="$(dirname "$(readlink -f "$0")")"
DEV="/dev/input/z13-touchscreen"

# Turned off in the settings panel (Z13 section, touchGestures): nothing to start.
[[ "$(bash "$HOME/.config/quickshell/utils/setting.sh" touchGestures true)" == false ]] && exit 0

exec 9>"${XDG_RUNTIME_DIR:-/tmp}/niri-gestures.lock"
flock -n 9 || exit 0

child=""
trap '[[ -n $child ]] && kill "$child" 2>/dev/null' EXIT
trap 'exit 0' TERM INT

while :; do
    if [[ ! -r $DEV ]] || ! python3 -c 'import evdev' 2>/dev/null; then sleep 5; continue; fi
    python3 "$DIR/touchd/touchd.py" &
    child=$!
    wait "$child"
    child=""
    sleep 2   # avoid a tight loop if touchd fails at startup
done
