pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Mode éco du Z13 (utils/eco-mode.sh) : 60 Hz, clavier éteint, luminosité
// plafonnée, power-saver, ABM, selon la section Mode éco des réglages. Bouton dans
// le dashboard ; brancher le chargeur le désactive (et remet tout comme avant).
Scope {
    id: root

    property bool on: false
    property bool busy: false
    readonly property string script:
        Qt.resolvedUrl("../utils/eco-mode.sh").toString().replace(/^file:\/\//, "")

    function refresh() { if (!statusProc.running) statusProc.running = true }

    function run(action) {
        if (runProc.running) return
        root.busy = true
        root.on = action === "on" || (action === "toggle" && !root.on)   // affiché tout de suite
        runProc.command = ["bash", root.script, action]
        runProc.running = true
    }

    function toggle() { run("toggle") }

    Process {
        id: statusProc
        command: ["bash", root.script, "status"]
        stdout: StdioCollector {
            onStreamFinished: { root.on = text.trim() === "on"; Setup.ecoSettled() }
        }
    }

    Process {
        id: runProc
        onExited: { root.busy = false; root.refresh() }
    }

    // chargeur branché -> mode éco coupé (case « désactiver au branchement » du panneau)
    Connections {
        target: Battery
        function onPluggedChanged() {
            if (Battery.plugged && root.on && Configuration.ecoOffOnAc) root.run("off")
        }
    }

    Component.onCompleted: refresh()
}
