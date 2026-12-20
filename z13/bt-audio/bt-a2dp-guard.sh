#!/usr/bin/env bash
# Bluetooth audio devices that also speak LE (e.g. HiBy W4) sometimes come back
# from suspend connected over LE only: "connected", but with no audio output,
# since BlueZ here has no LE Audio. This watches BlueZ and, when an audio sink
# is connected without any audio transport, connects its classic A2DP profile.
#
# Runs as a user service: bt-a2dp-guard.service.
set -uo pipefail

A2DP_SINK=0000110b-0000-1000-8000-00805f9b34fb
GRACE=${BT_A2DP_GUARD_GRACE:-6}   # seconds to let the device bring A2DP up itself
TRIES=3
lockdir="${XDG_RUNTIME_DIR:-/tmp}/bt-a2dp-guard"
mkdir -p "$lockdir"

log() { echo "$*"; }

prop_true() { # path interface property
    [[ $(busctl --system get-property org.bluez "$1" "org.bluez.$2" "$3" 2>/dev/null) == "b true" ]]
}

is_audio_sink() {
    busctl --system get-property org.bluez "$1" org.bluez.Device1 UUIDs 2>/dev/null \
        | grep -q "\"$A2DP_SINK\""
}

# An A2DP (or HFP, or LE Audio) stream lives under the device as .../fdN.
has_transport() {
    busctl --system --list tree org.bluez 2>/dev/null | grep -q "^$1/.*fd[0-9]*$"
}

check() { # device object path
    local dev=$1 name try
    exec 9>"$lockdir/${dev##*/}.lock"
    flock -n 9 || return 0          # a check for this device is already running
    sleep "$GRACE"
    for ((try = 1; try <= TRIES; try++)); do
        prop_true "$dev" Device1 Connected || return 0
        is_audio_sink "$dev" || return 0
        has_transport "$dev" && return 0
        name=$(busctl --system get-property org.bluez "$dev" org.bluez.Device1 Alias 2>/dev/null | cut -d'"' -f2)
        log "$name (${dev##*/dev_}): connected without audio, connecting A2DP (try $try)"
        if timeout 25 busctl --system --timeout=25 call org.bluez "$dev" org.bluez.Device1 ConnectProfile s "$A2DP_SINK" 2>&1; then
            sleep 2
            has_transport "$dev" && { log "$name: audio back"; return 0; }
        fi
        sleep 5
    done
    log "$name: A2DP still down after $TRIES tries, giving up until the next connection"
}

# Devices already connected when the service starts.
for dev in $(busctl --system --list tree org.bluez 2>/dev/null | grep -E '^/org/bluez/hci[0-9]+/dev_[0-9A-F_]{17}$'); do
    check "$dev" &
done

# Any change of a device's connection state (whole device, LE or BR/EDR link),
# and an audio stream going away while the link stays up.
dev_re="/org/bluez/hci[0-9]+/dev_[0-9A-F_]{17}"
link_re="^($dev_re): org\.freedesktop\.DBus\.Properties\.PropertiesChanged \('org\.bluez\.(Device1|Bearer\.LE1|Bearer\.BREDR1)', \{[^}]*'Connected': <"
stream_re="InterfacesRemoved \(objectpath '($dev_re)/[^']*fd[0-9]+', \[[^]]*'org\.bluez\.MediaTransport1'"
gdbus monitor --system --dest org.bluez | while IFS= read -r line; do
    if [[ $line =~ $link_re || $line =~ $stream_re ]]; then check "${BASH_REMATCH[1]}" & fi
done
# gdbus exits if bluetoothd goes away: let systemd restart us.
exit 1
