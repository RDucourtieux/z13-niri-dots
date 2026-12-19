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
        die "$d est dans un dépôt git : ta clé Google et ton adresse y seraient écrites. Déplace-le d'abord."
    fi
done

if [[ ${1:-} == --reconnect ]]; then
    step "Nouvelle autorisation Google (le navigateur va s'ouvrir)"
    rm -f "$token"
    vdirsyncer discover
    python3 "$helper" sync && echo "ok : synchronisé"
    exit 0
fi

step "1/7  Paquets (mot de passe sudo)"
sudo pacman -S --needed vdirsyncer python-aiohttp-oauthlib

step "2/7  Identifiant OAuth Google"
if [[ ! -s $client ]]; then
    echo "Il manque $client"
    echo "Suis le guide : $here/calendar/GUIDE.md, puis relance ce script."
    exit 1
fi
read -r client_id client_secret < <(python3 - "$client" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1]))
d = d.get("installed") or d.get("web") or {}
print(d.get("client_id", ""), d.get("client_secret", ""))
EOF
)
[[ -n $client_id && -n $client_secret ]] || die "$client ne contient pas client_id / client_secret (type « Application de bureau » ?)"
echo "ok"

step "3/7  Ton compte"
owner="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("owner",""))' "$cal_conf" 2>/dev/null || true)"
read -rp "Adresse de ton compte Google [${owner}] : " answer
owner="${answer:-$owner}"
[[ $owner == *@* ]] || die "adresse invalide"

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

step "4/7  Autorisation Google et liste de tes agendas (le navigateur va s'ouvrir)"
mkdir -p "$(dirname "$token")"
scan="$(mktemp -d)"
trap 'rm -rf "$scan"' EXIT
# Discovery only, with its own config and a throwaway folder: the real
# config (and the running sync) stay untouched until step 6.
render "$scan/config" '["from a"]' '[]' "$scan/local" "$scan/status"
VDIRSYNCER_CONFIG="$scan/config" vdirsyncer discover google_own 2>&1 | tee "$scan/discover.log"
mapfile -t ids < <(python3 "$here/calendar/discover-ids.py" gcal_own < "$scan/discover.log")
(( ${#ids[@]} > 0 )) || die "aucun agenda trouvé (voir la sortie ci-dessus)"

step "5/7  Agendas modifiables ou en lecture seule"
own=() ro=()
for id in "${ids[@]}"; do
    case "$(bash "$here/calendar/classify.sh" "$owner" "$id")" in
        rw) own+=("$id"); echo "  modifiable    : $id" ;;
        ro) ro+=("$id"); echo "  lecture seule : $id" ;;
        *)  read -rp "  « $id » : est-ce un agenda à toi, que tu peux modifier ? [o/N] " a
            if [[ ${a,,} == o* ]]; then own+=("$id"); else ro+=("$id"); fi ;;
    esac
done
(( ${#own[@]} > 0 )) || echo "  (aucun agenda modifiable : le bouton « + » sera caché)"
default="$owner"
[[ " ${own[*]} " == *" $owner "* ]] || default="${own[0]:-}"

step "6/7  Configuration et première synchro"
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
    cp "$khal_conf" "$khal_conf.bak"; echo "ancienne config khal gardée : $khal_conf.bak"
fi
mkdir -p "$(dirname "$khal_conf")" "$root"
bash "$here/calendar/khal-config.sh" "$root" > "$khal_conf"
vdirsyncer discover
vdirsyncer metasync || true
python3 "$helper" sync
python3 "$helper" calendars
khal list today 1d >/dev/null || die "khal ne lit pas les agendas (voir l'erreur ci-dessus)"
python3 "$helper" upcoming 7 >/dev/null || die "le panneau ne lit pas les agendas"

step "7/7  Synchro toutes les 5 minutes"
mkdir -p "$HOME/.config/systemd/user"
install -m644 "$here/calendar/calendar-sync.service" "$here/calendar/calendar-sync.timer" "$HOME/.config/systemd/user/"
systemctl --user daemon-reload
systemctl --user enable --now calendar-sync.timer
systemctl --user list-timers calendar-sync.timer --no-pager | head -3

echo
echo "C'est prêt : clique sur la carte calendrier du dashboard."
