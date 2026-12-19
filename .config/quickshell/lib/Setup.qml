pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Live-applies the panel's Display and idle / Z13 settings (lib/Configuration.qml):
// refresh rate and VRR of the internal screen (except in eco mode), restarts the idle daemon
// when a timeout changes, kills or restarts the lightbar and gestures. Created by lib/EcoMode.qml,
// which lives from startup.
Scope {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string displayScript:
        Qt.resolvedUrl("../utils/display.sh").toString().replace(/^file:\/\//, "")
    readonly property string niriScripts: home + "/.config/niri/scripts"

    // refresh rates offered by the panel (current resolution)
    property var rates: [60, 180]

    function applyDisplay() {
        if (!Configuration.ready || EcoMode.on || EcoMode.busy) return
        Quickshell.execDetached(["bash", root.displayScript, "apply",
            String(Configuration.acRefreshHz), Configuration.vrrOnDemand ? "true" : "false"])
    }

    function restartIdle() {
        Quickshell.execDetached(["bash", root.niriScripts + "/idle-surface.sh"])
    }

    // the script turns the lightbar off and exits if the setting is off. The pkill patterns
    // start with the interpreter: otherwise they would also match this bash -c, which would kill itself.
    function restartLightbar() {
        Quickshell.execDetached(["bash", "-c",
            "pkill -f '^python3 [^ ]*/niri/scripts/lightbar\\.py'; sleep 0.3; exec python3 '" + root.niriScripts + "/lightbar.py'"])
    }

    function setGestures(on) {
        Quickshell.execDetached(["bash", "-c",
            "pkill -f '^bash [^ ]*/niri/scripts/gestures\\.sh'; pkill -f '^python3 [^ ]*/touchd/touchd\\.py'; sleep 0.3; " +
            (on ? "exec bash '" + root.niriScripts + "/gestures.sh'" : "true")])
    }

    // called by EcoMode once its state is known (startup, after each toggle)
    function ecoSettled() { applyDisplay() }

    function refreshRates() { if (!ratesProc.running) ratesProc.running = true }

    Process {
        id: ratesProc
        command: ["bash", root.displayScript, "rates"]
        stdout: StdioCollector {
            onStreamFinished: {
                var r = text.trim().split(/\s+/).filter(function(x) { return x.length }).map(Number)
                if (r.length) root.rates = r
            }
        }
    }

    Timer { id: idleDebounce; interval: 800; onTriggered: root.restartIdle() }

    Connections {
        target: Configuration
        function onReadyChanged() { root.refreshRates(); root.applyDisplay() }
        function onAcRefreshHzChanged() { root.applyDisplay() }
        function onVrrOnDemandChanged() { root.applyDisplay() }
        function onIdleDimMinChanged() { if (Configuration.ready) idleDebounce.restart() }
        function onIdleLockMinChanged() { if (Configuration.ready) idleDebounce.restart() }
        function onIdleOffMinChanged() { if (Configuration.ready) idleDebounce.restart() }
        function onLightbarFollowChanged() { if (Configuration.ready) root.restartLightbar() }
        function onTouchGesturesChanged() { if (Configuration.ready) root.setGestures(Configuration.touchGestures) }
    }

    Component.onCompleted: refreshRates()
}
