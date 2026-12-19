#!/usr/bin/env bash
# Écran interne pour le panneau de réglages (section Écran et veille) :
#   display.sh rates             -> fréquences disponibles à la résolution courante ("60 180")
#   display.sh apply <hz> <vrr>  -> mode le plus proche de <hz>, VRR à la demande si <vrr>=true
# DISPLAY_OUTPUT change la sortie (eDP-1) ; NIRI_OUTPUTS_JSON remplace `niri msg -j outputs` (tests).
OUTPUT="${DISPLAY_OUTPUT:-eDP-1}"

outputs() { if [[ -n "${NIRI_OUTPUTS_JSON:-}" ]]; then cat "$NIRI_OUTPUTS_JSON"; else niri msg -j outputs 2>/dev/null; fi; }

# rates | mode <hz>
pick() {
    outputs | python3 -I -c '
import json, sys
o = json.load(sys.stdin).get(sys.argv[1])
if not o or o.get("current_mode") is None: sys.exit()
cur = o["modes"][o["current_mode"]]
same = [m for m in o["modes"] if (m["width"], m["height"]) == (cur["width"], cur["height"])]
if sys.argv[2] == "rates":
    print(" ".join(str(r) for r in sorted({round(m["refresh_rate"] / 1000) for m in same})))
else:
    m = min(same, key=lambda m: abs(m["refresh_rate"] - float(sys.argv[3]) * 1000))
    print("%dx%d@%.3f" % (m["width"], m["height"], m["refresh_rate"] / 1000))
' "$OUTPUT" "$@"
}

case "${1:-}" in
    rates) pick rates ;;
    apply)
        mode=$(pick mode "${2:?hz}")
        [[ -n "$mode" ]] && niri msg output "$OUTPUT" mode "$mode"
        if [[ "${3:-true}" == true ]]; then niri msg output "$OUTPUT" vrr on --on-demand
        else niri msg output "$OUTPUT" vrr off; fi ;;
    *) echo "usage: $0 rates | apply <hz> <true|false>" >&2; exit 2 ;;
esac
