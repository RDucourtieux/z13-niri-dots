pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Tablet mode on the Z13 = detachable keyboard unplugged (utils/tablet-watch.sh).
// Also tracks the on-screen keyboard (kyo-osk, driven by ~/.config/niri/scripts/osk.sh;
// it writes on/off to $XDG_RUNTIME_DIR/osk-visible).
Singleton {
    id: root

    property bool tablet: false
    // Taskbar is scaled up for fingers in tablet mode; barExtra = the extra height it takes
    readonly property real barScale: tablet ? 1.3 : 1.0
    readonly property int barExtra: Math.round(56 * (barScale - 1))
    readonly property bool oskVisible: String(oskFile.text()).trim() === "on"
    // Height the keyboard takes at the bottom of the screen (logical px, 0 when hidden)
    readonly property int oskHeight: oskVisible ? (parseInt(String(oskHeightFile.text()).trim()) || 0) : 0

    readonly property string osk: Quickshell.env("HOME") + "/.config/niri/scripts/osk.sh"
    function toggleOsk() { Quickshell.execDetached([root.osk]) }

    // kyo-osk shows itself on text fields only in tablet mode, and hides when the
    // keyboard is plugged back in
    onTabletChanged: Quickshell.execDetached([root.osk, "--tablet", tablet ? "on" : "off"])

    property Process watch: Process {
        command: ["bash", Qt.resolvedUrl("../utils/tablet-watch.sh").toString().replace(/^file:\/\//, "")]
        running: true
        stdout: SplitParser { onRead: (line) => root.tablet = (line.trim() === "on") }
        onExited: restart.start()
    }
    property Timer restart: Timer { interval: 2000; onTriggered: root.watch.running = true }

    // Manual override until the next keyboard change: qs ipc call tablet toggle
    property IpcHandler ipc: IpcHandler {
        target: "tablet"
        function toggle(): void { root.tablet = !root.tablet }
    }

    property FileView oskFile: FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/osk-visible"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }

    property FileView oskHeightFile: FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/kyo-osk-height"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }
}
