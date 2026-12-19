#!/usr/bin/env bash
# Tests for scripts/wallpaper.sh with fake awww/niri. Run: bash tests/wallpaper.test.sh
set -u
W="$(cd "$(dirname "$0")/.." && pwd)/wallpaper.sh"
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir -p "$t/bin" "$t/home/.cache/awww/0.12.1" "$t/home/.cache/quickshell" "$t/home/.config/surface-dots"
cat > "$t/bin/awww" <<EOF
#!/bin/bash
echo "\$*" >> "$t/calls"
EOF
cat > "$t/bin/niri" <<'EOF'
#!/bin/bash
echo '{"eDP-1":{"make":"Test","model":"Panel","current_mode":0}}'
EOF
chmod +x "$t/bin/awww" "$t/bin/niri"
printf 'WALLPAPER_DARK="%s"\nWALLPAPER_LIGHT="%s"\n' "$t/dark.jpg" "$t/light.jpg" > "$t/theme-mode.sh"
touch "$t/dark.jpg" "$t/light.jpg" "$t/mine.jpg" "$t/conf.jpg"
run() { : > "$t/calls"; HOME="$t/home" PATH="$t/bin:$PATH" THEME_SCRIPT="$t/theme-mode.sh" bash "$W" "$@"; }

# nothing cached: theme wallpaper
run
grep -q "img -o eDP-1 $t/dark.jpg" "$t/calls" && ok "no cache -> theme wallpaper" || bad "no cache -> theme wallpaper"

# the wallpaper chosen last (awww cache) survives a login: awww-daemon already restored it
printf '\0crop:center\0Lanczos3\0%s' "$t/mine.jpg" | tr '\0' '|' > "$t/home/.cache/awww/0.12.1/eDP-1"
run
! grep -q "img" "$t/calls" && ok "cached wallpaper kept" || bad "cached wallpaper kept (calls: $(cat "$t/calls"))"

# cached file deleted since: back to the theme wallpaper
rm "$t/mine.jpg"
run
grep -q "img -o eDP-1 $t/dark.jpg" "$t/calls" && ok "missing cached file -> theme wallpaper" || bad "missing cached file -> theme wallpaper"

# ~/.config/surface-dots/wallpapers.conf overrides the theme defaults, like theme-mode.sh
printf 'WALLPAPER_DARK="%s"\n' "$t/conf.jpg" > "$t/home/.config/surface-dots/wallpapers.conf"
run
grep -q "img -o eDP-1 $t/conf.jpg" "$t/calls" && ok "wallpapers.conf honoured" || bad "wallpapers.conf honoured"

exit $fail
