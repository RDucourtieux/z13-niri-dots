// One per screen. A copy of the SDDM login (sddm/themes/surface/Main.qml), so
// locking looks exactly like logging in: same wallpaper, colours, layout, sizes.
// Keep the two in step when changing either.

import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Window
import Quickshell
import Quickshell.Io
import "colors.js" as Colors

Rectangle {
    id: root
    color: surface

    required property var auth
    signal unlockFinished()

    // Palette: the wallpaper's when "Use wallpaper colours" is on (written by
    // ../utils/lock-colors.sh, the same colours login-theme.sh hands to SDDM),
    // otherwise Everforest, as in the SDDM theme.
    FileView {
        id: paletteFile
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state")
              + "/quickshell/lock-colors.json"
        blockLoading: true
        printErrors: false
    }
    readonly property var lockPalette: Colors.parse(paletteFile.text())
    function cfg(key, fallback) { return Colors.pick(lockPalette, key, fallback) }
    function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

    readonly property color colInk:        cfg("ink", "#e5dfc5")
    readonly property color colInkSoft:    cfg("inkSoft", "#d3c6aa")
    readonly property color colInkFaint:   cfg("inkFaint", "#9da9a0")
    readonly property color colInkWhisper: cfg("inkWhisper", "#7a8478")
    readonly property color colWrong:      cfg("wrong", "#e67e80")
    readonly property color accent:        cfg("accent", "#a7c080")
    readonly property color onAccent:      cfg("onAccent", "#232a2e")
    readonly property color surface:       cfg("surface", "#1e2326")
    readonly property color cardBg:  alpha(surface, 0.78)
    readonly property color itemBg:  alpha(cfg("item", "#2d353b"), 0.85)
    readonly property color hairline: alpha(colInk, 0.10)

    readonly property string fontSerif: "Manrope"
    readonly property string fontMono:  fontSerif

    // "idle" | "auth" | "wrong"
    property string authState: "idle"
    property string statusMessage: ""
    property bool kbdOpen: false

    // Tablet mode (keyboard detached): open the on-screen keyboard.
    // Other surfaces, the on-screen keyboard included, are hidden while the session is locked.
    property bool tablet: false
    Process {
        command: ["bash", Qt.resolvedUrl("../utils/tablet-watch.sh").toString().replace(/^file:\/\//, "")]
        running: true
        stdout: SplitParser { onRead: (line) => root.tablet = (line.trim() === "on") }
    }
    onTabletChanged: root.kbdOpen = root.tablet

    // Session name, as the SDDM pill shows it (Name= of the session's .desktop)
    property string sessionName: "session"
    Process {
        running: true
        command: ["bash", "-c",
            "for f in /usr/share/wayland-sessions/\"$XDG_SESSION_DESKTOP\".desktop /usr/share/wayland-sessions/*.desktop; do " +
            "  [ -f \"$f\" ] && sed -n 's/^Name=//p' \"$f\" | head -1 && exit; done"]
        stdout: StdioCollector { onStreamFinished: if (text.trim() !== "") root.sessionName = text.trim() }
    }

    property date now: new Date()
    Timer { interval: 1000; running: true; repeat: true; onTriggered: root.now = new Date() }

    Connections {
        target: root.auth

        function onUnlocked(method) {
            wrongReset.stop()
            fadeOut.start()
        }
        function onPasswordRejected() { root.fail("") }
        // Only with a fingerprint reader (Auth.hasReader): the last miss counts as a failure
        function onFingerRejected(triesLeft) {
            if (triesLeft === 0) root.fail("Fingerprint not recognised. Type your password.")
        }
    }

    function fail(message) {
        root.statusMessage = message
        root.authState = "wrong"
        pwField.text = ""
        shake.start()
        wrongReset.restart()
    }
    Timer { id: wrongReset; interval: 1800; onTriggered: { root.authState = "idle"; root.statusMessage = "" } }

    function submit() {
        if (pwField.text.length === 0 || root.authState === "auth") return
        if (root.auth.submitPassword(pwField.text)) {
            wrongReset.stop()
            root.statusMessage = ""
            root.authState = "auth"
        }
    }

    // Short, unlock happens right after
    SequentialAnimation {
        id: fadeOut
        NumberAnimation { target: content; property: "opacity"; to: 0; duration: 150; easing.type: Easing.OutCubic }
        ScriptAction { script: root.unlockFinished() }
    }

    // Desktop wallpaper: what awww shows now (login-theme.sh copies the same file
    // for SDDM), else the theme wallpaper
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

    // Reloads when the file changes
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

    // SDDM draws at the panel's native resolution (scale 1) while niri scales
    // the session (1.5 on the Z13). Lay the page out in physical pixels and
    // shrink it back, so every size matches the login screen pixel for pixel.
    // The scale comes from niri: Qt's Screen.devicePixelRatio rounds it up to 2.
    property real dpr: 1
    Process {
        running: Screen.name !== ""
        command: ["niri", "msg", "-j", "outputs"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const s = JSON.parse(text)[Screen.name].logical.scale
                    if (s > 0) root.dpr = s
                } catch (e) {}
            }
        }
    }

    Item {
        id: page
        width: root.width * root.dpr
        height: root.height * root.dpr
        scale: 1 / root.dpr
        transformOrigin: Item.TopLeft

        readonly property real padV: Math.max(36, Math.min(72, height * 0.05))
        readonly property real padH: Math.max(36, Math.min(84, width * 0.05))

        // Background: the desktop wallpaper, blurred and dimmed
        Image {
            id: wallpaper
            anchors.fill: parent
            // Query only busts the cache
            source: root.wallpaperExists ? "file://" + root.wallpaperPath + "?rev=" + root.wallpaperRev : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            layer.enabled: true
            // as SDDM renders it, one texel per screen pixel
            layer.textureSize: Qt.size(width, height)
            layer.effect: MultiEffect { blurEnabled: true; blurMax: 48; blur: 0.8 }
            onStatusChanged: {
                if (status === Image.Ready) wallpaperRetry.attempts = 0
                else if (status === Image.Error && wallpaperRetry.attempts < 4) wallpaperRetry.restart()
            }
        }
        Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.25 }

        Item {
            id: content
            anchors.fill: parent

            // Clock, top-left
            Column {
                anchors { left: parent.left; top: parent.top; leftMargin: page.padH; topMargin: page.padV }
                spacing: 4
                Text {
                    text: Qt.formatTime(root.now, "HH:mm")
                    font.family: root.fontSerif
                    font.pixelSize: Math.max(72, Math.min(120, page.width * 0.06))
                    font.weight: Font.Light
                    color: root.colInk
                }
                Text {
                    leftPadding: 4
                    text: Qt.formatDate(root.now, "dddd, d MMMM yyyy")
                    font.family: root.fontSerif
                    font.pixelSize: Math.max(20, Math.min(28, page.width * 0.015))
                    color: root.accent
                }
            }

            // Card
            Item {
                id: cardContainer
                anchors.horizontalCenter: parent.horizontalCenter
                y: (parent.height - (root.kbdOpen ? touchKbd.height + 24 : 0) - height) / 2
                Behavior on y { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                width: Math.min(520, parent.width * 0.92)
                height: cardContent.height + 96

                SequentialAnimation {
                    id: shake
                    NumberAnimation { target: cardContent; property: "anchors.horizontalCenterOffset"; to: -8; duration: 70 }
                    NumberAnimation { target: cardContent; property: "anchors.horizontalCenterOffset"; to: 8; duration: 70 }
                    NumberAnimation { target: cardContent; property: "anchors.horizontalCenterOffset"; to: -5; duration: 70 }
                    NumberAnimation { target: cardContent; property: "anchors.horizontalCenterOffset"; to: 0; duration: 70 }
                }

                Rectangle {
                    anchors.fill: parent
                    radius: 24
                    color: root.cardBg
                    border.color: root.hairline
                    border.width: 1
                }

                Column {
                    id: cardContent
                    anchors.centerIn: parent
                    width: parent.width - 96
                    spacing: 0

                    Item {
                        width: parent.width; height: 96 + 20
                        Image {
                            id: avatarImg
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 96; height: 96
                            source: "file://" + root.profilePath
                            fillMode: Image.PreserveAspectCrop
                            sourceSize: Qt.size(192, 192)
                            visible: false
                        }
                        Rectangle { id: avatarMask; anchors.fill: avatarImg; radius: width / 2; visible: false; layer.enabled: true }
                        MultiEffect {
                            anchors.fill: avatarImg
                            source: avatarImg
                            maskEnabled: true
                            maskSource: avatarMask
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1.0
                        }
                        Rectangle {
                            anchors.fill: avatarImg
                            radius: width / 2
                            color: "transparent"
                            border.color: root.accent
                            border.width: 2
                            opacity: 0.6
                        }
                    }

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        font.family: root.fontSerif
                        font.pixelSize: 30
                        font.weight: Font.DemiBold
                        color: root.colInk
                        textFormat: Text.RichText
                        text: "Welcome back, <span style='color:" + root.accent + "'>" + (Quickshell.env("USER") || "") + "</span>"
                        bottomPadding: 24
                    }

                    Row {
                        width: parent.width
                        height: 48
                        spacing: 15

                        Rectangle {
                            width: parent.width - 48 - 15
                            height: parent.height
                            radius: height / 2
                            color: root.itemBg
                            border.width: 1
                            border.color: root.authState === "wrong" ? root.colWrong
                                        : pwField.activeFocus ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.6) : root.hairline
                            Behavior on border.color { ColorAnimation { duration: 200 } }

                            TextField {
                                id: pwField
                                anchors.fill: parent
                                anchors.leftMargin: 20
                                anchors.rightMargin: 16
                                echoMode: TextInput.Password
                                passwordCharacter: "●"
                                placeholderText: "Password"
                                placeholderTextColor: root.colInkWhisper
                                color: root.colInk
                                selectionColor: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.4)
                                font.family: root.fontSerif
                                font.pixelSize: 17
                                background: Item {}
                                focus: true
                                enabled: root.authState !== "auth"
                                Keys.onReturnPressed: root.submit()
                                Keys.onEnterPressed: root.submit()
                                Keys.onEscapePressed: text = ""
                            }
                        }

                        Rectangle {
                            width: 48; height: 48; radius: 24
                            color: pwField.text.length > 0 ? root.accent : root.itemBg
                            border.width: 1
                            border.color: pwField.text.length > 0 ? root.accent : root.hairline
                            Behavior on color { ColorAnimation { duration: 200 } }
                            Text {
                                anchors.centerIn: parent
                                text: "→"
                                font.family: root.fontSerif
                                font.pixelSize: 20
                                font.weight: Font.Bold
                                color: pwField.text.length > 0 ? root.onAccent : root.colInkFaint
                            }
                            MouseArea { anchors.fill: parent; onClicked: root.submit() }
                        }
                    }

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        topPadding: 16
                        font.family: root.fontSerif
                        font.pixelSize: 14
                        color: root.authState === "wrong" ? root.colWrong
                             : root.authState === "auth" ? root.accent : root.colInkFaint
                        text: root.authState === "wrong" ? (root.statusMessage || "Wrong password. Try again.")
                            : root.authState === "auth" ? "Checking…" : "Type your password to log in."
                    }

                    // Session pill, as on the login (one session here, nothing to pick)
                    Item { width: 1; height: 18 }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: sessionLabel.implicitWidth + 40
                        height: 34
                        radius: 17
                        color: sessionHover.containsMouse ? root.itemBg : "transparent"
                        border.width: 1
                        border.color: root.hairline
                        Text {
                            id: sessionLabel
                            anchors.centerIn: parent
                            font.family: root.fontSerif
                            font.pixelSize: 14
                            color: root.colInkSoft
                            text: root.sessionName + " ▾"
                        }
                        MouseArea { id: sessionHover; anchors.fill: parent; hoverEnabled: true }
                    }
                }
            }

            // Power buttons, bottom-left. Restart and power off need a second
            // click here, since a session is open behind the lock.
            Row {
                id: powerRow
                anchors { left: parent.left; bottom: parent.bottom; leftMargin: page.padH; bottomMargin: page.padV }
                spacing: 12

                // "" | "reboot" | "poweroff"
                property string armed: ""
                Timer { id: disarm; interval: 3000; onTriggered: powerRow.armed = "" }
                function press(act) {
                    if (act !== "suspend" && powerRow.armed !== act) {
                        powerRow.armed = act
                        disarm.restart()
                        return
                    }
                    powerRow.armed = ""
                    Quickshell.execDetached(["systemctl", act])
                }

                Repeater {
                    model: [
                        { glyph: "󰒲", act: "suspend" },
                        { glyph: "󰜉", act: "reboot" },
                        { glyph: "󰐥", act: "poweroff" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool isArmed: powerRow.armed === modelData.act
                        width: 46; height: 46; radius: 23
                        color: pTap.pressed ? root.accent : (pTap.containsMouse ? root.itemBg : root.cardBg)
                        border.width: 1
                        border.color: isArmed ? root.colWrong : root.hairline
                        Text {
                            anchors.centerIn: parent
                            text: modelData.glyph
                            font.family: "JetBrainsMono Nerd Font"
                            font.pixelSize: 20
                            color: parent.isArmed ? root.colWrong : root.colInkSoft
                        }
                        MouseArea {
                            id: pTap
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: powerRow.press(modelData.act)
                        }
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: 4
                    text: powerRow.armed === "reboot" ? "Click again to restart"
                        : powerRow.armed === "poweroff" ? "Click again to power off" : ""
                    font.family: root.fontSerif
                    font.pixelSize: 14
                    color: root.colWrong
                }
            }

            TouchKeyboard {
                id: touchKbd
                width: Math.min(parent.width - 32, 860)
                anchors.horizontalCenter: parent.horizontalCenter
                y: root.kbdOpen ? parent.height - height - 16 : parent.height + 8
                visible: y < parent.height
                Behavior on y { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                onTyped: (t) => { pwField.insert(pwField.cursorPosition, t); pwField.forceActiveFocus() }
                onBackspace: { const c = pwField.cursorPosition; if (c > 0) pwField.remove(c - 1, c) }
                onEnter: root.submit()
                onHide: root.kbdOpen = false
            }

            Rectangle {
                width: 52; height: 52; radius: 26
                anchors { right: parent.right; bottom: parent.bottom; margins: 20 }
                visible: !root.kbdOpen
                color: kbdTap.pressed ? root.accent : root.cardBg
                border.width: 1
                border.color: root.hairline
                Text {
                    anchors.centerIn: parent
                    text: "󰌌"
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 24
                    color: root.colInk
                }
                MouseArea { id: kbdTap; anchors.fill: parent; onClicked: root.kbdOpen = true }
            }
        }
    }

    function pressKey(k) { touchKbd.press(k) } // preview.qml testing

    Component.onCompleted: pwField.forceActiveFocus()
}
