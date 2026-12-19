pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    readonly property string scriptPath:
        Qt.resolvedUrl("../utils/theme-mode.sh").toString().replace("file://", "")
    readonly property string statePath:
        Quickshell.env("HOME") + "/.cache/quickshell/theme_mode"

    property bool isDarkMode: true

    // The light theme isn't checked on niri yet: while false, every toggle
    // (top bar right-click, L/D in the hub) stays on dark. Same switch as
    // LIGHT_THEME_ENABLED in utils/theme-mode.sh.
    readonly property bool lightThemeEnabled: false

    // The script rewrites the state file, which would echo back and undo an
    // in-flight toggle, so ignore the watcher until the write has settled
    property bool _toggling: false

    function _read() {
        if (root._toggling) return
        var light = String(watcher.text() || "").trim().toLowerCase() === "light"
        if (light && !root.lightThemeEnabled) {
            // Left over from before the switch: go back to dark everywhere
            root.isDarkMode = true
            Quickshell.execDetached(["bash", root.scriptPath, "dark", "--quiet", "--no-wallpaper"])
            return
        }
        root.isDarkMode = !light
    }

    function toggle() {
        var next = root.isDarkMode ? "light" : "dark"
        if (next === "light" && !root.lightThemeEnabled) return
        root._toggling = true
        root.isDarkMode = next === "dark"
        Quickshell.execDetached(["bash", root.scriptPath, next])
        settle.restart()
    }

    FileView {
        id: watcher
        path: root.statePath
        watchChanges: true
        preload: true
        onFileChanged: reload()
        onTextChanged: root._read()
        onLoaded: root._read()
        onLoadFailed: root.isDarkMode = true
    }

    Timer {
        id: settle
        interval: 500
        onTriggered: root._toggling = false
    }
}
