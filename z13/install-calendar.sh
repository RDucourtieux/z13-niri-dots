#!/usr/bin/env bash
# Google calendar for the dashboard overlay: vdirsyncer + khal, sync every 5 min.
# Guide (Google console, once): z13/calendar/GUIDE.md
#
#   install-calendar.sh              first install
#   install-calendar.sh --reconnect  new Google authorisation ("Reconnect Google")
#
# Local only, never in git: ~/.config/vdirsyncer/{config,google-client.json},
# ~/.config/calendar/calendars.json, ~/.config/khal/config.
set -euo pipefail

here="$(dirname "$(readlink -f "$0")")"
helper="$HOME/.config/quickshell/utils/calendar_helper.py"
vdir_conf="$HOME/.config/vdirsyncer"
client="$vdir_conf/google-client.json"
token="$HOME/.local/share/vdirsyncer/google_token"
root="$HOME/.local/share/calendars/google"
cal_conf="$HOME/.config/calendar/calendars.json"
khal_conf="$HOME/.config/khal/config"

step() { printf '\n\033[1m%s\033[0m\n' "$*"; }
die() { printf '\033[31m%s\033[0m\n' "$*" >&2; exit 1; }

# The OAuth secret and the address must never land in a git repository
# (e.g. ~/.config/khal stowed from dotfiles): refuse if a target is in one.
for d in "$vdir_conf" "$(dirname "$cal_conf")" "$(dirname "$khal_conf")"; do
    p="$d"; while [[ ! -e $p ]]; do p="$(dirname "$p")"; done
    if git -C "$(readlink -f "$p")" rev-parse --show-toplevel >/dev/null 2>&1; then
        die "$d is inside a git repository: your Google key and address would be written there. Move it out first."
    fi
done

if [[ ${1:-} == --reconnect ]]; then
    step "New Google authorisation (your browser will open)"
    rm -f "$token"
    vdirsyncer discover
    python3 "$helper" sync && echo "ok: synced"
    exit 0
fi

step "1/7  Packages (sudo password)"
sudo pacman -S --needed vdirsyncer python-aiohttp-oauthlib

step "2/7  Google OAuth client"
if [[ ! -s $client ]]; then
    echo "Missing $client"
    echo "Follow the guide: $here/calendar/GUIDE.md, then run this script again."
    exit 1
fi
read -r client_id client_secret < <(python3 - "$client" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1]))
d = d.get("installed") or d.get("web") or {}
print(d.get("client_id", ""), d.get("client_secret", ""))
EOF
)
[[ -n $client_id && -n $client_secret ]] || die "$client has no client_id / client_secret (is it a \"Desktop app\" client?)"
echo "ok"

step "3/7  Your account"
owner="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("owner",""))' "$cal_conf" 2>/dev/null || true)"
read -rp "Your Google account address [${owner}]: " answer
owner="${answer:-$owner}"
[[ $owner == *@* ]] || die "invalid address"

# Writes the vdirsyncer config from the template: render OWN_JSON RO_JSON
# render DEST OWN_JSON RO_JSON [LOCAL_ROOT STATUS_DIR]
render() {
    python3 - "$here/calendar/vdirsyncer.config.in" "$1" "$HOME" \
        "$client_id" "$client_secret" "$2" "$3" "${4:-}" "${5:-}" <<'EOF'
import os, re, sys
src, dst, home, cid, secret, own, ro, local, status = sys.argv[1:]
s = open(src).read()
if ro == "[]":
    s = re.sub(r"# --- read-only ---.*?# --- end read-only ---\n", "", s, flags=re.S)
for k, v in (("@HOME@", home), ("@CLIENT_ID@", cid), ("@CLIENT_SECRET@", secret),
             ("@OWN@", own), ("@RO@", ro)):
    s = s.replace(k, v)
if local:
    s = s.replace(f'path = "{home}/.local/share/calendars/google/"', f'path = "{local}/"')
    s = re.sub(r'status_path = ".*"', f'status_path = "{status}/"', s)
os.makedirs(os.path.dirname(dst), exist_ok=True)
fd = os.open(dst, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, "w") as f:
    f.write(s)
EOF
}

step "4/7  Google authorisation and list of your calendars (your browser will open)"
mkdir -p "$(dirname "$token")"
scan="$(mktemp -d)"
trap 'rm -rf "$scan"' EXIT
# Discovery only, with its own config and a throwaway folder: the real
# config (and the running sync) stay untouched until step 6.
render "$scan/config" '["from a"]' '[]' "$scan/local" "$scan/status"
VDIRSYNCER_CONFIG="$scan/config" vdirsyncer discover google_own 2>&1 | tee "$scan/discover.log"
mapfile -t ids < <(python3 "$here/calendar/discover-ids.py" gcal_own < "$scan/discover.log")
(( ${#ids[@]} > 0 )) || die "no calendar found (see the output above)"

step "5/7  Editable or read-only calendars"
own=() ro=()
for id in "${ids[@]}"; do
    case "$(bash "$here/calendar/classify.sh" "$owner" "$id")" in
        rw) own+=("$id"); echo "  editable  : $id" ;;
        ro) ro+=("$id"); echo "  read-only : $id" ;;
        *)  read -rp "  \"$id\": is this your own calendar, one you can edit? [y/N] " a
            if [[ ${a,,} == y* ]]; then own+=("$id"); else ro+=("$id"); fi ;;
    esac
done
(( ${#own[@]} > 0 )) || echo "  (no editable calendar: the \"+\" button will be hidden)"
default="$owner"
[[ " ${own[*]} " == *" $owner "* ]] || default="${own[0]:-}"

step "6/7  Configuration and first sync"
json_list() { python3 -c 'import json,sys; print(json.dumps(sys.argv[1:]))' "$@"; }
render "$vdir_conf/config" "$(json_list "${own[@]}")" "$(json_list "${ro[@]}")"
python3 - "$cal_conf" "$owner" "$default" "$(json_list "${ro[@]}")" "$(json_list "${own[@]}")" <<'EOF'
import json, os, sys
path, owner, default, ro, own = sys.argv[1], sys.argv[2], sys.argv[3], json.loads(sys.argv[4]), json.loads(sys.argv[5])
cals = {c: {"readOnly": True} for c in ro}
cals.update({c: {"readOnly": False} for c in own})
os.makedirs(os.path.dirname(path), exist_ok=True)
json.dump({"owner": owner, "default": default or None, "calendars": cals}, open(path, "w"), indent=1)
EOF
if [[ -f $khal_conf ]] && ! grep -q "install-calendar.sh" "$khal_conf"; then
    cp "$khal_conf" "$khal_conf.bak"; echo "previous khal config kept: $khal_conf.bak"
fi
mkdir -p "$(dirname "$khal_conf")" "$root"
bash "$here/calendar/khal-config.sh" "$root" > "$khal_conf"
vdirsyncer discover
vdirsyncer metasync || true
python3 "$helper" sync
python3 "$helper" calendars
khal list today 1d >/dev/null || die "khal can't read the calendars (see the error above)"
python3 "$helper" upcoming 7 >/dev/null || die "the panel can't read the calendars"

step "7/7  Sync every 5 minutes"
mkdir -p "$HOME/.config/systemd/user"
install -m644 "$here/calendar/calendar-sync.service" "$here/calendar/calendar-sync.timer" "$HOME/.config/systemd/user/"
systemctl --user daemon-reload
systemctl --user enable --now calendar-sync.timer
systemctl --user list-timers calendar-sync.timer --no-pager | head -3

echo
echo "All set: click the calendar card on the dashboard."
