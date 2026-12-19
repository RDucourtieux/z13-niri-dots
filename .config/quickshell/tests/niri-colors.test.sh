#!/usr/bin/env bash
# Tests for utils/niri-colors.sh. Run: bash tests/niri-colors.test.sh
set -u
S="$(dirname "$0")/../utils/niri-colors.sh"
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

dir=$(mktemp -d); trap 'rm -rf "$dir"' EXIT
out="$dir/state/theme-colors.kdl"

NIRI_COLORS_FILE=$out bash "$S" "#a1c2e3aa" "#44475aaa" "#ffb4ab"
grep -q 'active-color "#a1c2e3aa"' "$out" && ok "active colour written" || bad "active colour written"
grep -q 'inactive-color "#44475aaa"' "$out" && ok "inactive colour written" || bad "inactive colour written"
grep -q 'urgent-color "#ffb4ab"' "$out" && ok "urgent colour written" || bad "urgent colour written"

# niri must accept it as an included file
printf 'include "%s"\n' "$out" > "$dir/config.kdl"
niri validate -c "$dir/config.kdl" >/dev/null 2>&1 && ok "niri accepts the file" || bad "niri accepts the file"

# same colours again: file untouched, so niri does not reload for nothing
touch -d '2000-01-01' "$out"
NIRI_COLORS_FILE=$out bash "$S" "#a1c2e3aa" "#44475aaa" "#ffb4ab"
[[ $(stat -c %Y "$out") == $(date -d '2000-01-01' +%s) ]] && ok "unchanged colours leave the file alone" || bad "unchanged colours leave the file alone"

# anything that is not a colour is refused and the file is kept
NIRI_COLORS_FILE=$out bash "$S" 'red" } evil {' "#44475aaa" "#ffb4ab" 2>/dev/null && bad "bad colour refused" || ok "bad colour refused"
grep -q 'active-color "#a1c2e3aa"' "$out" && ok "file kept after a bad colour" || bad "file kept after a bad colour"

exit $fail
