pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "PowerProfiles.js" as Profiles

// Current power profile (power-profiles-daemon), followed live over D-Bus so the
// dashboard button sees changes made by the Z13 panel, ASUS keys or AC plugging.
Scope {
    id: root

    property string profile: ""
    readonly property string label: Profiles.label(profile)
    readonly property string icon: Profiles.icon(profile)

    // when the shell itself last changed it: ThemeOSD only shows key changes (Fn+F5)
    property double lastSetMs: 0

    function refresh() { if (!getProc.running) getProc.running = true }

    function set(p) {
        if (Profiles.parse(p) === "") return
        root.lastSetMs = Date.now()
        root.profile = p                        // shown at once, corrected by refresh
        setProc.command = ["powerprofilesctl", "set", p]
        setProc.running = true
    }

    function cycle() { set(Profiles.next(profile)) }

    Process {
        id: getProc
        command: ["powerprofilesctl", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                var p = Profiles.parse(text)
                if (p !== "") root.profile = p
            }
        }
    }

    Process {
        id: setProc
        onExited: root.refresh()
    }

    // one line per ActiveProfile change; restarts if the daemon goes away
    Process {
        id: monitor
        running: true
        command: ["gdbus", "monitor", "--system", "--dest", "net.hadess.PowerProfiles",
                  "--object-path", "/net/hadess/PowerProfiles"]
        stdout: SplitParser {
            onRead: (line) => { if (line.indexOf("ActiveProfile") >= 0) root.refresh() }
        }
        onExited: restart.start()
    }
    Timer { id: restart; interval: 5000; onTriggered: { monitor.running = true; root.refresh() } }

    Component.onCompleted: refresh()
}
