#!/usr/bin/env bash
# Tests for utils/setting.sh. Run: bash tests/setting.test.sh
set -u
S="$(dirname "$0")/../utils/setting.sh"
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export SETTINGS_FILE="$tmp/s.json"

[[ "$(bash "$S" a 7)" == 7 ]] && ok "missing file -> default" || bad "missing file -> default"
echo '{"a":5,"b":false,"c":true}' > "$SETTINGS_FILE"
[[ "$(bash "$S" a 7)" == 5 ]] && ok "number read" || bad "number read"
[[ "$(bash "$S" b true)" == false ]] && ok "false read" || bad "false read"
[[ "$(bash "$S" c false)" == true ]] && ok "true read" || bad "true read"
[[ "$(bash "$S" zz 3)" == 3 ]] && ok "missing key -> default" || bad "missing key -> default"
echo '{broken' > "$SETTINGS_FILE"
[[ "$(bash "$S" a 7)" == 7 ]] && ok "broken json -> default" || bad "broken json -> default"
exit $fail
