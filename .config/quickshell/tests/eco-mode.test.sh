#!/usr/bin/env bash
# Tests for utils/eco-mode.sh. Run: bash tests/eco-mode.test.sh
# Private state file and fake system commands: it changes nothing on the machine.
set -u
S="$(dirname "$0")/../utils/eco-mode.sh"
fail=0
ok()  { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export ECO_STATE="$tmp/state"

[[ "$(bash "$S" status)" == off ]] && ok "status off without state" || bad "status off without state"
bash "$S" off && ok "off when already off is a no-op" || bad "off when already off is a no-op"
[[ ! -e "$ECO_STATE" ]] && ok "off leaves no state" || bad "off leaves no state"
: > "$ECO_STATE"
[[ "$(bash "$S" status)" == on ]] && ok "status on with state" || bad "status on with state"
bash "$S" on && ok "on when already on is a no-op" || bad "on when already on is a no-op"
[[ ! -s "$ECO_STATE" ]] && ok "on when on keeps the saved state" || bad "on when on keeps the saved state"
bash "$S" bogus 2>/dev/null; [[ $? -eq 2 ]] && ok "unknown action rejected" || bad "unknown action rejected"

echo '{"ecoRefreshHz":90,"ecoBrightness":20,"ecoAbm":false}' > "$tmp/s.json"
cfg=$(SETTINGS_FILE="$tmp/s.json" bash "$S" config)
[[ "$cfg" == "hz=90 brightness=20 kbd=true profile=true abm=false" ]] && ok "settings read from the panel" || bad "settings read from the panel ($cfg)"
cfg=$(SETTINGS_FILE="$tmp/none.json" bash "$S" config)
[[ "$cfg" == "hz=60 brightness=30 kbd=true profile=true abm=true" ]] && ok "defaults without settings" || bad "defaults without settings ($cfg)"

# L'ABM n'est appliqué par amdgpu qu'au changement de mode de l'écran : il doit
# être écrit avant le passage en 60 Hz, et remis avant le retour à la fréquence d'avant.
# Commandes système remplacées par des faux qui notent ce qu'on leur demande.
bin="$tmp/bin"; mkdir -p "$bin"; log="$tmp/log"; abm="$tmp/abm"; echo 0 > "$abm"
cat > "$bin/niri" <<EOF
#!/bin/sh
if [ "\$2" = "-j" ]; then
  echo '{"eDP-1":{"current_mode":0,"modes":[{"width":2560,"height":1600,"refresh_rate":180000},{"width":2560,"height":1600,"refresh_rate":60000}]}}'
else
  echo "mode \$5 abm=\$(cat "$abm")" >> "$log"
fi
EOF
printf '#!/bin/sh\ncase "$*" in *-m*) echo "bl,backlight,100,50%%,200";; *get*) echo 100;; esac\n' > "$bin/brightnessctl"
printf '#!/bin/sh\n[ "$1" = get ] && echo balanced\n' > "$bin/powerprofilesctl"
printf '#!/bin/sh\n[ "$2" = get ] && echo "Current keyboard led brightness: High"\n' > "$bin/asusctl"
chmod +x "$bin"/*
rm -f "$ECO_STATE"
run() { PATH="$bin:$PATH" SETTINGS_FILE="$tmp/none.json" ECO_ABM_FILE="$abm" bash "$S" "$1"; }
run on
grep -q '^mode 2560x1600@60.000 abm=3$' "$log" && ok "on: ABM written before the 60 Hz switch" || bad "on: ABM written before the 60 Hz switch ($(cat "$log"))"
: > "$log"; run off
grep -q '^mode 2560x1600@180.000 abm=0$' "$log" && ok "off: ABM restored before the refresh comes back" || bad "off: ABM restored before the refresh comes back ($(cat "$log"))"

exit $fail
