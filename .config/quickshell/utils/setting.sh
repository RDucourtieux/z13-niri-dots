#!/usr/bin/env bash
# Reads a panel setting (lib/usersettings.json) for scripts.
#   setting.sh <key> <default>   -> the value (true/false for booleans), or the default
# SETTINGS_FILE replaces the path (tests).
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
