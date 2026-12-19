#!/usr/bin/env bash
# Tests for utils/display.sh, on a canned `niri msg -j outputs`. Run: bash tests/display.test.sh
set -u
S="$(dirname "$0")/../utils/display.sh"
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/o.json" <<'J'
{"eDP-1":{"current_mode":0,"modes":[
 {"width":2560,"height":1600,"refresh_rate":180000},
 {"width":2560,"height":1600,"refresh_rate":60000},
 {"width":1920,"height":1200,"refresh_rate":120000}]}}
J
export NIRI_OUTPUTS_JSON="$tmp/o.json"
[[ "$(bash "$S" rates)" == "60 180" ]] && ok "rates at the current resolution only" || bad "rates ($(bash "$S" rates))"
[[ "$(DISPLAY_OUTPUT=HDMI-A-1 bash "$S" rates)" == "" ]] && ok "unknown output -> nothing" || bad "unknown output -> nothing"
bash "$S" bogus 2>/dev/null; [[ $? -eq 2 ]] && ok "unknown action rejected" || bad "unknown action rejected"
exit $fail
