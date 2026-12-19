#!/bin/bash

set -u

THEME_SCRIPT="${THEME_SCRIPT:-$HOME/.config/quickshell/utils/theme-mode.sh}"
STATE_FILE="$HOME/.cache/quickshell/theme_mode"
# Optional per-monitor override. Set both to give one display a wallpaper of its
# own; leave either empty and every display gets the theme wallpaper.
# MONITOR_MATCH is matched against "make model" in `niri msg --json outputs`.
MONITOR_MATCH="${MONITOR_MATCH:-}"
MONITOR_WALLPAPER="${MONITOR_WALLPAPER:-}"

command -v awww >/dev/null 2>&1 || exit 0

TRANSITION=()
if [[ "${1:-}" == "--transition" ]]; then
  TRANSITION=(--transition-type wipe --transition-pos center --transition-step 90 --transition-duration 1.2)
fi

# WALLPAPER_DARK / WALLPAPER_LIGHT, then the user's override, like theme-mode.sh
eval "$(grep -E '^WALLPAPER_(DARK|LIGHT)=' "$THEME_SCRIPT")"
[[ -f "$HOME/.config/surface-dots/wallpapers.conf" ]] && . "$HOME/.config/surface-dots/wallpapers.conf"

# awww-daemon puts back the last wallpaper of each output from its cache
# (~/.cache/awww/<version>/<output>, "...|<path>"). Keep it while the file
# exists: otherwise every login would replace the wallpaper picked in the panel.
awww_cache="$(ls -d "$HOME"/.cache/awww/*/ 2>/dev/null | sort -V | tail -1)"
cached_wallpaper() {
  [[ -n "$awww_cache" && -f "$awww_cache$1" ]] || return 1
  local p; p="$(tr '\0' '|' < "$awww_cache$1" | awk -F'|' '{print $NF}')"
  [[ -f "$p" ]]
}

mode="$(cat "$STATE_FILE" 2>/dev/null || echo dark)"
if [[ "$mode" == "light" ]]; then
  theme_wallpaper="$WALLPAPER_LIGHT"
else
  theme_wallpaper="$WALLPAPER_DARK"
fi

if ! monitors="$(niri msg --json outputs 2>/dev/null | jq -r 'to_entries[] | select(.value.current_mode != null) | "\(.key) \(.value.make) \(.value.model)"')" \
   || [[ -z "$monitors" ]]; then
  [[ -f "$theme_wallpaper" ]] && awww img "$theme_wallpaper" ${TRANSITION[@]+"${TRANSITION[@]}"}
  exit 0
fi

# Only enabled outputs show up here
while read -r name desc; do
  cached_wallpaper "$name" && continue
  if [[ -n "$MONITOR_MATCH" && -n "$MONITOR_WALLPAPER" && "$desc" == *"$MONITOR_MATCH"* ]]; then
    wallpaper="$MONITOR_WALLPAPER"
  else
    wallpaper="$theme_wallpaper"
  fi
  [[ -f "$wallpaper" ]] && awww img -o "$name" "$wallpaper" ${TRANSITION[@]+"${TRANSITION[@]}"}
done <<< "$monitors"
