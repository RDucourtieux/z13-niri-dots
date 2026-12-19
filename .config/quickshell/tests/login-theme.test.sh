#!/usr/bin/env bash
# Tests for utils/login-theme.sh. Run: bash tests/login-theme.test.sh
set -u
S="$(dirname "$0")/../utils/login-theme.sh"
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
dir="$tmp/sddm-surface"
printf 'jpeg one' > "$tmp/one.jpg"; printf 'png two' > "$tmp/two.png"
face="$tmp/face.jpg"
run() { LOGIN_THEME_DIR=$dir LOGIN_AVATAR=$face bash "$S" "$@"; }

# not installed yet (no shared directory): quiet no-op
run "$tmp/one.jpg" accent=#a1c2e3 2>/dev/null && [[ ! -e "$dir" ]] && ok "no directory -> no-op" || bad "no directory -> no-op"

mkdir -p "$dir"
run "$tmp/one.jpg" accent=#a1c2e3 surface=#101418
conf="$dir/theme.conf.user"
cmp -s "$dir/background.jpg" "$tmp/one.jpg" && ok "wallpaper copied" || bad "wallpaper copied"
grep -qx '\[General\]' "$conf" && ok "General section" || bad "General section"
grep -qx "background=$dir/background.jpg" "$conf" && ok "background points at the copy" || bad "background points at the copy"
grep -qx 'accent=#a1c2e3' "$conf" && grep -qx 'surface=#101418' "$conf" && ok "colours written" || bad "colours written"

# same input again: nothing rewritten, sddm sees no change
touch -d '2000-01-01' "$conf" "$dir/background.jpg"
run "$tmp/one.jpg" accent=#a1c2e3 surface=#101418
old=$(date -d '2000-01-01' +%s)
[[ $(stat -c %Y "$conf") == "$old" && $(stat -c %Y "$dir/background.jpg") == "$old" ]] \
    && ok "unchanged input leaves files alone" || bad "unchanged input leaves files alone"

# new wallpaper with another extension replaces the old copy, colours can go
run "$tmp/two.png"
cmp -s "$dir/background.png" "$tmp/two.png" && [[ ! -e "$dir/background.jpg" ]] \
    && ok "new wallpaper replaces the old one" || bad "new wallpaper replaces the old one"
grep -qx "background=$dir/background.png" "$conf" && ! grep -q '^accent=' "$conf" \
    && ok "no colours -> theme defaults" || bad "no colours -> theme defaults"

# bad input refused, previous files kept
run "$tmp/two.png" 'accent=red"' 2>/dev/null && bad "bad colour refused" || ok "bad colour refused"
run "$tmp/two.png" evil=#000000 2>/dev/null && bad "unknown key refused" || ok "unknown key refused"
run "$tmp/missing.jpg" 2>/dev/null && bad "missing wallpaper refused" || ok "missing wallpaper refused"
grep -qx "background=$dir/background.png" "$conf" && ok "files kept after bad input" || bad "files kept after bad input"

# the avatar (quickshell's profile.jpg) goes along, sddm can't read ~
printf 'face one' > "$face"
run "$tmp/two.png"
cmp -s "$dir/avatar.jpg" "$face" && grep -qx "avatar=$dir/avatar.jpg" "$conf" \
    && ok "avatar copied and pointed at" || bad "avatar copied and pointed at"
printf 'face two' > "$face"
run "$tmp/two.png"
cmp -s "$dir/avatar.jpg" "$face" && ok "new avatar replaces the old one" || bad "new avatar replaces the old one"
rm -f "$face"
run "$tmp/two.png"
! grep -q '^avatar=' "$conf" && ok "no avatar -> theme's own" || bad "no avatar -> theme's own"

exit $fail
