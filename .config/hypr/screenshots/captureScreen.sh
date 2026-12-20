#!/bin/bash
# Whole focused screen, no selection: the hub's screenshot button, for tablet mode.
# Saved next to captureArea.sh's shots, copied, and announced with a preview.
set -euo pipefail

dir="$HOME/Pictures/Screenshots"
mkdir -p "$dir"
file="$dir/$(date +'%s_grim.png')"

out=$(niri msg -j focused-output 2>/dev/null | jq -r '.name // empty' || true)
if [ -n "$out" ]; then
  grim -o "$out" "$file"
else
  grim "$file"
fi

if command -v wl-copy >/dev/null 2>&1; then
  wl-copy --type image/png < "$file"
fi

notify-send -a "Screenshot" -i "$file" -h "string:image-path:$file" \
  "Screenshot saved" "Copied, and saved to ${file/#$HOME/\~}"
