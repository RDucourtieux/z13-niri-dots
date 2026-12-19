#!/usr/bin/env bash
# z13/calendar/classify.sh: which Google calendars the panel may edit.
set -u
here="$(cd "$(dirname "$0")" && pwd)"
classify="$here/../../../z13/calendar/classify.sh"
fails=0
check() {  # owner id expected
    got="$(bash "$classify" "$1" "$2" 2>&1)"
    if [[ $got == "$3" ]]; then echo "ok   $2 -> $3"; else echo "FAIL $2 -> got '$got', want '$3'"; fails=$((fails+1)); fi
}
check me@x.org me@x.org rw
check me@x.org ME@X.org rw
check me@x.org 'fr.french#holiday@group.v.calendar.google.com' ro
check me@x.org 'abc123@import.calendar.google.com' ro
check me@x.org 'addressbook#contacts@group.v.calendar.google.com' ro
check me@x.org 'xyz@group.calendar.google.com' ask
check me@x.org 'cpp2spjicln66q13d1nmoq@virtual' ro
check me@x.org 'friend@gmail.com' ask

# discover-ids.py: Google calendar ids from `vdirsyncer discover` output
ids="$(python3 "$here/../../../z13/calendar/discover-ids.py" gcal_own <<'OUT'
Discovering collections for pair google_own
gcal_own:
  - "me@gmail.com"
  - "fr.french#holiday@group.v.calendar.google.com" ("Jours fériés en France")
info:   - "x@group.calendar.google.com" ("Famille")
local_own:
  - "old-local"
OUT
)"
want=$'me@gmail.com\nfr.french#holiday@group.v.calendar.google.com\nx@group.calendar.google.com'
if [[ $ids == "$want" ]]; then echo "ok   discover ids"; else echo "FAIL discover ids: $ids"; fails=$((fails+1)); fi

# khal-config.sh: khal starts even when the calendar's display name isn't its id
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/google/me@gmail.com"
echo "Alex" > "$tmp/google/me@gmail.com/displayname"
bash "$here/../../../z13/calendar/khal-config.sh" "$tmp/google" > "$tmp/khal.conf"
printf '[sqlite]\npath = %s/khal.db\n' "$tmp" >> "$tmp/khal.conf"
if khal -c "$tmp/khal.conf" list today 1d >/dev/null 2>"$tmp/err"; then echo "ok   khal config loads"
else echo "FAIL khal config: $(tail -1 "$tmp/err")"; fails=$((fails+1)); fi
if grep -q "default_calendar" "$tmp/khal.conf"; then echo "FAIL khal config sets default_calendar"; fails=$((fails+1)); fi
grep -q "timeformat = %H:%M" "$tmp/khal.conf" && echo "ok   khal 24 h" || { echo "FAIL khal 24 h"; fails=$((fails+1)); }

exit $fails
