#!/usr/bin/env bash
# Usage: login-theme.sh <wallpaper> [key=#rrggbb ...]
# Hands the wallpaper and theme colours to the "surface" SDDM theme. sddm can't
# read ~, so they go to /var/lib/sddm-surface (owned by the user, created once by
# ~/z13-niri-dots/sddm/install-surface.sh), which the theme's theme.conf.user points at.
# The avatar ($LOGIN_AVATAR, default quickshell's profile.jpg) goes along too.
# Keys: accent ink inkSoft inkFaint inkWhisper wrong surface item onAccent.
# Files are only rewritten when something changed.
set -eu

dir="${LOGIN_THEME_DIR:-/var/lib/sddm-surface}"
[[ -d "$dir" && -w "$dir" ]] || { echo "login-theme: $dir missing, run sddm/install-surface.sh" >&2; exit 0; }

wp="${1:-}"; shift || true
[[ -f "$wp" ]] || { echo "login-theme: no wallpaper: $wp" >&2; exit 1; }
keys=" accent ink inkSoft inkFaint inkWhisper wrong surface item onAccent "
colours=""
for kv in "$@"; do
    k="${kv%%=*}"; v="${kv#*=}"
    [[ "$keys" == *" $k "* ]] || { echo "login-theme: unknown key: $k" >&2; exit 1; }
    [[ "$v" =~ ^#[0-9a-fA-F]{6}$ ]] || { echo "login-theme: not a colour: $v" >&2; exit 1; }
    colours+="$k=$v"$'\n'
done

ext="${wp##*.}"; ext="${ext,,}"
[[ "$ext" =~ ^(jpg|jpeg|png|webp)$ ]] || ext=jpg
bg="$dir/background.$ext"
if ! cmp -s "$wp" "$bg"; then
    cp "$wp" "$bg.tmp$$" && chmod 644 "$bg.tmp$$" && mv "$bg.tmp$$" "$bg"
fi
for old in "$dir"/background.*; do
    [[ "$old" == "$bg" || "$old" == *.tmp* ]] || rm -f "$old"
done

face="${LOGIN_AVATAR:-$HOME/.config/quickshell/profile.jpg}"
avatar=""
if [[ -f "$face" ]]; then
    if ! cmp -s "$face" "$dir/avatar.jpg"; then
        cp "$face" "$dir/avatar.jpg.tmp$$" && chmod 644 "$dir/avatar.jpg.tmp$$" && mv "$dir/avatar.jpg.tmp$$" "$dir/avatar.jpg"
    fi
    avatar="avatar=$dir/avatar.jpg"$'\n'
fi

conf="$dir/theme.conf.user"
new="[General]
background=$bg
$avatar$colours"
if [[ ! -f "$conf" || "$(cat "$conf")" != "${new%$'\n'}" ]]; then
    printf '%s' "$new" > "$conf.tmp$$" && chmod 644 "$conf.tmp$$" && mv "$conf.tmp$$" "$conf"
fi
