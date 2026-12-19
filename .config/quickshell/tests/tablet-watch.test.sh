#!/usr/bin/env bash
# Tests for utils/tablet-watch.sh against a fake sysfs. Run: bash tests/tablet-watch.test.sh
set -u
W="$(dirname "$0")/../utils/tablet-watch.sh"
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

root=$(mktemp -d); trap 'rm -rf "$root"' EXIT
mkdir -p "$root/3-4" "$root/1-1"
printf '0b05\n' > "$root/1-1/idVendor"; printf '18c6\n' > "$root/1-1/idProduct"   # N-KEY, not the keyboard

[[ $(TABLET_USB_ROOT=$root bash "$W" --once) == on ]] && ok "no keyboard -> tablet on" || bad "no keyboard -> tablet on"

printf '0b05\n' > "$root/3-4/idVendor"; printf '1a30\n' > "$root/3-4/idProduct"
[[ $(TABLET_USB_ROOT=$root bash "$W" --once) == off ]] && ok "keyboard attached -> tablet off" || bad "keyboard attached -> tablet off"

# Watch mode prints the initial state, then only changes
out=$(TABLET_USB_ROOT=$root TABLET_POLL=0.1 timeout 1.2 bash "$W" & sleep 0.4; rm -rf "$root/3-4"; wait)
[[ $(printf '%s' "$out" | tr '\n' ' ') == "off on" ]] && ok "watch prints off then on, no repeats" || bad "watch prints off then on, no repeats (got: $(printf '%s' "$out" | tr '\n' ' '))"

exit $fail
