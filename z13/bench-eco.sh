#!/usr/bin/env bash
# Benchmark batterie du Z13 : mode normal contre mode éco, chacun avec et sans ABM,
# pendant une vidéo plein écran avec le son, applis fermées pour limiter les variations.
#   bash z13/bench-eco.sh            # 5 min de mesure (plus la mise en route)
#   bash z13/bench-eco.sh --check    # vérifie tout et prépare la vidéo, sans rien changer
#   BENCH_MINUTES=20 bash z13/bench-eco.sh
# Sur batterie seulement. Les 4 configurations passent en 2 tours, le second dans
# l'ordre inverse : une dérive régulière (batterie qui se vide, chauffe) touche alors
# toutes les configurations pareil. À la fin tout est remis comme avant, mode éco compris.
# Le capteur de la batterie ne se met à jour que toutes les ~6 s : en 5 min chaque
# configuration a une dizaine de vraies mesures. Pour des écarts fins, BENCH_MINUTES=20.
# Variables :
#   BENCH_MINUTES (5)  durée totale de mesure
#   BENCH_ROUNDS (2)   tours des 4 configurations
#   BENCH_SETTLE (10)  secondes ignorées après chaque changement (capteur, rampe de l'ABM)
#   BENCH_WARMUP (20)  secondes de vidéo avant la première mesure
#   BENCH_VOLUME (40)  volume de la sortie son, en %
#   BENCH_ABM (3)      niveau d'ABM testé, comme le mode éco
#   BENCH_VIDEO        vidéo à jouer (sinon une vidéo de test 2560x1600 60 i/s est générée une fois)
#   BENCH_KEEP         app_id des fenêtres à laisser ouvertes (défaut : com.anthropic.Claude)
set -uo pipefail

here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
ECO="$here/../.config/quickshell/utils/eco-mode.sh"
OUTPUT="${BENCH_OUTPUT:-eDP-1}"
MINUTES="${BENCH_MINUTES:-5}"
ROUNDS="${BENCH_ROUNDS:-2}"
SETTLE="${BENCH_SETTLE:-10}"
WARMUP="${BENCH_WARMUP:-20}"
VOLUME="${BENCH_VOLUME:-40}"
LEVEL="${BENCH_ABM:-3}"
KEEP=" ${BENCH_KEEP:-com.anthropic.Claude} "
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/z13-bench"
RESULTS="${XDG_STATE_HOME:-$HOME/.local/state}/z13-bench"
VIDEO="${BENCH_VIDEO:-$CACHE/clip-2560x1600-60.mkv}"
BAT=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -1)
AC=$(ls -d /sys/class/power_supply/A* 2>/dev/null | head -1)
ABM_FILE=$(ls /sys/class/drm/card*-"$OUTPUT"/amdgpu/panel_power_savings 2>/dev/null | head -1)
PRIV_STATE="$CACHE/eco.state"   # état du mode éco propre au benchmark, pas celui du dashboard
CONFIGS=("normal 0" "normal $LEVEL" "eco 0" "eco $LEVEL")
# applis qui tournent sans fenêtre (zone de notification) : nom affiché | arguments de pgrep/pkill
BACKGROUND=("Discord|-x Discord" "ZapZap|-x zapzap" "Feishin|-f /usr/lib/feishin/app.asar" "Zen|-x zen-bin" "Steam|-x steam")

die() { echo "Erreur : $*" >&2; exit 1; }
on_ac() { [[ -n "$AC" && "$(cat "$AC/online" 2>/dev/null)" == 1 ]]; }

# --- vérifications -----------------------------------------------------------
check() {
    local ok=1 c
    for c in mpv ffmpeg niri powerprofilesctl asusctl brightnessctl wpctl python3; do
        command -v "$c" >/dev/null || { echo "manque : $c"; ok=0; }
    done
    command -v mpv >/dev/null || echo "  -> sudo pacman -S mpv"
    [[ -n "$BAT" ]] || { echo "pas de batterie trouvée"; ok=0; }
    [[ -f "$ECO" ]] || { echo "eco-mode.sh introuvable ($ECO)"; ok=0; }
    if [[ ! -w "$ABM_FILE" ]]; then
        echo "ABM pas écrivable ($ABM_FILE)  -> bash z13/install-panel-power.sh"; ok=0
    fi
    on_ac && { echo "sur secteur : débranche le chargeur avant de lancer"; ok=0; }
    local per=$(( MINUTES * 60 / (ROUNDS * ${#CONFIGS[@]}) - SETTLE ))
    (( per >= 5 )) || { echo "phases trop courtes ($per s) : augmente BENCH_MINUTES"; ok=0; }
    (( ok ))
}

make_video() {
    [[ -s "$VIDEO" ]] && return 0
    [[ -n "${BENCH_VIDEO:-}" ]] && die "vidéo introuvable : $VIDEO"
    mkdir -p "$CACHE"
    echo "Génération de la vidéo de test (une seule fois, ~1 min)…"
    # mire animée + grain (pour un débit proche d'une vraie vidéo), accord doux en boucle
    ffmpeg -hide_banner -loglevel error -y \
        -f lavfi -i "testsrc2=size=2560x1600:rate=60,noise=alls=12:allf=t" \
        -f lavfi -i "aevalsrc=(0.10*sin(2*PI*220*t)+0.07*sin(2*PI*277.18*t)+0.06*sin(2*PI*329.63*t))*(0.7+0.3*sin(2*PI*0.2*t)):s=48000:c=stereo" \
        -t 60 -c:v libx264 -preset veryfast -b:v 12M -maxrate 15M -bufsize 24M -g 120 -pix_fmt yuv420p \
        -c:a libopus -b:a 128k "$VIDEO.part.mkv" && mv "$VIDEO.part.mkv" "$VIDEO" \
        || die "génération de la vidéo ratée"
}

# --- écran -------------------------------------------------------------------
# mode courant, et un autre mode à la même résolution (pour forcer un changement de mode)
modes() {
    niri msg -j outputs | python3 -c '
import json, sys
o = json.load(sys.stdin)[sys.argv[1]]
f = lambda m: "%dx%d@%.3f" % (m["width"], m["height"], m["refresh_rate"] / 1000)
cur = o["modes"][o["current_mode"]]
alt = [m for m in o["modes"] if (m["width"], m["height"]) == (cur["width"], cur["height"]) and f(m) != f(cur)]
print(f(cur), f(alt[0]) if alt else "")
' "$OUTPUT"
}

# amdgpu n'applique l'ABM qu'au changement de mode de l'écran
apply_mode() {
    if [[ -n "$ALT_MODE" ]]; then niri msg output "$OUTPUT" mode "$ALT_MODE" >/dev/null; sleep 1; fi
    niri msg output "$OUTPUT" mode "$BASE_MODE" >/dev/null
}

kbd_get() { asusctl leds get 2>/dev/null | grep -oiE 'off|low|med|high' | tail -1 | tr 'A-Z' 'a-z'; }

# mode normal : réglages de départ, ABM au niveau demandé
set_normal() {
    ECO_STATE="$PRIV_STATE" bash "$ECO" off
    brightnessctl -q -c backlight set "$BASE_BRI"
    [[ -n "$BASE_KBD" ]] && asusctl leds set "$BASE_KBD" >/dev/null 2>&1
    powerprofilesctl set "$BASE_PROFILE"
    echo "$1" > "$ABM_FILE"
    apply_mode
}

# mode éco tel que réglé dans le panneau, avec ou sans ABM
set_eco() {
    set_normal 0
    local on=false; (( $1 > 0 )) && on=true
    ECO_STATE="$PRIV_STATE" ECO_ABM_ON="$on" ECO_ABM="$1" bash "$ECO" on
}

# moyenne de power_now (W) sur $1 secondes, lu chaque seconde
measure() {
    local end=$((SECONDS + $1)) sum=0 n=0 v
    while (( SECONDS < end )); do
        on_ac && { echo "ABORT"; return 1; }
        v=$(<"$BAT/power_now"); sum=$((sum + v)); n=$((n + 1))
        sleep 1
    done
    awk -v s="$sum" -v n="$n" 'BEGIN { printf "%.3f %d\n", s / n / 1e6, n }'
}

# --- remise en état ----------------------------------------------------------
MPV_PID=""; RESTORE=0
restore() {
    (( RESTORE )) || return 0
    RESTORE=0
    echo; echo "Remise en état…"
    [[ -n "$MPV_PID" ]] && kill "$MPV_PID" 2>/dev/null
    set_normal "$BASE_ABM" 2>/dev/null
    rm -f "$PRIV_STATE"
    wpctl set-volume @DEFAULT_AUDIO_SINK@ "$BASE_VOL" 2>/dev/null
    [[ "$BASE_MUTED" == 1 ]] && wpctl set-mute @DEFAULT_AUDIO_SINK@ 1
    if [[ "$REAL_ECO" == on ]]; then
        bash "$ECO" on
        brightnessctl -q -c backlight set "$START_BRI"   # le mode éco replafonne : on garde la luminosité d'avant
    fi
    echo "Fait (mode éco du dashboard : $REAL_ECO)."
}

# --- fermeture des applis ----------------------------------------------------
close_apps() {
    local own wins bg=() line id app title entry name args
    own=$(niri msg -j focused-window | python3 -c 'import json,sys; w=json.load(sys.stdin); print(w["id"] if w else "")')
    wins=$(niri msg -j windows | python3 -c '
import json, sys
for w in json.load(sys.stdin): print("%s\t%s\t%s" % (w["id"], w["app_id"] or "", (w["title"] or "")[:60]))')
    local close=()
    while IFS=$'\t' read -r id app title; do
        [[ -z "$id" || "$id" == "$own" || "$KEEP" == *" $app "* ]] && continue
        close+=("$id"); echo "  fenêtre : $app — $title"
    done <<< "$wins"
    for entry in "${BACKGROUND[@]}"; do
        name=${entry%%|*}; args=${entry#*|}
        # shellcheck disable=SC2086
        pgrep $args >/dev/null && { bg+=("$args"); echo "  appli en fond : $name"; }
    done
    (( ${#close[@]} + ${#bg[@]} )) || { echo "  rien à fermer"; return 0; }
    read -rp "Fermer tout ça pour le benchmark ? [o/N] " a
    [[ "$a" == [oOyY]* ]] || { echo "  laissé ouvert (mesures moins stables)"; return 0; }
    for id in "${close[@]}"; do niri msg action close-window --id "$id" >/dev/null; done
    # shellcheck disable=SC2086
    for args in "${bg[@]}"; do pkill $args; done
    sleep 4
}

# --- programme ---------------------------------------------------------------
if [[ "${1:-}" == --check ]]; then
    check && make_video && echo "Prêt : vidéo $VIDEO" && exit 0
    exit 1
fi
[[ $# -eq 0 ]] || die "usage : $0 [--check]"
check || exit 1
make_video
mkdir -p "$CACHE" "$RESULTS"

echo "Fermeture des applis :"
close_apps

# point de départ : le mode normal de l'utilisateur
START_BRI=$(brightnessctl -c backlight get)
REAL_ECO=$(bash "$ECO" status)
[[ "$REAL_ECO" == on ]] && bash "$ECO" off
read -r BASE_MODE ALT_MODE < <(modes)
BASE_BRI=$(brightnessctl -c backlight get)
BASE_KBD=$(kbd_get)
BASE_PROFILE=$(powerprofilesctl get)
BASE_ABM=$(cat "$ABM_FILE")
read -r _ BASE_VOL BASE_MUTED < <(wpctl get-volume @DEFAULT_AUDIO_SINK@ | awk '{print $1, $2, ($3 ~ /MUTED/)}')
rm -f "$PRIV_STATE"
RESTORE=1
trap restore EXIT
trap 'exit 130' INT TERM

PER=$(( MINUTES * 60 / (ROUNDS * ${#CONFIGS[@]}) - SETTLE ))
STAMP=$(date +%Y-%m-%d_%H%M)
CSV="$RESULTS/$STAMP.csv"
echo "round,mode,abm,watts,samples" > "$CSV"
echo "Normal : $BASE_MODE, luminosité $BASE_BRI, clavier $BASE_KBD, profil $BASE_PROFILE"
echo "Éco    : $(bash "$ECO" config)"
echo "$ROUNDS tours × ${#CONFIGS[@]} configurations, $PER s de mesure après $SETTLE s de stabilisation"

wpctl set-mute @DEFAULT_AUDIO_SINK@ 0
wpctl set-volume @DEFAULT_AUDIO_SINK@ "$(awk -v v="$VOLUME" 'BEGIN{print v/100}')"
mpv --fs --loop-file=inf --hwdec=auto-safe --osc=no --osd-level=0 --no-terminal \
    --volume=100 --log-file="$CACHE/mpv.log" "$VIDEO" &
MPV_PID=$!
echo "Vidéo lancée, $WARMUP s de mise en route…"
sleep "$WARMUP"
kill -0 "$MPV_PID" 2>/dev/null || die "mpv s'est arrêté (voir $CACHE/mpv.log)"
grep -qiE "Using hardware decoding|hwdec.*(vaapi|vulkan)" "$CACHE/mpv.log" 2>/dev/null \
    && echo "Décodage matériel : oui" || echo "Décodage matériel : non (décodage processeur)"

for ((r = 1; r <= ROUNDS; r++)); do
    order=("${CONFIGS[@]}")
    (( r % 2 == 0 )) && order=("${CONFIGS[3]}" "${CONFIGS[2]}" "${CONFIGS[1]}" "${CONFIGS[0]}")
    for cfg in "${order[@]}"; do
        read -r mode abm <<< "$cfg"
        printf 'tour %d  %-6s ABM %s  … ' "$r" "$mode" "$abm"
        if [[ "$mode" == eco ]]; then set_eco "$abm"; else set_normal "$abm"; fi
        sleep "$SETTLE"
        res=$(measure "$PER") || { echo; die "chargeur branché : benchmark arrêté"; }
        read -r w n <<< "$res"
        echo "$w W"
        echo "$r,$mode,$abm,$w,$n" >> "$CSV"
    done
done

kill "$MPV_PID" 2>/dev/null; MPV_PID=""
echo
python3 - "$CSV" "$(cat "$BAT/energy_full")" <<'EOF' | tee "${CSV%.csv}.txt"
import csv, sys, statistics as st
rows = list(csv.DictReader(open(sys.argv[1])))
full = int(sys.argv[2]) / 1e6
by = {}
for r in rows: by.setdefault((r["mode"], r["abm"]), []).append(float(r["watts"]))
ref = st.mean(by[("normal", "0")])
print("%-8s %-5s %8s %10s %9s %11s" % ("mode", "ABM", "moyenne", "écart", "vs normal", "autonomie*"))
for (mode, abm), ws in by.items():
    m = st.mean(ws)
    print("%-8s %-5s %6.2f W %8.2f W %+8.1f %% %8.1f h"
          % (mode, abm, m, max(ws) - min(ws), (m / ref - 1) * 100, full / m))
print("\nécart : différence entre les tours (le bruit de mesure).")
print("* batterie pleine (%.0f Wh) au même rythme que pendant le test (vidéo + son)." % full)
EOF
echo "Résultats : $CSV"
notify-send "Benchmark batterie" "Terminé, résultats dans $RESULTS" 2>/dev/null
