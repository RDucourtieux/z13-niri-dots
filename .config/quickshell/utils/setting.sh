#!/usr/bin/env bash
# Lit un réglage du panneau (lib/usersettings.json) pour les scripts.
#   setting.sh <clé> <défaut>   -> la valeur (true/false pour les booléens), ou le défaut
# SETTINGS_FILE remplace le chemin (tests).
here="$(dirname "$(readlink -f "$0")")"
file="${SETTINGS_FILE:-$here/../lib/usersettings.json}"
python3 -I -c '
import json, sys
try:
    v = json.load(open(sys.argv[1]))[sys.argv[2]]
    print(str(v).lower() if isinstance(v, bool) else v)
except Exception:
    print(sys.argv[3])
' "$file" "$1" "$2"
