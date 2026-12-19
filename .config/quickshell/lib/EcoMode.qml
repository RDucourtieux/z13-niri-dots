pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Z13 eco mode (utils/eco-mode.sh): 60 Hz, keyboard off, capped brightness,
// power-saver, ABM, as set in the Eco mode section of the settings. Button in
// the dashboard; plugging in the charger turns it off (and restores everything).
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
        root.on = action === "on" || (action === "toggle" && !root.on)   // shown right away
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

    // charger plugged in -> eco mode off (the panel's "Exit eco mode on AC" toggle)
    Connections {
        target: Battery
        function onPluggedChanged() {
            if (Battery.plugged && root.on && Configuration.ecoOffOnAc) root.run("off")
        }
    }

    Component.onCompleted: refresh()
}
