#!/usr/bin/env bash
# On-screen keyboard (kyo-osk, built by z13/install-osk.sh) for tablet mode.
#
#   osk.sh --start          -> starts kyo-osk (when niri starts); it shows itself on
#                              text fields in tablet mode
#   osk.sh                  -> shows / hides the keyboard (Mod+Alt+K, bottom-edge swipe)
#   osk.sh --show / --hide  -> shows / hides the keyboard (Z13 panel)
#   osk.sh --tablet on|off  -> tablet mode changed (lib/TabletMode.qml)
#
# kyo-osk writes $XDG_RUNTIME_DIR/osk-visible (on/off) and kyo-osk-height itself.

OSK="$HOME/.local/bin/kyo-osk"
command -v kyo-osk >/dev/null && OSK="$(command -v kyo-osk)"

running() { pgrep -x kyo-osk >/dev/null; }

start() {
    local tablet
    tablet="$("$HOME/.config/quickshell/utils/tablet-watch.sh" --once 2>/dev/null || echo off)"
    setsid -f "$OSK" --tablet "$tablet" >/dev/null 2>&1 </dev/null
    # wait for its socket, so a command sent right after reaches it
    for _ in $(seq 20); do "$OSK" msg tablet "$tablet" 2>/dev/null && return; sleep 0.1; done
}

msg() { "$OSK" msg "$@" >/dev/null 2>&1; }

case ${1:-} in
    --start)  running || start ;;
    --show)   running || start; msg show ;;
    --hide)   running && msg hide ;;
    --tablet) running && msg tablet "${2:-off}" ;;
    *)        running || start; msg toggle ;;
esac
exit 0
