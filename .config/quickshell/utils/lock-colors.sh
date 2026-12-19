#!/usr/bin/env bash
# Usage: lock-colors.sh [key=#rrggbb ...]
# Hands the wallpaper palette to the lock (lock/, its own qs instance) as a small
# JSON object it reads on start. No colours -> {} and the lock keeps its own.
# Keys: accent ink inkSoft inkFaint inkWhisper wrong surface item onAccent.
# The file is only rewritten when something changed.
set -eu

f="${LOCK_COLORS_FILE:-${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/lock-colors.json}"
keys=" accent ink inkSoft inkFaint inkWhisper wrong surface item onAccent "
json=""
for kv in "$@"; do
    k="${kv%%=*}"; v="${kv#*=}"
    [[ "$keys" == *" $k "* ]] || { echo "lock-colors: unknown key: $k" >&2; exit 1; }
    [[ "$v" =~ ^#[0-9a-fA-F]{6}$ ]] || { echo "lock-colors: not a colour: $v" >&2; exit 1; }
    json+="${json:+,}\"$k\":\"$v\""
done
new="{$json}"

mkdir -p "$(dirname "$f")"
if [[ ! -f "$f" || "$(cat "$f")" != "$new" ]]; then
    printf '%s' "$new" > "$f.tmp$$" && mv "$f.tmp$$" "$f"
fi
