#!/usr/bin/env bash
# Idle handling for the surface-dots session (swayidle, instead of hypridle). Timeouts are
# set in the settings panel (screen and sleep section), 0 = step disabled:
#   idleDimMin (4 min)   -> screen at 10 % (restored on activity)
#   idleLockMin (5 min)  -> lock (Quickshell lock screen)
#   idleOffMin (10 min)  -> screens off
#   before suspend -> lock; on resume -> show the prompt again
# Restarted by the shell when a timeout changes: the previous instance is replaced.
# -w makes swayidle wait for each command, so the lock runs in the
# background (&); otherwise swayidle stays blocked for the whole time it is locked
# and, on unlock, replays a lock for any suspend that happened in the meantime.
# bin/lock (flock) keeps a single lock screen.
# IDLE_DRY_RUN=1 prints the command without running anything (tests).
LOCK="$HOME/.config/quickshell/lock/bin/lock"
SETTING="$HOME/.config/quickshell/utils/setting.sh"
dim=$(bash "$SETTING" idleDimMin 4)
lock=$(bash "$SETTING" idleLockMin 5)
off=$(bash "$SETTING" idleOffMin 10)

args=()
(( dim > 0 ))  && args+=(timeout $((dim * 60)) 'brightnessctl -s set 10%' resume 'brightnessctl -r')
(( lock > 0 )) && args+=(timeout $((lock * 60)) 'loginctl lock-session')
(( off > 0 ))  && args+=(timeout $((off * 60)) 'niri msg action power-off-monitors' resume 'niri msg action power-on-monitors')

if [[ -n "${IDLE_DRY_RUN:-}" ]]; then
    echo swayidle -w "${args[@]}"
    exit 0
fi
pkill -x swayidle
exec swayidle -w "${args[@]}" \
    lock "$LOCK &" \
    before-sleep 'loginctl lock-session' \
    after-resume "$LOCK wake"
