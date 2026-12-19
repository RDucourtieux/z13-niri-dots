pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Applique à chaud les réglages Écran et veille / Z13 du panneau (lib/Configuration.qml) :
// fréquence et VRR de l'écran interne (sauf en mode éco), relance de la veille quand un délai
// change, vitre et gestes tués ou relancés. Créé par lib/EcoMode.qml, qui vit dès le démarrage.
Scope {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string displayScript:
        Qt.resolvedUrl("../utils/display.sh").toString().replace(/^file:\/\//, "")
    readonly property string niriScripts: home + "/.config/niri/scripts"

    // fréquences proposées par le panneau (résolution courante)
    property var rates: [60, 180]

    function applyDisplay() {
        if (!Configuration.ready || EcoMode.on || EcoMode.busy) return
        Quickshell.execDetached(["bash", root.displayScript, "apply",
            String(Configuration.acRefreshHz), Configuration.vrrOnDemand ? "true" : "false"])
    }

    function restartIdle() {
        Quickshell.execDetached(["bash", root.niriScripts + "/idle-surface.sh"])
    }

    // le script éteint la vitre et sort si le réglage est coupé. Les motifs de pkill
    // commencent par l'interpréteur : sinon ils visent aussi ce bash -c, qui se tuerait.
    function restartLightbar() {
        Quickshell.execDetached(["bash", "-c",
            "pkill -f '^python3 [^ ]*/niri/scripts/lightbar\\.py'; sleep 0.3; exec python3 '" + root.niriScripts + "/lightbar.py'"])
    }

    function setGestures(on) {
        Quickshell.execDetached(["bash", "-c",
            "pkill -f '^bash [^ ]*/niri/scripts/gestures\\.sh'; pkill -f '^python3 [^ ]*/touchd/touchd\\.py'; sleep 0.3; " +
            (on ? "exec bash '" + root.niriScripts + "/gestures.sh'" : "true")])
    }

    // appelé par EcoMode une fois son état connu (démarrage, après chaque bascule)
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
