import QtQuick
import Quickshell

// niri window borders follow the theme: wallpaper palette when "Use wallpaper
// colours" is on (primary / outline_variant / error), the surface-dots green
// otherwise. Written by utils/niri-colors.sh, which niri includes.
Item {
    id: root

    readonly property string script:
        Qt.resolvedUrl("../utils/niri-colors.sh").toString().replace("file://", "")
    readonly property bool dark: ThemeState.isDarkMode

    function pick(role, alpha, fallback) {
        var c = (Configuration.useWallpaperColors && PaletteService.ready)
            ? PaletteService.role(role, dark) : ""
        return /^#[0-9a-fA-F]{6}$/.test(c) ? c.toLowerCase() + alpha : fallback
    }

    readonly property var colors: [
        pick("primary", "aa", "#87b158aa"),
        pick("outline_variant", "aa", "#595959aa"),
        pick("error", "", "#e67e80")
    ]

    // palette changes come in bursts (scheme, seed, mode)
    onColorsChanged: apply.restart()
    Component.onCompleted: apply.restart()

    Timer {
        id: apply
        interval: 400
        onTriggered: Quickshell.execDetached(["bash", root.script].concat(root.colors))
    }
}
