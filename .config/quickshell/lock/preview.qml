// Lock preview, no session lock. Closes after 20 s.
// Run: qs -p ~/.config/quickshell/lock/preview.qml

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    Auth { id: authService }

    PanelWindow {
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace: "stellarium-lock-preview"
        color: "#07090b"

        LockSurface {
            id: surface
            anchors.fill: parent
            auth: authService
            onUnlockFinished: Qt.quit()
        }
    }

    // Testing: qs -p .../preview.qml ipc call lockpreview login | keyboard
    IpcHandler {
        target: "lockpreview"
        function login(): void { surface.currentView = "login" }
        function keyboard(): void { surface.kbdOpen = !surface.kbdOpen }
        function press(k: string): void { surface.pressKey(k) }
    }

    Timer {
        interval: 20000
        running: true
        onTriggered: Qt.quit()
    }

    Component.onCompleted: authService.reset()
}
