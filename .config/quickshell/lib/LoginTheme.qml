import QtQuick
import Quickshell
import Quickshell.Io

// The SDDM login ("surface" theme) follows the desktop: current wallpaper always,
// and the wallpaper palette (dark roles, the login is dark) when "Use wallpaper
// colours" is on. Handed over by utils/login-theme.sh; no-op until
// ~/z13-niri-dots/sddm/install-surface.sh has created /var/lib/sddm-surface.
// The lock screen gets the same colours through utils/lock-colors.sh.
Item {
    id: root

    readonly property string script:
        Qt.resolvedUrl("../utils/login-theme.sh").toString().replace("file://", "")
    // the lock screen (lock/, a separate qs instance) takes the same colours
    readonly property string lockScript:
        Qt.resolvedUrl("../utils/lock-colors.sh").toString().replace("file://", "")
    property string wallpaper: ""

    function role(name) {
        var c = (Configuration.useWallpaperColors && PaletteService.ready)
            ? PaletteService.role(name, true) : ""
        return /^#[0-9a-fA-F]{6}$/.test(c) ? c.toLowerCase() : ""
    }

    // key for the theme -> palette role; empty roles fall back to the theme's own
    readonly property var colours: {
        var map = { accent: "primary", onAccent: "on_primary", ink: "on_surface",
                    inkSoft: "on_surface", inkFaint: "on_surface_variant",
                    inkWhisper: "outline_variant", wrong: "error",
                    surface: "surface", item: "surface_container_high" }
        var out = []
        for (var k in map) {
            var c = role(map[k])
            if (c !== "") out.push(k + "=" + c)
        }
        return out
    }

    onColoursChanged: apply.restart()
    onWallpaperChanged: apply.restart()

    Timer {
        id: apply
        interval: 600
        onTriggered: {
            Quickshell.execDetached(["bash", root.lockScript].concat(root.colours))
            if (root.wallpaper !== "")
                Quickshell.execDetached(["bash", root.script, root.wallpaper].concat(root.colours))
        }
    }

    // what awww shows now, on the focused output or the first one
    Process {
        id: query
        command: ["bash", "-c", "awww query 2>/dev/null | sed -n 's/.*image: //p' | head -1"]
        stdout: StdioCollector {
            onStreamFinished: {
                var p = text.trim()
                if (p !== "") root.wallpaper = p
            }
        }
    }

    // touched by the wallpaper panel and theme-mode.sh right as awww switches
    FileView {
        path: Quickshell.env("HOME") + "/.cache/quickshell/wallpaper_changed"
        watchChanges: true
        onFileChanged: requery.restart()
    }
    Timer { id: requery; interval: 800; onTriggered: query.running = true }

    Component.onCompleted: query.running = true
}
