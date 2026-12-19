// One per screen. Same wallpaper as the desktop (awww), styled like the rice.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick.Effects
import "theme" as Theme
import "colors.js" as Colors

Rectangle {
    id: root
    color: surface

    required property var auth
    signal unlockFinished()

    // Tablet mode (keyboard detached): show the on-screen keyboard on the password view.
    // Other surfaces, wvkbd included, are hidden while the session is locked.
    property bool tablet: false
    property bool kbdOpen: false
    Process {
        command: ["bash", Qt.resolvedUrl("../utils/tablet-watch.sh").toString().replace(/^file:\/\//, "")]
        running: true
        stdout: SplitParser { onRead: (line) => root.tablet = (line.trim() === "on") }
    }
    onTabletChanged: if (root.currentView === "login") root.kbdOpen = root.tablet

    // Palette: the wallpaper's when "Use wallpaper colours" is on (written by
    // ../utils/lock-colors.sh), otherwise Everforest, as in ../theme.js
    FileView {
        id: paletteFile
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state")
              + "/quickshell/lock-colors.json"
        blockLoading: true
        printErrors: false
    }
    readonly property var lockPalette: Colors.parse(paletteFile.text())
    function pal(key, fallback) { return Colors.pick(lockPalette, key, fallback) }
    function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

    readonly property color colInk:        pal("ink", "#e5dfc5")
    readonly property color colInkSoft:    pal("inkSoft", "#d3c6aa")
    readonly property color colInkFaint:   pal("inkFaint", "#9da9a0")
    readonly property color colInkWhisper: pal("inkWhisper", "#7a8478")
    readonly property color colWrong:      pal("wrong", "#e67e80")

    readonly property color accent:     pal("accent", "#a7c080")
    readonly property color accentDeep: Qt.darker(accent, 1.37)
    readonly property color onAccent:   pal("onAccent", "#232a2e")
    readonly property color surface:    pal("surface", "#1e2326")
    readonly property color item:       pal("item", "#2d353b")

    readonly property color cardBg:   alpha(surface, 0.78)
    readonly property color itemBg:   alpha(item, 0.85)

    readonly property color hairline:       alpha(colInk, 0.10)
    readonly property color hairlineStrong: alpha(colInk, 0.22)

    // your longitude, as in lib/weather.sh
    readonly property real observerLon: 0

    property string currentView: "lock"
    // "idle" | "typing" | "auth" | "ok" | "wrong"
    property string authState: "idle"
    property string statusMessage: ""
    // "" | "rejected" | "ok"
    property string fingerFeedback: ""

    // Prompt hides after 15 s
    IdleMonitor {
        id: idle
        timeout: 15
        // Videos shouldn't keep it awake
        respectInhibitors: false
    }
    // Resume isn't input
    Timer {
        id: wakeHold
        interval: 15000
    }
    readonly property bool promptAwake: !idle.isIdle || wakeHold.running

    // Fonts: the rice uses Manrope everywhere
    readonly property string fontSerif:         "Manrope"
    readonly property string fontItalic2:       "Manrope"
    readonly property string fontMono:          "Manrope"
    readonly property string fontDisplay:       "Manrope"
    readonly property string fontDisplayItalic: "Manrope"

    // Clock
    property date now: new Date()
    Timer {
        interval: 1000 - (new Date().getMilliseconds())
        running: true
        repeat: true
        onTriggered: {
            root.now = new Date()
            interval = 1000 - (new Date().getMilliseconds())
        }
    }

    Connections {
        target: root.auth

        function onUnlocked(method) {
            resetTimer.stop()
            fingerFeedbackTimer.stop()
            root.statusMessage = ""
            root.authState = "ok"
            root.fingerFeedback = "ok"
            fadeOut.start()
        }

        function onFingerRejected(triesLeft) {
            // Last miss opens the card
            if (triesLeft > 0) {
                root.fingerFeedback = "rejected"
                fingerFeedbackTimer.restart()
                return
            }
            root.fingerFeedback = ""
            root.currentView = "login"
            root.statusMessage = "Fingerprint not recognised. Type your password."
            root.authState = "wrong"
            resetTimer.clearPassword = false
            resetTimer.restart()
        }

        function onPasswordRejected() {
            root.statusMessage = "Wrong password. Try again."
            root.authState = "wrong"
            resetTimer.clearPassword = true
            resetTimer.restart()
        }

        function onWoke() {
            wakeHold.restart()
        }
    }

    Timer {
        id: resetTimer
        property bool clearPassword: false
        interval: 1600
        onTriggered: {
            root.authState = "idle"
            root.statusMessage = ""
            if (clearPassword) loginPage.clearPassword()
        }
    }

    Timer {
        id: fingerFeedbackTimer
        interval: 2200
        onTriggered: root.fingerFeedback = ""
    }

    // Short, unlock happens right after
    SequentialAnimation {
        id: fadeOut
        NumberAnimation { target: stage; property: "opacity"; to: 0; duration: 150; easing.type: Easing.OutCubic }
        ScriptAction { script: root.unlockFinished() }
    }

    // Reloads when the file changes
    // Desktop wallpaper: what awww shows now, else the theme wallpaper
    property string wallpaperPath: ""
    readonly property string profilePath: Quickshell.env("HOME") + "/.config/quickshell/profile.jpg"
    Process {
        running: true
        command: ["bash", "-c",
            "p=$(awww query 2>/dev/null | sed -n 's/.*image: //p' | head -1); " +
            "if [ -z \"$p\" ] || [ ! -f \"$p\" ]; then " +
            "  m=$(cat \"$HOME/.cache/quickshell/theme_mode\" 2>/dev/null); " +
            "  p=\"$HOME/.config/hypr/wallpapers/default-${m:-dark}.jpg\"; " +
            "  [ -f \"$p\" ] || p=\"$HOME/.config/hypr/wallpapers/default-dark.jpg\"; " +
            "fi; printf '%s\\n' \"$p\""]
        stdout: StdioCollector { onStreamFinished: root.wallpaperPath = text.trim() }
    }
    property int wallpaperRev: 0
    property bool wallpaperExists: false
    readonly property bool hasWallpaper: wallpaper.status === Image.Ready

    FileView {
        id: wallpaperFile
        path: root.wallpaperPath
        watchChanges: true
        printErrors: false
        onLoaded: root.wallpaperExists = true
        onLoadFailed: root.wallpaperExists = false
        onFileChanged: {
            reload()
            wallpaperRetry.attempts = 0
            root.wallpaperRev++
        }
    }

    // Half-written saves fail to decode
    Timer {
        id: wallpaperRetry
        property int attempts: 0
        interval: 800
        onTriggered: {
            attempts++
            root.wallpaperRev++
        }
    }

    Image {
        id: wallpaper
        anchors.fill: parent
        // Query only busts the cache
        source: root.wallpaperExists ? "file://" + root.wallpaperPath + "?rev=" + root.wallpaperRev : ""
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        sourceSize.width: root.width
        sourceSize.height: root.height
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 600 } }
        layer.enabled: true
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 48
            blur: root.currentView === "login" ? 0.8 : 0.0
            Behavior on blur { NumberAnimation { duration: 700; easing.type: Easing.OutCubic } }
        }
        onStatusChanged: {
            if (status === Image.Ready) wallpaperRetry.attempts = 0
            else if (status === Image.Error && wallpaperRetry.attempts < 4) wallpaperRetry.restart()
        }
        // Slow push-in, as in SDDM
        transform: Scale {
            origin.x: wallpaper.width / 2
            origin.y: wallpaper.height / 2
            xScale: root.currentView === "login" ? 1.06 : 1.0
            yScale: root.currentView === "login" ? 1.06 : 1.0
            Behavior on xScale { NumberAnimation { duration: 900; easing.type: Easing.OutCubic } }
            Behavior on yScale { NumberAnimation { duration: 900; easing.type: Easing.OutCubic } }
        }
    }

    Rectangle {
        anchors.fill: parent
        visible: root.hasWallpaper
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.20) }
            GradientStop { position: 0.4; color: Qt.rgba(0, 0, 0, 0.0) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.35) }
        }
    }

    // Dim instead of blur
    Rectangle {
        anchors.fill: parent
        visible: root.hasWallpaper
        color: "#000000"
        opacity: root.currentView === "login" ? 0.25 : 0.0
        Behavior on opacity { NumberAnimation { duration: 700; easing.type: Easing.OutCubic } }
    }

    // Page stack
    Item {
        id: stage
        anchors.fill: parent

        Lockscreen {
            id: lockPage
            width: parent.width
            height: parent.height
            enabled: root.currentView === "lock"
            now: root.now
            fingerTriesLeft: root.auth.fingerTriesLeft
            fingerReady: root.auth.fingerReady
            fingerListening: root.auth.fingerListening
            fingerFeedback: root.fingerFeedback
            promptAwake: root.promptAwake
            y: root.currentView === "login" ? -parent.height * 0.12 : 0
            opacity: root.currentView === "login" ? 0 : 1
            Behavior on y       { NumberAnimation { duration: 700; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }

            onAdvance: root.currentView = "login"
        }

        Login {
            id: loginPage
            width: parent.width
            // the card re-centres above the on-screen keyboard
            height: parent.height - (root.kbdOpen ? touchKbd.height + 24 : 0)
            Behavior on height { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
            enabled: root.currentView === "login"
            now: root.now
            currentView: root.currentView
            authState: root.authState
            statusMessage: root.statusMessage
            userName: Quickshell.env("USER") || ""
            fingerTriesLeft: root.auth.fingerTriesLeft
            fingerReady: root.auth.fingerReady
            fingerListening: root.auth.fingerListening
            readerDead: root.auth.readerDead
            fingerFeedback: root.fingerFeedback
            promptAwake: root.promptAwake
            y: root.currentView === "login" ? 0 : parent.height
            opacity: root.currentView === "login" ? 1 : 0
            Behavior on y       { NumberAnimation { duration: 700; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }

            onRequestBack: {
                root.authState = "idle"
                root.statusMessage = ""
                root.currentView = "lock"
            }
            onAuthStateRequest: function(s) { root.authState = s }
            onSubmitPassword: function(pass) {
                if (root.auth.submitPassword(pass)) {
                    resetTimer.stop()
                    root.statusMessage = ""
                    root.authState = "auth"
                }
            }
        }
    }

    focus: true
    Keys.onPressed: (event) => {
        if (root.currentView === "lock") {
            if (event.key === Qt.Key_Tab) return
            if ((event.text && event.text.length === 1) ||
                event.key === Qt.Key_Return || event.key === Qt.Key_Enter ||
                event.key === Qt.Key_Space  || event.key === Qt.Key_Down) {
                root.currentView = "login"
                event.accepted = true
            }
        } else if (event.key === Qt.Key_Escape) {
            root.authState = "idle"
            root.statusMessage = ""
            loginPage.clearPassword()
            root.currentView = "lock"
            event.accepted = true
        }
    }

    onCurrentViewChanged: {
        if (currentView === "lock") root.forceActiveFocus()
        root.kbdOpen = currentView === "login" && root.tablet
    }

    function pressKey(k) { touchKbd.press(k) } // preview.qml testing

    TouchKeyboard {
        id: touchKbd
        width: Math.min(parent.width - 32, 860)
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.kbdOpen ? parent.height - height - 16 : parent.height + 8
        visible: y < parent.height
        Behavior on y { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
        onTyped: (t) => loginPage.typeText(t)
        onBackspace: loginPage.backspace()
        onEnter: loginPage.submit()
        onHide: root.kbdOpen = false
    }

    // Keyboard button, for when the keyboard is hidden or tablet mode is not detected
    Rectangle {
        width: 52; height: 52; radius: 26
        anchors { right: parent.right; bottom: parent.bottom; margins: 20 }
        visible: root.currentView === "login" && !root.kbdOpen
        color: kbdTap.pressed ? root.accent : root.cardBg
        border.width: 1
        border.color: root.hairlineStrong
        Text {
            anchors.centerIn: parent
            text: "󰌌"
            font.family: "JetBrainsMono Nerd Font"
            font.pixelSize: 24
            color: root.colInk
        }
        MouseArea { id: kbdTap; anchors.fill: parent; onClicked: root.kbdOpen = true }
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.currentView === "lock"
        z: -1
        onClicked: root.currentView = "login"
    }

    Component.onCompleted: forceActiveFocus()
}
