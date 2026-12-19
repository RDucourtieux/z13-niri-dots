#!/usr/bin/env bash
# Tests for surface/state.sh (Z13 panel backend). Run: bash tests/z13-state.test.sh
# Only rejection paths and same-value sets are exercised, so it changes nothing.
set -u
S="$(dirname "$0")/../surface/state.sh"
fail=0
ok()   { echo "ok   $1"; }
bad()  { echo "FAIL $1"; fail=1; }

out="$(bash "$S")" || bad "state.sh exits 0"
get() { sed -n "s/^$1=//p" <<<"$out" | head -1; }

for k in profile limit rotation osk status pct stop watts temp gpu fan mem; do
    [[ -n "$(get $k)" ]] && ok "key $k present" || bad "key $k present"
done
[[ "$(get profile)" =~ ^(power-saver|balanced|performance)$ ]] && ok "profile is a ppd profile" || bad "profile is a ppd profile ($(get profile))"
[[ "$(get limit)" =~ ^[0-9]+$ ]] && ok "limit is an integer" || bad "limit is an integer"
[[ "$(get rotation)" =~ ^(auto|locked)$ ]] && ok "rotation auto|locked" || bad "rotation auto|locked"
[[ "$(get osk)" =~ ^(on|off)$ ]] && ok "osk on|off" || bad "osk on|off"
[[ "$(get temp)" =~ ^[0-9]+$ ]] && ok "cpu temp integer" || bad "cpu temp integer ($(get temp))"
[[ "$(get fan)" =~ ^[0-9]+$ ]] && ok "fan rpm integer" || bad "fan rpm integer"
[[ "$(get watts)" =~ ^[0-9]+\.[0-9]$ ]] && ok "watts one decimal" || bad "watts one decimal ($(get watts))"

bash "$S" set limit 70 2>/dev/null && bad "set limit 70 rejected" || ok "set limit 70 rejected"
bash "$S" set profile turbo 2>/dev/null && bad "set profile turbo rejected" || ok "set profile turbo rejected"
bash "$S" set foo bar 2>/dev/null && bad "unknown key rejected" || ok "unknown key rejected"
bash "$S" set profile "$(get profile)" && ok "set profile to current value" || bad "set profile to current value"

exit $fail
