pragma Singleton
import QtQuick
import Quickshell

// niri port: niri already handles hotplug and output layout (config.kdl), so
// the Hyprland layout prompts are disabled. Same public surface as before so
// MonitorPrompt / MonitorsPanel still load; nothing here ever emits a signal,
// so the prompts never appear. Original implementation: see git history.
Scope {
    id: root

    readonly property string laptopOutput: "eDP-1"
    readonly property var monitors: []
    readonly property var allMonitors: []
    readonly property var pending: null
    readonly property var pendingPair: null
    readonly property string appliedLayout: ""
    readonly property int revertSeconds: 0
    readonly property var order: []
    readonly property var remembered: ({})
    property bool _placeAfter: false
    readonly property string promptOutput: NiriService.focusedOutput || laptopOutput

    signal pairConnected(var mons)
    signal guestConnected(var mon)
    signal monitorGone(string name)
    signal knownConnected(var mon)
    signal confirmNeeded(var mon, string layout)
    signal toast(string msg)

    function keyFor(m) { return m && m.description ? m.description : (m && m.name) || "" }
    function isKnown(desc) { return false }
    function externals() { return [] }
    function refresh() {}
    function refreshSoon() {}
    function apply(layout, mon, needsConfirm) {}
    function applyAll(layout, needsConfirm) {}
    function moveTo(name, slot) {}
    function saveScreen(m, mode, scale, transform) {}
    function remember(desc, layout) {}
    function forget(desc) {}
    function revert() {}
    function _mon(spec) {}
}
