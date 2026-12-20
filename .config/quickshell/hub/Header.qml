import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import QtQuick.Effects
import Quickshell
import "../lib" as Lib
import "../config.js" as Config

Item {
  id: root
  property bool active: true
  required property QtObject theme
  property string profileName: Config.PROFILE_NAME || Quickshell.env("USER") || ""
  property string profileImage: Qt.resolvedUrl("../profile.jpg").toString().replace("file://", "")

  property bool settingsOpen: false
  property bool batteryActive: false
  property bool monitorsOpen: false
  property bool soundOpen: false
  signal closeRequested()
  signal settingsRequested()
  signal batteryToggleRequested()
  signal monitorsRequested()
  signal soundRequested()

  // --- Theme Bindings ---
  readonly property bool _isDark: theme.isDarkMode
  readonly property color _textPrimary: theme.textPrimary
  readonly property color _outline: theme.outline
  readonly property color _subtleFill: theme.subtleFill
  readonly property color _subtleFillHover: theme.subtleFillHover
  readonly property color _accentRed: theme.accentRed

  implicitHeight: 52

  function snap(cmd) {
    root.closeRequested()
    Lib.Shell.det(cmd)
  }


  ColumnLayout {
      anchors.fill: parent
      spacing: 0

      RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 52
        spacing: 12

        // Profile Pic
        Item {
          width: 32; height: 32
          Layout.alignment: Qt.AlignVCenter
          Rectangle { id: pfpMask; anchors.fill: parent; radius: 8; visible: false; layer.enabled: true; layer.smooth: true }
          Item {
            anchors.fill: parent; layer.enabled: root.visible; layer.smooth: true
            layer.effect: MultiEffect { maskEnabled: true; maskSource: pfpMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
            Image {
              anchors.fill: parent
              fillMode: Image.PreserveAspectCrop
              source: (root.profileImage.startsWith("file://") ? "" : "file://") + root.profileImage
              mipmap: true; smooth: true; cache: true; asynchronous: true
              sourceSize: Qt.size(256, 256)
            }
          }
          Rectangle {
            anchors.fill: parent
            radius: 8
            color: "transparent"
            border.width: 1
            border.color: root._outline
            antialiasing: true
          }
        }

        Text {
          text: root.profileName
          font.family: theme.textFont
          font.pixelSize: 18
          font.weight: 700
          color: root._textPrimary
          Layout.fillWidth: true
          verticalAlignment: Text.AlignVCenter
          elide: Text.ElideRight
        }

        ColumnLayout {
            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
            spacing: 5

            // Action Buttons Row
            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 7

                // Screenshot, for tablet mode: closes the hub, then shoots the screen
                // (Config.SNAP_CMD waits for the hub to be gone). Long press or right
                // click picks an area: touchd turns a finger's long press into a right
                // click, so the touch never reaches onLongPressed.
                // margin: a 44px touch target around the 30px button
                Rectangle {
                    id: snapBtn
                    width: 30; height: 30; radius: 12
                    color: snapTap.pressed || snapHover.hovered ? root._subtleFillHover : root._subtleFill
                    border.width: 1
                    border.color: root._outline
                    scale: snapTap.pressed ? 0.95 : 1.0
                    Behavior on scale { Lib.SpringSnappy {} }
                    Behavior on color  { ColorAnimation { duration: 150 } }

                    Text {
                        anchors.centerIn: parent
                        text: "\u{F0100}"
                        font.family: theme.iconFont
                        font.pixelSize: 15
                        color: root._textPrimary
                        topPadding: 1
                    }
                    HoverHandler { id: snapHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        id: snapTap
                        margin: 7
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onTapped: (eventPoint, button) => root.snap(button === Qt.RightButton
                                                                    ? Config.SNAP_AREA_CMD : Config.SNAP_CMD)
                        onLongPressed: root.snap(Config.SNAP_AREA_CMD)
                    }
                }

                // 0. Battery Stats
                Rectangle {
                    id: statsBtn
                    width: 30; height: 30; radius: 12
                    color: statsTap.pressed ? root._subtleFillHover
                          : (statsHover.hovered || root.batteryActive) ? root._subtleFillHover : root._subtleFill
                    border.width: 1
                    border.color: root.batteryActive ? theme.accent : root._outline
                    scale: statsTap.pressed ? 0.95 : 1.0
                    Behavior on scale { Lib.SpringSnappy {} }
                    Behavior on color  { ColorAnimation { duration: 150 } }
                    Behavior on border.color { ColorAnimation { duration: 150 } }

                    Text {
                        anchors.centerIn: parent
                        text: ""
                        font.family: theme.iconFont
                        font.pixelSize: 14
                        color: root.batteryActive ? theme.accent : root._textPrimary
                        topPadding: 1
                        Behavior on color { ColorAnimation { duration: 150 } }
                    }
                    HoverHandler { id: statsHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        id: statsTap
                        onTapped: root.batteryToggleRequested()
                    }
                }

                // 0b. Sound: output and microphone picker
                Rectangle {
                    id: soundBtn
                    width: 30; height: 30; radius: 12
                    color: soundTap.pressed ? root._subtleFillHover
                          : (soundHover.hovered || root.soundOpen) ? root._subtleFillHover : root._subtleFill
                    border.width: 1
                    border.color: root.soundOpen ? theme.accent : root._outline
                    scale: soundTap.pressed ? 0.95 : 1.0
                    Behavior on scale { Lib.SpringSnappy {} }
                    Behavior on color  { ColorAnimation { duration: 150 } }
                    Behavior on border.color { ColorAnimation { duration: 150 } }

                    Text {
                        anchors.centerIn: parent
                        text: "\u{F057E}"
                        font.family: theme.iconFont
                        font.pixelSize: 15
                        color: root.soundOpen ? theme.accent : root._textPrimary
                        topPadding: 1
                        Behavior on color { ColorAnimation { duration: 150 } }
                    }
                    HoverHandler { id: soundHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        id: soundTap
                        onTapped: root.soundRequested()
                    }
                }

                // 0c. Microphone mute, red while muted
                Rectangle {
                    id: micBtn
                    visible: Lib.Audio.micReady
                    width: 30; height: 30; radius: 12
                    color: micTap.pressed || micHover.hovered ? root._subtleFillHover : root._subtleFill
                    border.width: 1
                    border.color: Lib.Audio.micMuted ? root._accentRed : root._outline
                    scale: micTap.pressed ? 0.95 : 1.0
                    Behavior on scale { Lib.SpringSnappy {} }
                    Behavior on color  { ColorAnimation { duration: 150 } }
                    Behavior on border.color { ColorAnimation { duration: 150 } }

                    Text {
                        anchors.centerIn: parent
                        text: Lib.Audio.micMuted ? "\u{F036D}" : "\u{F036C}"
                        font.family: theme.iconFont
                        font.pixelSize: 15
                        color: Lib.Audio.micMuted ? root._accentRed : root._textPrimary
                        topPadding: 1
                        Behavior on color { ColorAnimation { duration: 150 } }
                    }
                    HoverHandler { id: micHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        id: micTap
                        onTapped: Lib.Audio.toggleMicMute()
                    }
                }

                // 1. Settings
                Rectangle {
                    id: settingsBtn
                    width: 30; height: 30; radius: 12
                    color: settingsTap.pressed ? root._subtleFillHover
                          : (settingsHover.hovered || root.settingsOpen) ? root._subtleFillHover : root._subtleFill
                    border.width: 1
                    border.color: root.settingsOpen ? theme.accent : root._outline
                    scale: settingsTap.pressed ? 0.95 : 1.0
                    Behavior on scale { Lib.SpringSnappy {} }
                    Behavior on color  { ColorAnimation { duration: 150 } }
                    Behavior on border.color { ColorAnimation { duration: 150 } }

                    Text {
                        anchors.centerIn: parent
                        text: ""
                        font.family: theme.iconFont
                        font.pixelSize: 16
                        color: root.settingsOpen ? theme.accent : root._textPrimary
                        topPadding: 1
                        Behavior on color { ColorAnimation { duration: 150 } }
                    }
                    HoverHandler { id: settingsHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        id: settingsTap
                        onTapped: root.settingsRequested()
                    }
                }

                // 2. Displays
                Rectangle {
                    id: monBtn
                    visible: false // displays panel is Hyprland-only; niri uses config.kdl
                    width: 30; height: 30; radius: 12
                    color: monTap.pressed ? root._subtleFillHover
                          : (monHover.hovered || root.monitorsOpen) ? root._subtleFillHover : root._subtleFill
                    border.width: 1
                    border.color: root.monitorsOpen ? theme.accent : root._outline
                    scale: monTap.pressed ? 0.95 : 1.0
                    Behavior on scale { Lib.SpringSnappy {} }
                    Behavior on color  { ColorAnimation { duration: 150 } }
                    Behavior on border.color { ColorAnimation { duration: 150 } }

                    Text {
                        anchors.centerIn: parent
                        text: "󰍺"
                        font.family: theme.iconFont
                        font.pixelSize: 14
                        color: root.monitorsOpen ? theme.accent : root._textPrimary
                        topPadding: 1
                        Behavior on color { ColorAnimation { duration: 150 } }
                    }
                    HoverHandler { id: monHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        id: monTap
                        onTapped: root.monitorsRequested()
                    }
                }


            }
        }
      }

  }

}