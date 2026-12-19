#!/usr/bin/env bash
# Veille de la session surface-dots (swayidle, à la place de hypridle). Délais réglables
# dans le panneau de réglages (section Écran et veille), 0 = étape retirée :
#   idleDimMin (4 min)   -> écran à 10 % (restauré au retour)
#   idleLockMin (5 min)  -> verrouillage (écran de verrouillage Quickshell)
#   idleOffMin (10 min)  -> écrans éteints
#   avant la mise en veille -> verrouillage ; au réveil -> réaffiche l'invite
# Relancé par le shell quand un délai change : l'instance précédente est remplacée.
# -w fait attendre swayidle à chaque commande : le verrou part donc en
# arrière-plan (&), sinon swayidle reste bloqué pendant tout le verrouillage et
# rejoue au déverrouillage un verrouillage par mise en veille survenue entre-temps.
# bin/lock (flock) garde un seul écran de verrouillage.
# IDLE_DRY_RUN=1 affiche la commande sans rien lancer (tests).
LOCK="$HOME/.config/quickshell/lock/bin/lock"
SETTING="$HOME/.config/quickshell/utils/setting.sh"
dim=$(bash "$SETTING" idleDimMin 4)
lock=$(bash "$SETTING" idleLockMin 5)
off=$(bash "$SETTING" idleOffMin 10)

args=()
(( dim > 0 ))  && args+=(timeout $((dim * 60)) 'brightnessctl -s set 10%' resume 'brightnessctl -r')
(( lock > 0 )) && args+=(timeout $((lock * 60)) 'loginctl lock-session')
(( off > 0 ))  && args+=(timeout $((off * 60)) 'niri msg action power-off-monitors' resume 'niri msg action power-on-monitors')

if [[ -n "${IDLE_DRY_RUN:-}" ]]; then
    echo swayidle -w "${args[@]}"
    exit 0
fi
pkill -x swayidle
exec swayidle -w "${args[@]}" \
    lock "$LOCK &" \
    before-sleep 'loginctl lock-session' \
    after-resume "$LOCK wake"
