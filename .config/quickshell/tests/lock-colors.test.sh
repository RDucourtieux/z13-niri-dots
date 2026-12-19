#!/usr/bin/env bash
# Tests for utils/lock-colors.sh. Run: bash tests/lock-colors.test.sh
set -u
S="$(dirname "$0")/../utils/lock-colors.sh"
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
f="$tmp/state/quickshell/lock-colors.json"
run() { LOCK_COLORS_FILE=$f bash "$S" "$@"; }

run accent=#a1c2e3 surface=#101418
[[ -f "$f" ]] && ok "file created with its directory" || bad "file created with its directory"
[[ "$(cat "$f" 2>/dev/null)" == '{"accent":"#a1c2e3","surface":"#101418"}' ]] \
    && ok "colours written as JSON" || bad "colours written as JSON: $(cat "$f" 2>/dev/null)"

touch -d '2000-01-01' "$f"
run accent=#a1c2e3 surface=#101418
[[ $(stat -c %Y "$f") == $(date -d '2000-01-01' +%s) ]] && ok "unchanged input leaves the file alone" || bad "unchanged input leaves the file alone"

run
[[ "$(cat "$f")" == '{}' ]] && ok "no colours -> empty object (lock keeps its own)" || bad "no colours -> empty object"

run bogus=#123456 2>/dev/null && bad "unknown key refused" || ok "unknown key refused"
run accent=red 2>/dev/null && bad "non-colour refused" || ok "non-colour refused"
[[ "$(cat "$f")" == '{}' ]] && ok "refused input leaves the file alone" || bad "refused input leaves the file alone"

exit $fail
