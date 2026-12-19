pragma Singleton
import QtQuick
import Quickshell

QtObject {
    // A dashboard card asks the focused screen to open the calendar overlay
    signal calendarRequested()

    function sh(cmd)  { return ["bash", "-lc", cmd] }
    function det(cmd) { Quickshell.execDetached(sh(cmd)) }

    // Hyprland needed the pointer warped onto itself to refresh hover after a
    // layer opened; niri does not, so this is a no-op kept for callers.
    function nudgeCursor() {}
}
