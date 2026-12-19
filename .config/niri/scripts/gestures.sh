#!/usr/bin/env bash
# Gestes tactiles de la session « niri (surface) » : lance touchd (scripts/touchd/)
# et le relance s'il s'arrête. Si touchd meurt, l'écran tactile marche en direct.
#   3 doigts ← → ↑ ↓ / 4 doigts ↑ ↓ : gestes du trackpad niri (la vue suit les doigts)
#   glissé depuis un bord : bas ↑ clavier virtuel · droite ← hub · haut ↓ panneau Z13 · gauche → lanceur
# Prérequis : z13/install-gestures.sh (python-evdev + accès à l'écran tactile).
DIR="$(dirname "$(readlink -f "$0")")"
DEV="/dev/input/z13-touchscreen"

# Coupé dans le panneau de réglages (section Z13, touchGestures) : rien à lancer.
[[ "$(bash "$HOME/.config/quickshell/utils/setting.sh" touchGestures true)" == false ]] && exit 0

exec 9>"${XDG_RUNTIME_DIR:-/tmp}/niri-gestures.lock"
flock -n 9 || exit 0

child=""
trap '[[ -n $child ]] && kill "$child" 2>/dev/null' EXIT
trap 'exit 0' TERM INT

while :; do
    if [[ ! -r $DEV ]] || ! python3 -c 'import evdev' 2>/dev/null; then sleep 5; continue; fi
    python3 "$DIR/touchd/touchd.py" &
    child=$!
    wait "$child"
    child=""
    sleep 2   # évite de boucler si touchd échoue au démarrage
done
