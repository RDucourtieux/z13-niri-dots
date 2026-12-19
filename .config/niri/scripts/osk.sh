#!/usr/bin/env bash
# Clavier virtuel (wvkbd) pour le mode tablette.
#
#   osk.sh --start   -> lance wvkbd caché (au démarrage de niri)
#   osk.sh           -> affiche / cache le clavier (Mod+Alt+K)
#   osk.sh --show    -> affiche le clavier (panneau Z13)
#   osk.sh --hide    -> cache le clavier (panneau Z13)
#
# L'état (on/off) est noté dans $XDG_RUNTIME_DIR/osk-visible pour le panneau Z13.
# Accents : touche Cmp + lettre (Cmp + e -> é è ê ë ...).

STATE="${XDG_RUNTIME_DIR:-/tmp}/osk-visible"

start() {
    wvkbd-mobintl --hidden \
        -H 400 -L 300 \
        -l full,special,emoji \
        --landscape-layers landscape,special,emoji \
        "$@" &
    disown
    echo off > "$STATE"
}

running() { pgrep -x wvkbd-mobintl >/dev/null; }

show() {
    # Pas encore lancé : on le démarre avant de l'afficher
    running || { start; sleep 0.3; }
    pkill -USR2 -x wvkbd-mobintl
    echo on > "$STATE"
}

hide() {
    running && pkill -USR1 -x wvkbd-mobintl
    echo off > "$STATE"
}

case ${1:-} in
    --start) running || start ;;
    --show)  show ;;
    --hide)  hide ;;
    *)       [[ $(cat "$STATE" 2>/dev/null) == on ]] && hide || show ;;
esac
exit 0
