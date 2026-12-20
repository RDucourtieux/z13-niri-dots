// SDDM greeter: desktop wallpaper, Everforest palette, Manrope, rounded translucent card.
// The Quickshell lock (.config/quickshell/lock/LockSurface.qml) is a copy of this
// screen, so locking looks like logging in: keep the two in step.

import QtQuick
import QtQuick.Controls
import QtQuick.Effects

Rectangle {
    id: root
    width: 1920
    height: 1080
    color: surface

    // Palette: Everforest like quickshell/lock/LockSurface.qml, unless the shell
    // passed its wallpaper colours (theme.conf.user, written by
    // ~/.config/quickshell/utils/login-theme.sh).
    function cfg(key, fallback) {
        var v = (typeof config !== "undefined") ? config[key] : undefined
        return (v && /^#[0-9a-fA-F]{6}$/.test(String(v))) ? String(v) : fallback
    }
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

    FontLoader { id: manrope; source: "assets/Manrope.ttf" }
    readonly property string fontSerif: manrope.name || "Manrope"
    readonly property string fontMono:  fontSerif

    readonly property real padV: Math.max(36, Math.min(72, height * 0.05))
    readonly property real padH: Math.max(36, Math.min(84, width * 0.05))

    property int sessionIndex: (typeof sessionModel !== "undefined") ? sessionModel.lastIndex : 0
    property string userName: (typeof userModel !== "undefined" && userModel.lastUser) ? userModel.lastUser : "user"
    // "idle" | "auth" | "wrong"
    property string authState: "idle"
    property bool kbdOpen: false

    property date now: new Date()
    Timer { interval: 1000; running: true; repeat: true; onTriggered: root.now = new Date() }

    Connections {
        target: (typeof sddm !== "undefined") ? sddm : null
        ignoreUnknownSignals: true
        function onLoginFailed() {
            root.authState = "wrong"
            pwField.text = ""
            shake.start()
            wrongReset.restart()
        }
    }
    Timer { id: wrongReset; interval: 1800; onTriggered: root.authState = "idle" }

    function submit() {
        if (pwField.text.length === 0 || root.authState === "auth") return
        root.authState = "auth"
        if (typeof sddm !== "undefined") sddm.login(root.userName, pwField.text, root.sessionIndex)
    }

    // Background: the desktop wallpaper, blurred and dimmed
    Image {
        id: wallpaper
        anchors.fill: parent
        source: (typeof config !== "undefined" && config.background) ? config.background : "assets/background.jpg"
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        layer.enabled: true
        layer.effect: MultiEffect { blurEnabled: true; blurMax: 48; blur: 0.8 }
    }
    Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.25 }

    // Clock, top-left
    Column {
        anchors { left: parent.left; top: parent.top; leftMargin: root.padH; topMargin: root.padV }
        spacing: 4
        Text {
            text: Qt.formatTime(root.now, "HH:mm")
            font.family: root.fontSerif
            font.pixelSize: Math.max(72, Math.min(120, root.width * 0.06))
            font.weight: Font.Light
            color: root.colInk
        }
        Text {
            leftPadding: 4
            text: Qt.formatDate(root.now, "dddd, d MMMM yyyy")
            font.family: root.fontSerif
            font.pixelSize: Math.max(20, Math.min(28, root.width * 0.015))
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
                    source: (typeof config !== "undefined" && config.avatar) ? config.avatar : "assets/avatar.jpg"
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
                text: "Welcome back, <span style='color:" + root.accent + "'>" + root.userName + "</span>"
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
                topPadding: 16
                font.family: root.fontSerif
                font.pixelSize: 14
                color: root.authState === "wrong" ? root.colWrong
                     : root.authState === "auth" ? root.accent : root.colInkFaint
                text: root.authState === "wrong" ? "Wrong password. Try again."
                    : root.authState === "auth" ? "Checking…" : "Type your password to log in."
            }

            // Session picker
            Item { width: 1; height: 18 }
            Rectangle {
                id: sessionPill
                anchors.horizontalCenter: parent.horizontalCenter
                width: sessionLabel.implicitWidth + 40
                height: 34
                radius: 17
                color: sessionTap.containsMouse ? root.itemBg : "transparent"
                border.width: 1
                border.color: root.hairline
                Text {
                    id: sessionLabel
                    anchors.centerIn: parent
                    font.family: root.fontSerif
                    font.pixelSize: 14
                    color: root.colInkSoft
                    text: {
                        if (typeof sessionModel === "undefined" || sessionModel.count === 0) return "session"
                        var idx = sessionModel.index(root.sessionIndex, 0)
                        return (sessionModel.data(idx, Qt.UserRole + 4) || sessionModel.data(idx, Qt.DisplayRole) || "session") + " ▾"
                    }
                }
                MouseArea {
                    id: sessionTap
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: sessionPopup.opened ? sessionPopup.close() : sessionPopup.open()
                }

                Popup {
                    id: sessionPopup
                    y: parent.height + 8
                    x: (parent.width - width) / 2
                    width: 260
                    padding: 6
                    background: Rectangle { radius: 16; color: root.alpha(root.surface, 0.96); border.color: root.hairline; border.width: 1 }
                    contentItem: ListView {
                        id: sessionList
                        implicitHeight: contentHeight
                        interactive: false
                        model: (typeof sessionModel !== "undefined") ? sessionModel : []
                        delegate: Rectangle {
                            required property int index
                            required property string name
                            width: sessionList.width
                            height: 38
                            radius: 12
                            color: index === root.sessionIndex ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.15)
                                 : itemTap.containsMouse ? root.itemBg : "transparent"
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                x: 14
                                text: name
                                font.family: root.fontSerif
                                font.pixelSize: 14
                                color: index === root.sessionIndex ? root.accent : root.colInkSoft
                            }
                            MouseArea {
                                id: itemTap
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: { root.sessionIndex = index; sessionPopup.close(); pwField.forceActiveFocus() }
                            }
                        }
                    }
                }
            }
        }
    }

    // Power buttons, bottom-left (the keyboard button sits bottom-right, as on the lock)
    Row {
        anchors { left: parent.left; bottom: parent.bottom; leftMargin: root.padH; bottomMargin: root.padV }
        spacing: 12
        Repeater {
            model: [
                { glyph: "󰒲", act: "suspend" },
                { glyph: "󰜉", act: "reboot" },
                { glyph: "󰐥", act: "powerOff" }
            ]
            delegate: Rectangle {
                required property var modelData
                width: 46; height: 46; radius: 23
                color: pTap.pressed ? root.accent : (pTap.containsMouse ? root.itemBg : root.cardBg)
                border.width: 1
                border.color: root.hairline
                Text {
                    anchors.centerIn: parent
                    text: modelData.glyph
                    font.family: "JetBrainsMono Nerd Font"
                    font.pixelSize: 20
                    color: root.colInkSoft
                }
                MouseArea {
                    id: pTap
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: {
                        if (typeof sddm === "undefined") return
                        if (modelData.act === "suspend") sddm.suspend()
                        else if (modelData.act === "reboot") sddm.reboot()
                        else sddm.powerOff()
                    }
                }
            }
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

    Component.onCompleted: pwField.forceActiveFocus()
}
