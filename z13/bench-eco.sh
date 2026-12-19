#!/usr/bin/env bash
# Z13 battery benchmark: normal mode vs eco mode, each with and without ABM,
# while playing a fullscreen video with sound, apps closed to reduce noise.
#   bash z13/bench-eco.sh            # 5 min of measurement (plus warm-up)
#   bash z13/bench-eco.sh --check    # checks everything and prepares the video, changes nothing
#   BENCH_MINUTES=20 bash z13/bench-eco.sh
# On battery only. The 4 configurations run in 2 rounds, the second in reverse
# order, so a steady drift (battery draining, heat) affects every configuration
# equally. At the end everything is restored, eco mode included.
# The battery sensor only updates every ~6 s: in 5 min each configuration gets
# about ten real readings. For small differences, use BENCH_MINUTES=20.
# Variables:
#   BENCH_MINUTES (5)  total measurement time
#   BENCH_ROUNDS (2)   rounds of the 4 configurations
#   BENCH_SETTLE (10)  seconds ignored after each change (sensor, ABM ramp)
#   BENCH_WARMUP (20)  seconds of video before the first measurement
#   BENCH_VOLUME (40)  audio output volume, in %
#   BENCH_ABM (3)      ABM level tested, same as eco mode
#   BENCH_VIDEO        video to play (otherwise a 2560x1600 60 fps test video is generated once)
#   BENCH_KEEP         app_id of windows to leave open (default: com.anthropic.Claude)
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
PRIV_STATE="$CACHE/eco.state"   # the benchmark's own eco-mode state, not the dashboard's
CONFIGS=("normal 0" "normal $LEVEL" "eco 0" "eco $LEVEL")
# apps that run without a window (tray): display name | pgrep/pkill arguments
BACKGROUND=("Discord|-x Discord" "ZapZap|-x zapzap" "Feishin|-f /usr/lib/feishin/app.asar" "Zen|-x zen-bin" "Steam|-x steam")

die() { echo "Error: $*" >&2; exit 1; }
on_ac() { [[ -n "$AC" && "$(cat "$AC/online" 2>/dev/null)" == 1 ]]; }

# --- checks ------------------------------------------------------------------
check() {
    local ok=1 c
    for c in mpv ffmpeg niri powerprofilesctl asusctl brightnessctl wpctl python3; do
        command -v "$c" >/dev/null || { echo "missing: $c"; ok=0; }
    done
    command -v mpv >/dev/null || echo "  -> sudo pacman -S mpv"
    [[ -n "$BAT" ]] || { echo "no battery found"; ok=0; }
    [[ -f "$ECO" ]] || { echo "eco-mode.sh not found ($ECO)"; ok=0; }
    if [[ ! -w "$ABM_FILE" ]]; then
        echo "ABM not writable ($ABM_FILE)  -> bash z13/install-panel-power.sh"; ok=0
    fi
    on_ac && { echo "on AC power: unplug the charger before starting"; ok=0; }
    local per=$(( MINUTES * 60 / (ROUNDS * ${#CONFIGS[@]}) - SETTLE ))
    (( per >= 5 )) || { echo "phases too short ($per s): increase BENCH_MINUTES"; ok=0; }
    (( ok ))
}

make_video() {
    [[ -s "$VIDEO" ]] && return 0
    [[ -n "${BENCH_VIDEO:-}" ]] && die "video not found: $VIDEO"
    mkdir -p "$CACHE"
    echo "Generating the test video (only once, ~1 min)…"
    # animated test pattern + grain (for a bitrate close to a real video), soft looping chord
    ffmpeg -hide_banner -loglevel error -y \
        -f lavfi -i "testsrc2=size=2560x1600:rate=60,noise=alls=12:allf=t" \
        -f lavfi -i "aevalsrc=(0.10*sin(2*PI*220*t)+0.07*sin(2*PI*277.18*t)+0.06*sin(2*PI*329.63*t))*(0.7+0.3*sin(2*PI*0.2*t)):s=48000:c=stereo" \
        -t 60 -c:v libx264 -preset veryfast -b:v 12M -maxrate 15M -bufsize 24M -g 120 -pix_fmt yuv420p \
        -c:a libopus -b:a 128k "$VIDEO.part.mkv" && mv "$VIDEO.part.mkv" "$VIDEO" \
        || die "test video generation failed"
}

# --- display -----------------------------------------------------------------
# current mode, and another mode at the same resolution (to force a mode change)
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

# amdgpu only applies ABM on a display mode change
apply_mode() {
    if [[ -n "$ALT_MODE" ]]; then niri msg output "$OUTPUT" mode "$ALT_MODE" >/dev/null; sleep 1; fi
    niri msg output "$OUTPUT" mode "$BASE_MODE" >/dev/null
}

kbd_get() { asusctl leds get 2>/dev/null | grep -oiE 'off|low|med|high' | tail -1 | tr 'A-Z' 'a-z'; }

# normal mode: starting settings, ABM at the requested level
set_normal() {
    ECO_STATE="$PRIV_STATE" bash "$ECO" off
    brightnessctl -q -c backlight set "$BASE_BRI"
    [[ -n "$BASE_KBD" ]] && asusctl leds set "$BASE_KBD" >/dev/null 2>&1
    powerprofilesctl set "$BASE_PROFILE"
    echo "$1" > "$ABM_FILE"
    apply_mode
}

# eco mode as set in the panel, with or without ABM
set_eco() {
    set_normal 0
    local on=false; (( $1 > 0 )) && on=true
    ECO_STATE="$PRIV_STATE" ECO_ABM_ON="$on" ECO_ABM="$1" bash "$ECO" on
}

# average power_now (W) over $1 seconds, read every second
measure() {
    local end=$((SECONDS + $1)) sum=0 n=0 v
    while (( SECONDS < end )); do
        on_ac && { echo "ABORT"; return 1; }
        v=$(<"$BAT/power_now"); sum=$((sum + v)); n=$((n + 1))
        sleep 1
    done
    awk -v s="$sum" -v n="$n" 'BEGIN { printf "%.3f %d\n", s / n / 1e6, n }'
}

# --- restore -----------------------------------------------------------------
MPV_PID=""; RESTORE=0
restore() {
    (( RESTORE )) || return 0
    RESTORE=0
    echo; echo "Restoring…"
    [[ -n "$MPV_PID" ]] && kill "$MPV_PID" 2>/dev/null
    set_normal "$BASE_ABM" 2>/dev/null
    rm -f "$PRIV_STATE"
    wpctl set-volume @DEFAULT_AUDIO_SINK@ "$BASE_VOL" 2>/dev/null
    [[ "$BASE_MUTED" == 1 ]] && wpctl set-mute @DEFAULT_AUDIO_SINK@ 1
    if [[ "$REAL_ECO" == on ]]; then
        bash "$ECO" on
        brightnessctl -q -c backlight set "$START_BRI"   # eco mode caps brightness again: keep the previous brightness
    fi
    echo "Done (dashboard eco mode: $REAL_ECO)."
}

# --- closing apps ------------------------------------------------------------
close_apps() {
    local own wins bg=() line id app title entry name args
    own=$(niri msg -j focused-window | python3 -c 'import json,sys; w=json.load(sys.stdin); print(w["id"] if w else "")')
    wins=$(niri msg -j windows | python3 -c '
import json, sys
for w in json.load(sys.stdin): print("%s\t%s\t%s" % (w["id"], w["app_id"] or "", (w["title"] or "")[:60]))')
    local close=()
    while IFS=$'\t' read -r id app title; do
        [[ -z "$id" || "$id" == "$own" || "$KEEP" == *" $app "* ]] && continue
        close+=("$id"); echo "  window: $app — $title"
    done <<< "$wins"
    for entry in "${BACKGROUND[@]}"; do
        name=${entry%%|*}; args=${entry#*|}
        # shellcheck disable=SC2086
        pgrep $args >/dev/null && { bg+=("$args"); echo "  background app: $name"; }
    done
    (( ${#close[@]} + ${#bg[@]} )) || { echo "  nothing to close"; return 0; }
    read -rp "Close all of this for the benchmark? [y/N] " a
    [[ "$a" == [yY]* ]] || { echo "  left open (less stable measurements)"; return 0; }
    for id in "${close[@]}"; do niri msg action close-window --id "$id" >/dev/null; done
    # shellcheck disable=SC2086
    for args in "${bg[@]}"; do pkill $args; done
    sleep 4
}

# --- main --------------------------------------------------------------------
if [[ "${1:-}" == --check ]]; then
    check && make_video && echo "Ready: video $VIDEO" && exit 0
    exit 1
fi
[[ $# -eq 0 ]] || die "usage: $0 [--check]"
check || exit 1
make_video
mkdir -p "$CACHE" "$RESULTS"

echo "Closing apps:"
close_apps

# starting point: the user's normal mode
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
echo "Normal: $BASE_MODE, brightness $BASE_BRI, keyboard $BASE_KBD, profile $BASE_PROFILE"
echo "Eco:    $(bash "$ECO" config)"
echo "$ROUNDS rounds × ${#CONFIGS[@]} configurations, $PER s of measurement after $SETTLE s to settle"

wpctl set-mute @DEFAULT_AUDIO_SINK@ 0
wpctl set-volume @DEFAULT_AUDIO_SINK@ "$(awk -v v="$VOLUME" 'BEGIN{print v/100}')"
mpv --fs --loop-file=inf --hwdec=auto-safe --osc=no --osd-level=0 --no-terminal \
    --volume=100 --log-file="$CACHE/mpv.log" "$VIDEO" &
MPV_PID=$!
echo "Video started, $WARMUP s warm-up…"
sleep "$WARMUP"
kill -0 "$MPV_PID" 2>/dev/null || die "mpv stopped (see $CACHE/mpv.log)"
grep -qiE "Using hardware decoding|hwdec.*(vaapi|vulkan)" "$CACHE/mpv.log" 2>/dev/null \
    && echo "Hardware decoding: yes" || echo "Hardware decoding: no (CPU decoding)"

for ((r = 1; r <= ROUNDS; r++)); do
    order=("${CONFIGS[@]}")
    (( r % 2 == 0 )) && order=("${CONFIGS[3]}" "${CONFIGS[2]}" "${CONFIGS[1]}" "${CONFIGS[0]}")
    for cfg in "${order[@]}"; do
        read -r mode abm <<< "$cfg"
        printf 'round %d  %-6s ABM %s  … ' "$r" "$mode" "$abm"
        if [[ "$mode" == eco ]]; then set_eco "$abm"; else set_normal "$abm"; fi
        sleep "$SETTLE"
        res=$(measure "$PER") || { echo; die "charger plugged in: benchmark stopped"; }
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
print("%-8s %-5s %8s %10s %9s %11s" % ("mode", "ABM", "mean", "spread", "vs normal", "runtime*"))
for (mode, abm), ws in by.items():
    m = st.mean(ws)
    print("%-8s %-5s %6.2f W %8.2f W %+8.1f %% %8.1f h"
          % (mode, abm, m, max(ws) - min(ws), (m / ref - 1) * 100, full / m))
print("\nspread: difference between rounds (the measurement noise).")
print("* full battery (%.0f Wh) at the same rate as during the test (video + sound)." % full)
EOF
echo "Results: $CSV"
notify-send "Battery benchmark" "Done, results in $RESULTS" 2>/dev/null
