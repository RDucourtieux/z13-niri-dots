pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "NiriState.js" as NS

// niri state for the whole shell, fed by `niri msg --json event-stream`.
// Replaces the Quickshell.Hyprland module: bars read focusedOutput,
// focusedTitle, activeIdx(output) and wsMap(output) (Hyprland-shaped toplevels).
Singleton {
    id: root

    property var state: NS.empty()
    // Bumped on every event so bindings can re-read the functions below.
    property int revision: 0

    readonly property string focusedOutput: { revision; return NS.focusedOutput(state) ?? "" }
    readonly property string focusedTitle: { revision; return NS.focusedTitle(state) }
    readonly property int toplevelCount: { revision; return Object.keys(state.windows).length }

    function activeIdx(output) { return NS.activeIdx(state, output) }
    function wsMap(output) { return NS.wsMap(state, output) }

    function focusWorkspace(output, idx) {
        const args = NS.focusWorkspaceArgs(state, output, idx)
        if (args) Quickshell.execDetached(args)
    }
    function focusWindow(id) { Quickshell.execDetached(["niri", "msg", "action", "focus-window", "--id", String(id)]) }
    function spawn(cmd) { Quickshell.execDetached(["niri", "msg", "action", "spawn-sh", "--", cmd]) }
    function quit() { Quickshell.execDetached(["niri", "msg", "action", "quit", "--skip-confirmation"]) }
    function windowAction(action, id) {
        const args = NS.windowActionArgs(action, id)
        if (args) Quickshell.execDetached(args)
    }
    function windowWidth(fraction, id, floating) {
        const args = NS.windowWidthArgs(fraction, id, floating)
        if (args) Quickshell.execDetached(args)
    }
    function toggleOverview() { Quickshell.execDetached(["niri", "msg", "action", "toggle-overview"]) }

    property Process stream: Process {
        command: ["niri", "msg", "--json", "event-stream"]
        running: true
        stdout: SplitParser {
            onRead: function(line) {
                let ev
                try { ev = JSON.parse(line) } catch (e) { return }
                root.state = NS.reduce(root.state, ev)
                root.revision++
            }
        }
        // niri restarted or the pipe died: reconnect shortly after.
        onExited: function(code, status) {
            console.warn("NiriService: event-stream exited (" + code + "), reconnecting")
            reconnect.restart()
        }
    }

    property Timer reconnect: Timer {
        interval: 1000
        onTriggered: {
            root.state = NS.empty()
            root.stream.running = true
        }
    }
}
