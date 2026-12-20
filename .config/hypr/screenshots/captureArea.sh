#!/bin/bash
set -euo pipefail

# 1. Get Selection Geometry (Esc => exit cleanly)
geom=$(slurp || true)
[ -z "$geom" ] && exit 1

# 2. Define Filename
dir="$HOME/Pictures/Screenshots"
mkdir -p "$dir"
file="$dir/$(date +'%s_grim.png')"

# 3. Capture the Screenshot
grim -g "$geom" "$file"

# 3.5 Copy immediately (raw capture)
if command -v wl-copy >/dev/null 2>&1; then
  wl-copy --type image/png < "$file"
fi

# 4. Audio Feedback
if command -v play >/dev/null 2>&1; then
  play "$HOME/.config/hypr/assets/sounds/camera-shutter.ogg" >/dev/null 2>&1 &
fi

# 5. Open Swappy. Closed with Esc, it overwrites $file with the final buffer.
#    Its Copy and Save buttons close it too (early_exit in ~/.config/swappy/config,
#    since it has no close button for touch), and then it does not write $file:
#    Copy has put the edited image in the clipboard, Save wrote it to save_dir.
before=$(stat -c %Y.%s "$file")
swappy -f "$file" -o "$file"

# 6. Copy again only if Swappy rewrote $file (it may hold drawings now); after
#    its own Copy, the clipboard already has the edited image.
if [ "$(stat -c %Y.%s "$file")" != "$before" ] && command -v wl-copy >/dev/null 2>&1; then
  wl-copy --type image/png < "$file"
fi
