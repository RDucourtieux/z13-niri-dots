import QtQuick
import Quickshell
import Quickshell.Wayland
import "../lib" as Lib
import "../lib/NiriState.js" as NS
import "WindowMenu.js" as Place

// Window menu: width presets, workspace to send the window to, fullscreen,
// float / tile, close. Opened by a long press (or right click) on an app icon
// in the taskbar, or by a 3-finger tap (touchd -> `qs ipc call shell windowMenu`)
// for the focused window. A transparent layer over the whole screen: a tap
// anywhere outside the card closes it, and that tap goes nowhere else.
PanelWindow {
    id: menu
    color: "transparent"
    visible: false
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "kyo-window-menu"
    focusable: visible
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    property int windowId: -1
    property real atX: 0
    property real atY: 0
    readonly property var win: { Lib.NiriService.revision; return Lib.NiriService.state.windows[windowId] ?? null }
    readonly property var targets: { Lib.NiriService.revision; return NS.workspaceTargets(Lib.NiriService.state, windowId) }

    // x, y: this screen's logical px (the menu opens above that point)
    function openFor(id, x, y) {
        if (id === undefined || id === null || !Lib.NiriService.state.windows[id]) return
        windowId = id
        atX = x
        atY = y
        visible = true
        keys.forceActiveFocus()
    }
    function openFocused(x, y) {
        const id = Lib.NiriService.state.focusedWindowId
        if (id !== null && id !== undefined) openFor(id, x, y)
    }
    function close() { visible = false; windowId = -1 }

    // The window went away (closed elsewhere): nothing left to act on
    onWinChanged: if (visible && !win) close()

    Lib.ThemeEngine { id: theme }
    QtObject {
        id: pal
        property color text: String(theme.textPrimary)
        property color soft: Qt.rgba(theme.textPrimary.r, theme.textPrimary.g, theme.textPrimary.b, 0.10)
        property color danger: "#e67e80"
    }

    function appIcon(cls) {
        if (!cls) return ""
        const entry = DesktopEntries.byId(cls) || DesktopEntries.heuristicLookup(cls)
        const name = (entry && entry.icon !== "") ? entry.icon : cls
        if (name.charAt(0) === "/") return "file://" + name
        return Quickshell.iconPath(name, true)
    }

    Item {
        id: keys
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: menu.close()

        // Outside the card: close, and swallow the tap
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: menu.close()
        }

        Rectangle {
            id: card
            readonly property point pos: Place.placeMenu(menu.atX, menu.atY, width, height, menu.width, menu.height)
            x: pos.x
            y: pos.y
            width: 220
            height: col.implicitHeight + 12
            radius: 12
            color: String(theme.bgMain)
            border.width: 1
            border.color: Qt.rgba(theme.textPrimary.r, theme.textPrimary.g, theme.textPrimary.b, 0.12)

            // Taps on the card's padding must not reach the close area below
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

            Column {
                id: col
                anchors.centerIn: parent
                width: parent.width - 12
                spacing: 2

                // Which window this is about (on the 3-finger path it is the focused one)
                Row {
                    width: col.width
                    height: 36
                    leftPadding: 10
                    spacing: 8
                    Image {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 18; height: 18
                        sourceSize: Qt.size(36, 36)
                        source: menu.appIcon(menu.win?.app_id ?? "")
                        visible: status === Image.Ready
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: col.width - 46
                        text: menu.win?.title || menu.win?.app_id || ""
                        elide: Text.ElideRight
                        font.family: theme.textFont
                        font.weight: 700
                        font.pixelSize: 13
                        color: pal.text
                    }
                }

                // Width presets (tablet: no Mod+R, no mouse to drag the edge)
                Row {
                    id: widthRow
                    width: col.width
                    height: 40
                    Repeater {
                        model: [0.25, 0.5, 0.75, 1]
                        MenuButton {
                            required property real modelData
                            width: widthRow.width / 4
                            label: Math.round(modelData * 100) + "%"
                            onTapped: {
                                const w = menu.win
                                if (w) Lib.NiriService.windowWidth(modelData, w.id, w.is_floating === true)
                                menu.close()
                            }
                        }
                    }
                }

                Separator {}

                // Send to a workspace (the window stays where you are, like Mod+Shift+N)
                Flow {
                    id: wsRow
                    width: col.width
                    readonly property real cell: Math.floor(col.width / Math.max(5, Math.min(menu.targets.length, 7)))
                    Repeater {
                        model: menu.targets
                        MenuButton {
                            required property var modelData
                            width: wsRow.cell
                            label: String(modelData.idx)
                            selected: modelData.current
                            onTapped: {
                                if (modelData.current) return
                                const args = NS.moveToWorkspaceArgs(menu.windowId, modelData.ref)
                                if (args) Quickshell.execDetached(args)
                                menu.close()
                            }
                        }
                    }
                }

                Separator {}

                Repeater {
                    model: [
                        { act: "fullscreen", icon: "󰊓", label: "Fullscreen" },
                        { act: "floating",   icon: "󰖯", label: "Float / tile" },
                        { act: "close",      icon: "󰅖", label: "Close" }
                    ]
                    MenuButton {
                        required property var modelData
                        width: col.width
                        icon: modelData.icon
                        label: modelData.label
                        danger: modelData.act === "close"
                        onTapped: {
                            if (menu.windowId >= 0) Lib.NiriService.windowAction(modelData.act, menu.windowId)
                            menu.close()
                        }
                    }
                }
            }
        }
    }

    component Separator: Rectangle {
        width: col.width - 16
        x: 8
        height: 1
        color: pal.soft
    }

    // Finger-sized button: an icon + label row, or a centred label
    component MenuButton: Rectangle {
        id: btn
        property string icon: ""
        property string label: ""
        property bool danger: false
        property bool selected: false
        signal tapped()
        height: 40
        radius: 9
        color: selected ? Qt.rgba(theme.barAccent.r, theme.barAccent.g, theme.barAccent.b, 0.30)
             : (tap.pressed || hover.hovered) ? pal.soft : "transparent"
        HoverHandler { id: hover }
        Row {
            anchors.verticalCenter: parent.verticalCenter
            x: btn.icon ? 12 : (btn.width - width) / 2
            spacing: 10
            Text {
                visible: btn.icon !== ""
                text: btn.icon
                font.family: theme.iconFont
                font.pixelSize: 15
                color: btn.danger ? pal.danger : pal.text
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: btn.label
                font.family: theme.textFont
                font.weight: 600
                font.pixelSize: btn.icon ? 13 : 12
                color: btn.danger ? pal.danger : pal.text
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        MouseArea {
            id: tap
            anchors.fill: parent
            onClicked: btn.tapped()
        }
    }
}
