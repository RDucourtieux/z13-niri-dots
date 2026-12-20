//@ pragma IconTheme Papirus-Dark
//@ pragma UseQApplication

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import "lib" as Lib
import "bars" as Bars
import "dock" as Dock
import "desktop" as Desktop
import "hub" as SystemHub
import "surface" as SurfaceApp
import "calendar" as CalendarApp

ShellRoot {
    id: shellRoot

    // Global shortcuts: niri binds call `qs ipc call shell <fn>` and the screen
    // that niri reports as focused handles it (replaces Hyprland GlobalShortcut).
    signal shortcut(string name)
    // 3-finger tap (touchd): window menu for the focused window, at fx, fy (0..1) of `output`
    signal windowMenuAt(string output, real fx, real fy)

    IpcHandler {
        target: "shell"
        function hub(): void { shellRoot.shortcut("hubToggle") }
        function drawer(): void { shellRoot.shortcut("drawerToggle") }
        function z13(): void { shellRoot.shortcut("surfaceToggle") }
        function calendar(): void { shellRoot.shortcut("calendarToggle") }
        function windowMenu(output: string, fx: string, fy: string): void {
            shellRoot.windowMenuAt(output, parseFloat(fx), parseFloat(fy))
        }
    }

    // Touching the singleton starts the clipboard watchers at launch
    Component.onCompleted: Lib.Clipboard.reload()

    // follows the focused monitor
    Lib.ThemeEngine { id: notifTheme }
    Lib.NiriBorders {}  // niri window borders follow the theme
    Lib.LoginTheme {}   // SDDM login follows the wallpaper and theme
    Lib.NotifPopups { theme: notifTheme }

    Variants {
        model: Quickshell.screens
        Scope {
            id: v
            property var modelData

            readonly property bool topStyle: Lib.Configuration.barStyle === "top"
            // every screen binds the same shortcuts
            readonly property bool focused: Lib.NiriService.focusedOutput
                ? v.modelData && Lib.NiriService.focusedOutput === v.modelData.name
                : v.modelData === Quickshell.screens[0]

            Lib.ThemeEngine {
                id: screenTheme
            }

            Desktop.ScreenBorder {
                id: border
                screen: v.modelData
                visible: !v.topStyle
                theme: screenTheme
                bottomSlide: v.taskBar ? v.taskBar.hiddenPx : 0
            }

            // Held until the settings load
            Loader {
                id: barLoader
                active: Lib.Configuration.ready
                sourceComponent: v.topStyle ? topBarComponent : taskBarComponent
            }

            Component {
                id: taskBarComponent
                Bars.TaskBar {
                    screen: v.modelData
                    drawerOpen: appDrawer.isOpen || wideDrawer.isOpen
                    hubOpen: hubWindow.visible
                    surfaceOpen: surfaceWindow.visible
                    onHasWindowsChanged: border.setTopSidesVisible(!hasWindows)
                    onLauncherClicked: isDockMode ? appDrawer.toggle() : wideDrawer.toggle()
                    onRequestHubToggle: v.toggleHub()
                    onRequestSurfaceToggle: v.toggleSurface()
                    onRequestWindowMenu: (id, x, y) => windowMenu.openFor(id, x, y)
                }
            }

            // The top bar keeps rofi as its launcher, so the dock drawers stay unused
            Component {
                id: topBarComponent
                Bars.TopBar {
                    screen: v.modelData
                    onRequestHubToggle: v.toggleHub()
                }
            }

            // Bar items that toggle an overlay, so each overlay can leave a hole
            // in its input region over its own toggle
            readonly property var taskBar: (!v.topStyle && barLoader.item) ? barLoader.item : null
            readonly property rect launcherHole: taskBar ? taskBar.launcherRect : Qt.rect(0, 0, 0, 0)
            readonly property rect clockHole: taskBar ? taskBar.clockRect : Qt.rect(0, 0, 0, 0)
            readonly property rect batteryHole: taskBar ? taskBar.batteryRect : Qt.rect(0, 0, 0, 0)

            SurfaceApp.Surface {
                id: surfaceWindow
                screen: v.modelData
                toggleHole: v.batteryHole
            }

            // They share a corner
            Connections {
                target: hubWindow
                function onVisibleChanged() { if (hubWindow.visible) surfaceWindow.close() }
            }
            Connections {
                target: surfaceWindow
                function onVisibleChanged() {
                    if (surfaceWindow.visible && hubWindow.visible) hubWindow.closeAll()
                }
            }

            function toggleSurface() { surfaceWindow.toggle() }

            // Window menu: from the taskbar's app icons, or a 3-finger tap
            Bars.WindowMenu {
                id: windowMenu
                screen: v.modelData
            }
            Connections {
                target: shellRoot
                function onWindowMenuAt(output, fx, fy) {
                    if (v.modelData?.name !== output || isNaN(fx) || isNaN(fy)) return
                    windowMenu.openFocused(fx * v.modelData.width, fy * v.modelData.height)
                }
            }

            // Google calendar overlay, from the dashboard's calendar cards
            CalendarApp.CalendarOverlay {
                id: calendarWindow
                screen: v.modelData
                onVisibleChanged: if (visible) { surfaceWindow.close(); if (hubWindow.visible) hubWindow.closeAll() }
            }
            Connections {
                target: Lib.Shell
                function onCalendarRequested() { if (v.focused) calendarWindow.open() }
            }

            Connections {
                target: shellRoot
                function onShortcut(name) {
                    if (!v.focused) return
                    if (name === "surfaceToggle") v.toggleSurface()
                    else if (name === "calendarToggle") calendarWindow.toggle()
                }
            }

            SystemHub.HubWindow {
                id: hubWindow
                screen: v.modelData
                visible: false
                toggleHole: v.clockHole
            }

            // Display picker, laptop panel only so it does not appear twice
            Loader {
                id: monitorPromptLoader
                active: v.modelData && v.modelData.name === Lib.MonitorService.promptOutput
                sourceComponent: Lib.MonitorPrompt {
                    theme: screenTheme
                    screen: v.modelData
                    onMoreOptionsRequested: {
                        hubWindow.showMonitors()
                        hubWindow.visible = true
                    }
                }
            }

            Connections {
                target: Lib.MonitorService
                function onGuestConnected(mon) {
                    if (monitorPromptLoader.item) monitorPromptLoader.item.open(mon)
                }
                function onKnownConnected(mon) {
                    if (monitorPromptLoader.item) monitorPromptLoader.item.notify(mon)
                }
                function onPairConnected(mons) {
                    if (monitorPromptLoader.item) monitorPromptLoader.item.openPair(mons)
                }
                // Unplugged while the card was still up
                function onMonitorGone(name) {
                    var item = monitorPromptLoader.item
                    if (!item || item.phase === "confirm") return
                    if (item.mon && item.mon.name === name) item.close()
                    else if (item.pair && item.pairMons.some(function (m) { return m.name === name })) item.close()
                }
            }

            Lib.BrightnessOSD {
                theme: screenTheme
                screen: v.modelData
            }
            Lib.VolumeOSD {
                theme: screenTheme
                screen: v.modelData
            }
            Lib.ThemeOSD {
                theme: screenTheme
                screen: v.modelData
            }

            Dock.Drawer {
                id: appDrawer
                screen: v.modelData
                isDarkMode: screenTheme.isDarkMode
                launcherHole: v.launcherHole
            }

            Dock.WideDrawer {
                id: wideDrawer
                screen: v.modelData
                theme: screenTheme
                launcherHole: v.launcherHole
            }

            function toggleHub() {
                if (hubWindow.visible) {
                    // Route through closeAll() so the exit animation plays before hiding
                    hubWindow.closeAll()
                } else {
                    // HubWindow.onVisibleChanged grabs keyboard focus on its inner
                    // Item; PanelWindow itself has no forceActiveFocus().
                    hubWindow.visible = true
                }
            }

            Connections {
                target: shellRoot
                function onShortcut(name) { if (name === "hubToggle" && v.focused) v.toggleHub() }
            }

            // rofi is the launcher in top style, so this only binds for the taskbar
            Connections {
                target: shellRoot
                function onShortcut(name) {
                    if (name !== "drawerToggle" || !v.focused) return
                    if (v.topStyle) Quickshell.execDetached(["bash", "-c",
                        "pkill -x rofi || ~/.config/rofi/launcher.sh"])
                    else wideDrawer.toggle()
                }
            }
        }
    }
}
