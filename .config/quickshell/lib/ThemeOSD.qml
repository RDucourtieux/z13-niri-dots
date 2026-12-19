import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "PowerProfiles.js" as Profiles

PanelWindow {
    id: root

    required property var theme

    WlrLayershell.layer:         WlrLayer.Overlay
    WlrLayershell.namespace:     "theme-osd"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors.bottom: true
    anchors.left:   true
    anchors.right:  true

    exclusiveZone:  0
    // headroom for the shadow
    implicitHeight: 190
    color:          "transparent"
    visible:        false

    // shadow padding is click-through
    mask: Region { item: maskRect }
    // untransformed, so slide can't shift
    Item {
        id: maskRect
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom:           parent.bottom
        anchors.bottomMargin:     osdCard.anchors.bottomMargin
        width:  osdCard.width
        height: osdCard.height
    }

    // OSD payload
    property string glyph:       ""   // nerd-font icon
    property string labelText:   ""   // e.g. "Theme"
    property string sublabel:    ""   // e.g. "Dark"
    property color  accentColor: root.theme.accentBlue
    property bool   osdVisible:       false
    property bool   _readyTheme:      false
    property bool   _readyReading:    false
    property bool   _readyNightLight: false
    property bool   _readyFnkeys:     false
    property string _platform:        ""

    // File watchers ─
    FileView {
        id: themeWatcher
        path:         Quickshell.env("HOME") + "/.cache/quickshell/theme_osd"
        watchChanges: true
        preload:      true
        onFileChanged: reload()
        onLoaded:      root._readyTheme = true
        onTextChanged: root._handleTheme(text())
    }

    FileView {
        id: readingWatcher
        path:         Quickshell.env("HOME") + "/.cache/quickshell/reading_mode"
        watchChanges: true
        preload:      true
        onFileChanged: reload()
        onLoaded:      root._readyReading = true
        onTextChanged: root._handleReading(text())
    }

    FileView {
        id: nightLightWatcher
        path:         Quickshell.env("HOME") + "/.cache/quickshell/night_light"
        watchChanges: true
        preload:      true
        onFileChanged: reload()
        onLoaded:      root._readyNightLight = true
        onTextChanged: root._handleNightLight(text())
    }

    // Fn+F12 / Fn+Esc / Fn+F10, written by z13-fnkeys.service (z13/fnkeys/)
    FileView {
        id: fnkeysWatcher
        path:         "/run/z13-fnkeys/osd"
        watchChanges: true
        preload:      true
        onFileChanged: reload()
        onLoaded:      root._readyFnkeys = true
        onTextChanged: root._handleFnkeys(text())
    }

    // Fn+F5: the kernel switches platform_profile at once and power-profiles-daemon
    // follows about 2 s later, so read the kernel's value (sysfs: polled, no inotify)
    FileView {
        id: platformWatcher
        path:    "/sys/firmware/acpi/platform_profile"
        preload: true
        onTextChanged: root._handlePlatform(text())
    }
    Timer {
        interval: 300
        running:  true
        repeat:   true
        onTriggered: platformWatcher.reload()
    }


    // Handlers
    function _show() {
        root.osdVisible = true
        hideTimer.restart()
    }

    function _handleTheme(raw) {
        if (!root._readyTheme) return
        var v = raw.trim().toLowerCase()
        if (v !== "light" && v !== "dark") return
        if (v === "light") {
            root.glyph       = String.fromCodePoint(0xF0599)
            root.sublabel    = "Light"
            root.accentColor = root.theme.accentBlue
        } else {
            root.glyph       = String.fromCodePoint(0xF0594)
            root.sublabel    = "Dark"
            root.accentColor = root.theme.accent
        }
        root.labelText = "Theme"
        _show()
    }

    function _handleReading(raw) {
        if (!root._readyReading) return
        var v = raw.trim().toLowerCase()
        if (v !== "on" && v !== "off") return
        if (v === "on") {
            root.glyph       = String.fromCodePoint(0xF00BD)
            root.labelText   = "Reading Mode"
            root.sublabel    = "On"
            root.accentColor = root.theme.accentSlider
        } else {
            root.glyph       = String.fromCodePoint(0xF1694)
            root.labelText   = "Reading Mode"
            root.sublabel    = "Off"
            root.accentColor = root.theme.textSecondary
        }
        _show()
    }

    function _handleNightLight(raw) {
        if (!root._readyNightLight) return
        var v = raw.trim().toLowerCase()
        if (v !== "on" && v !== "off") return
        if (v === "on") {
            root.glyph       = String.fromCodePoint(0xF1A4C)
            root.labelText   = "Night Light"
            root.sublabel    = "On"
            root.accentColor = root.theme.accentRed
        } else {
            root.glyph       = String.fromCodePoint(0xF1A4D)
            root.labelText   = "Night Light"
            root.sublabel    = "Off"
            root.accentColor = root.theme.textSecondary
        }
        _show()
    }

    function _handlePlatform(raw) {
        var p = Profiles.fromPlatform(raw)
        if (p === "" || p === root._platform) return
        var first = root._platform === ""
        root._platform = p
        if (first) return
        PowerProfile.profile = p        // hub button at once; the daemon confirms later
        if (Date.now() - PowerProfile.lastSetMs < 4000) return   // set from the shell
        root.glyph = String.fromCodePoint(p === "performance" ? 0xF04C5
                                          : p === "balanced" ? 0xF0F85 : 0xF0F86)
        root.labelText   = "Power Profile"
        root.sublabel    = Profiles.label(p)
        root.accentColor = p === "performance" ? root.theme.accentRed : root.theme.accent
        _show()
    }

    function _handleFnkeys(raw) {
        if (!root._readyFnkeys) return
        var w = raw.trim().split(/\s+/)
        var on = w[1] === "on"
        if (w[0] === "airplane") {
            root.glyph       = String.fromCodePoint(on ? 0xF001D : 0xF001E)
            root.labelText   = "Airplane Mode"
            root.sublabel    = on ? "On" : "Off"
            root.accentColor = on ? root.theme.accentRed : root.theme.textSecondary
        } else if (w[0] === "touchpad") {
            root.glyph       = String.fromCodePoint(on ? 0xF037D : 0xF037E)
            root.labelText   = "Touchpad"
            root.sublabel    = on ? "On" : "Off"
            root.accentColor = on ? root.theme.accent : root.theme.textSecondary
        } else if (w[0] === "fnlock") {
            var media = w[1] === "media"
            root.glyph       = String.fromCodePoint(media ? 0xF0871 : 0xF12AB)
            root.labelText   = "Fn Lock"
            root.sublabel    = media ? "Media keys" : "F1–F12"
            root.accentColor = root.theme.accentBlue
        } else {
            return
        }
        _show()
    }

    // Timers
    Timer {
        id: hideTimer
        interval: 5000
        onTriggered: root.osdVisible = false
    }

    // Unmap window after fade-out completes
    Timer {
        id: windowHideTimer
        interval: 240
        onTriggered: root.visible = false
    }

    onOsdVisibleChanged: {
        if (osdVisible) {
            root.visible = true
            windowHideTimer.stop()
        } else {
            windowHideTimer.restart()
        }
    }

    OsdCard {
        id: osdCard
        theme: root.theme
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom:           parent.bottom
        anchors.bottomMargin:     52

        shown: root.osdVisible
        fadeInMs: 140
        fadeOutMs: 230
        slideY: 20
        label: root.labelText
        value: root.sublabel
        accentColor: root.accentColor
        glyph: root.glyph
    }

    Connections {
        target: root
        function onGlyphChanged() { osdCard.swap() }
    }
}
