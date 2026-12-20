import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import "../lib" as Lib

Item {
    id: root
    property QtObject theme: null
    property string profileImagePath: ""
    signal wallpaperRequested()
    signal paletteRequested()
    signal toastRequested(string msg)
    implicitHeight: flickable.contentHeight + 4

    // same check as ThemeEngine.wp, the pickers below grey out while it's on
    readonly property bool wpControl: Lib.Configuration.useWallpaperColors && Lib.PaletteService.ready

    function hex6(c){var s=String(c);return s.length===9 ? "#"+s.slice(3) : s}
    function _h2(v){var n=Math.round(Math.max(0,Math.min(1,v))*255);return (n<16?'0':'')+n.toString(16)}
    function flatHex(fg,bg){
        var a=fg.a
        return "#"+_h2(fg.r*a+bg.r*(1-a))+_h2(fg.g*a+bg.g*(1-a))+_h2(fg.b*a+bg.b*(1-a))
    }

    Flickable {
        id: flickable
        anchors.fill: parent
        contentHeight: grid.implicitHeight
        contentWidth: width
        clip: true
        flickDeceleration: 160; maximumFlickVelocity: 1800; boundsBehavior: Flickable.StopAtBounds
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: (ev) => {
                var base=wAnim.running?wAnim.to:flickable.contentY
                var step=Math.abs(ev.angleDelta.y)*1.1+24
                var newY=Math.max(0,Math.min(base+(ev.angleDelta.y>0?-step:(ev.angleDelta.y<0?step:0)),Math.max(0,flickable.contentHeight-flickable.height)))
                wAnim.to=newY; wAnim.restart(); ev.accepted=true
            }
        }
        NumberAnimation { id: wAnim; target: flickable; property: "contentY"; duration: 520; easing.type: Easing.OutExpo }

        GridLayout {
            id: grid
            width: flickable.width
            columns: 2
            columnSpacing: 8
            rowSpacing: 8

            // 1. APPEARANCE (and wallpaper colors)
            SCard {
                label: "Appearance"
                Layout.columnSpan: 2; Layout.fillWidth: true

                RowLayout {
                    Layout.fillWidth: true; spacing: 10
                    SLabel { text: "Theme"; help: "Switch between the dark and light theme." }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        width: 84; height: 28; radius: 7
                        color: root.theme ? root.theme.bgItem : "#2d353b"
                        border.width: 1; border.color: root.theme ? root.theme.outline : "#333"
                        RowLayout {
                            anchors.fill: parent; anchors.margins: 3; spacing: 3
                            Rectangle {
                                Layout.fillWidth: true; Layout.fillHeight: true; radius: 5
                                color: root.theme && root.theme.isDarkMode ? root.theme.accent : "transparent"
                                Behavior on color { ColorAnimation { duration: 180 } }
                                Item {
                                    anchors.centerIn: parent; width: 18; height: 18
                                    Image { id: darkIcon; anchors.fill: parent; source: "../lib/darkmode.svg"; sourceSize: Qt.size(30,30); visible: false }
                                    MultiEffect { anchors.fill: darkIcon; source: darkIcon
                                        brightness: 1.0; colorization: 1.0
                                        colorizationColor: root.theme && root.theme.isDarkMode ? root.theme.textOnAccent : root.theme ? root.theme.textSecondary : "#888"
                                        Behavior on colorizationColor { ColorAnimation { duration: 180 } } }
                                }
                            }
                            Rectangle {
                                Layout.fillWidth: true; Layout.fillHeight: true; radius: 5
                                color: root.theme && !root.theme.isDarkMode ? root.theme.accent : "transparent"
                                Behavior on color { ColorAnimation { duration: 180 } }
                                Item {
                                    anchors.centerIn: parent; width: 18; height: 18
                                    Image { id: lightIcon; anchors.fill: parent; source: "../lib/lightmode.svg"; sourceSize: Qt.size(28,28); visible: false }
                                    MultiEffect { anchors.fill: lightIcon; source: lightIcon
                                        brightness: 1.0; colorization: 1.0
                                        colorizationColor: root.theme && !root.theme.isDarkMode ? root.theme.textOnAccent : root.theme ? root.theme.textSecondary : "#888"
                                        Behavior on colorizationColor { ColorAnimation { duration: 180 } } }
                                }
                            }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (root.theme) root.theme.toggle() }
                    }
                }
                SDivider {}
                // Hidden while the wallpaper sets the colors: it overrides all three
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 6
                    visible: !root.wpControl
                    CPicker {
                        Layout.fillWidth: true; label: "Accent color"; help: "Color of active buttons and hub titles."
                        currentHex: root.theme ? root.flatHex(root.theme.accentTarget, root.theme.bgMainTarget) : "#759b61"
                        onPicked: (hex) => Lib.Configuration.setCustomAccent(!root.theme || root.theme.isDarkMode, hex)
                    }
                    CPicker {
                        Layout.fillWidth: true; label: "Hub background"; help: "Background color of the hub cards."
                        currentHex: root.theme ? root.hex6(root.theme.bgMainTarget) : "#141719"
                        onPicked: (hex) => Lib.Configuration.setCustomBg(!root.theme || root.theme.isDarkMode, hex)
                    }
                    CPicker {
                        Layout.fillWidth: true; label: "Bar accent"; help: "Color of active items in the taskbar."
                        currentHex: String(Lib.Configuration.taskbarAccent)
                        onPicked: (hex) => { Lib.Configuration.taskbarAccent=hex; Lib.Configuration.save() }
                    }
                }
                Text {
                    visible: root.wpControl
                    text: "Colors come from the wallpaper. Turn off \"Colors from wallpaper\" below to pick your own."
                    wrapMode: Text.WordWrap
                    font.family: root.theme ? root.theme.textFont : ""; font.pixelSize: 12
                    color: root.theme ? root.theme.textSecondary : "#888"; opacity: 0.7
                    Layout.fillWidth: true
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    SBtn { label: "Default colors"; help: "Restore the three original colors."
                        visible: !root.wpControl
                        onTriggered: { Lib.Configuration.useCustomAccent=false; Lib.Configuration.useCustomBg=false; Lib.Configuration.taskbarAccent="#759b61"; Lib.Configuration.save() }
                    }
                    Item { Layout.fillWidth: true }
                    SBtn { label: " Wallpaper"; help: "Choose the wallpaper."; accent: true; onTriggered: root.wallpaperRequested() }
                }
                SToggle { label: "Reduce motion"; help: "Shortens the shell's animations."
                    checked: Lib.Configuration.reduceMotion
                    onToggled: (v) => { Lib.Configuration.reduceMotion = v; Lib.Configuration.save() }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    SLabel { text: "Popup style"; help: "Shape of notifications and of the volume and brightness popups." }
                    Item { Layout.fillWidth: true }
                    SBtn { label: "Cassini"; accent: Lib.Configuration.popupStyle !== "rounded"
                        onTriggered: { Lib.Configuration.popupStyle = "cassini"; Lib.Configuration.save() }
                    }
                    SBtn { label: "Rounded"; accent: Lib.Configuration.popupStyle === "rounded"
                        onTriggered: { Lib.Configuration.popupStyle = "rounded"; Lib.Configuration.save() }
                    }
                }
                SDivider {}

                SToggle { label: "Colors from wallpaper"; help: "The hub and the bar take their colors from the wallpaper."
                    checked: Lib.Configuration.useWallpaperColors
                    enabled: Lib.PaletteService.available
                    opacity: Lib.PaletteService.available ? 1 : 0.4
                    onToggled: (v) => { Lib.Configuration.useWallpaperColors = v; Lib.Configuration.save() }
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    Text {
                        Layout.fillWidth: true
                        text: Lib.PaletteService.available
                            ? ""
                            : "Needs matugen: sudo pacman -S matugen"
                        font.family: root.theme ? root.theme.textFont : ""; font.pixelSize: 12
                        color: root.theme ? root.theme.textSecondary : "#888"; opacity: 0.7
                        wrapMode: Text.WordWrap
                    }
                    SBtn { label: "Pick a palette"; help: "Pick one of the palettes generated from the wallpaper."; accent: true; onTriggered: root.paletteRequested() }
                }
            }

            //  2. BAR
            SCard {
                label: "Bar"
                Layout.fillWidth: true; Layout.fillHeight: true

                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    readonly property string mode: Lib.Configuration.taskbarForceDockMode ? "dock"
                        : Lib.Configuration.taskbarForceWorkspaceMode ? "bar" : "auto"
                    function pick(m) {
                        Lib.Configuration.taskbarForceDockMode = m === "dock"
                        Lib.Configuration.taskbarForceWorkspaceMode = m === "bar"
                        Lib.Configuration.save()
                    }
                    SLabel { text: "Style"; help: "Auto: dock when no window is open, bar otherwise. Dock: small floating dock. Bar: full-width bar, always." }
                    SBtn { label: "Auto"; accent: parent.mode === "auto"; onTriggered: parent.pick("auto") }
                    SBtn { label: "Dock"; accent: parent.mode === "dock"; onTriggered: parent.pick("dock") }
                    SBtn { label: "Bar"; accent: parent.mode === "bar"; onTriggered: parent.pick("bar") }
                }
                SToggle { label: "Auto-hide bar"; help: "The bar hides and comes back when the mouse touches the bottom of the screen."; checked: Lib.Configuration.taskbarAutoHide
                    onToggled: (v)=>{Lib.Configuration.taskbarAutoHide=v; Lib.Configuration.save()} }
                SDivider {}
                RowLayout {
                    Layout.fillWidth: true
                    SLabel { text: "Window margin"; help: "Space at the bottom of the screen that windows leave free for the bar." }
                    Item { Layout.fillWidth: true }
                    Text { text: Lib.Configuration.taskbarExclusiveZone+" px"
                        font.family: root.theme ? root.theme.textFont : ""; font.pixelSize: 15
                        color: root.theme ? root.theme.textSecondary : "#888" }
                }
                SSlider { from: 30; to: 80; value: Lib.Configuration.taskbarExclusiveZone
                    onMoved: (v)=>{Lib.Configuration.taskbarExclusiveZone=v; Lib.Configuration.save()} }
                SDivider {}
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    SLabel { text: "Position"; help: "Taskbar at the bottom, or a thin bar at the top (with a different hub layout)." }
                    Item { Layout.fillWidth: true }
                    SBtn { label: "Bottom"; accent: Lib.Configuration.barStyle !== "top"
                        onTriggered: { Lib.Configuration.barStyle = "task"; Lib.Configuration.save() }
                    }
                    SBtn { label: "Top"; accent: Lib.Configuration.barStyle === "top"
                        onTriggered: { Lib.Configuration.barStyle = "top"; Lib.Configuration.save() }
                    }
                }
                SDivider {}
                SToggle { label: "Custom background"; help: "Use the color below instead of the theme's."; checked: Lib.Configuration.taskbarCustomBg
                    onToggled: (v)=>{ Lib.Configuration.taskbarCustomBg=v; Lib.Configuration.save() }
                }
                CPicker { label: "Bar background"; help: "Background color used when the custom one is on."
                    currentHex: String(Lib.Configuration.taskbarCustomBgColor)
                    onPicked: (hex)=>{ Lib.Configuration.taskbarCustomBgColor=hex; Lib.Configuration.save() }
                }
            }

            //  2b. SCREEN BORDERS
            SCard {
                label: "Screen borders"
                Layout.fillWidth: true; Layout.fillHeight: true

                SToggle { label: "Frame around screen"; help: "Thin colored frame along the top and sides of the screen."; checked: Lib.Configuration.bordersEnabled
                    onToggled: (v)=>{
                        Lib.Configuration.bordersEnabled=v; Lib.Configuration.save()
                        if (v) root.toastRequested("adjust gaps_out in your hypr config")
                    }
                }
                SToggle { label: "Even with windows"; help: "By default, the frame only shows on an empty desktop."; checked: Lib.Configuration.bordersForceVisible
                    onToggled: (v)=>{ Lib.Configuration.bordersForceVisible=v; Lib.Configuration.save()
                        if (v) root.toastRequested("adjust gaps_out in your hypr config") } }
                SDivider {}
                RowLayout {
                    Layout.fillWidth: true
                    SLabel { text: "Thickness"; help: "Width of the frame, in pixels." }
                    Item { Layout.fillWidth: true }
                    Text { text: Lib.Configuration.borderThickness+" px"
                        font.family: root.theme ? root.theme.textFont : ""; font.pixelSize: 15
                        color: root.theme ? root.theme.textSecondary : "#888" }
                }
                SSlider { from: 1; to: 20; value: Lib.Configuration.borderThickness
                    onMoved: (v)=>{ Lib.Configuration.borderThickness=v; Lib.Configuration.save() } }
                SDivider {}
                SToggle { label: "Custom color"; help: "Use the color below instead of the theme's."; checked: Lib.Configuration.borderUseCustomColor
                    onToggled: (v)=>{Lib.Configuration.borderUseCustomColor=v; Lib.Configuration.save()} }
                CPicker { label: "Frame color"; help: "Frame color used when the custom one is on."
                    currentHex: String(Lib.Configuration.borderFrameColor)
                    onPicked: (hex)=>{Lib.Configuration.borderFrameColor=hex; Lib.Configuration.save()}
                }
            }

            //  3. DISPLAY AND IDLE
            SCard {
                label: "Display and idle"
                Layout.fillWidth: true; Layout.fillHeight: true

                SLabel { text: "Refresh rate"; help: "Outside eco mode. 180 Hz is smoother, 60 Hz draws about 1.5 W less." }
                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    Repeater {
                        model: Lib.Setup.rates
                        SBtn { label: modelData + " Hz"; accent: Lib.Configuration.acRefreshHz === modelData
                            onTriggered: { Lib.Configuration.acRefreshHz = modelData; Lib.Configuration.save() } }
                    }
                    Item { Layout.fillWidth: true }
                }
                SToggle { label: "Variable refresh (VRR)"; help: "The screen matches its refresh rate to games and videos that ask for it, to avoid stutter."; checked: Lib.Configuration.vrrOnDemand
                    onToggled: (v) => { Lib.Configuration.vrrOnDemand = v; Lib.Configuration.save() } }
                SDivider {}
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    SLabel { text: "Dim after"; help: "Idle minutes before the screen drops to 10%. 0 = never." }
                    SStepper { min: 0; max: 60; value: Lib.Configuration.idleDimMin
                        onStepped: (v) => { Lib.Configuration.idleDimMin = v; Lib.Configuration.save() } }
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    SLabel { text: "Lock after"; help: "Idle minutes before locking. 0 = never." }
                    SStepper { min: 0; max: 60; value: Lib.Configuration.idleLockMin
                        onStepped: (v) => { Lib.Configuration.idleLockMin = v; Lib.Configuration.save() } }
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    SLabel { text: "Screen off after"; help: "Idle minutes before turning the screen off. 0 = never." }
                    SStepper { min: 0; max: 60; value: Lib.Configuration.idleOffMin
                        onStepped: (v) => { Lib.Configuration.idleOffMin = v; Lib.Configuration.save() } }
                }
            }

            //  4. ECO MODE
            SCard {
                label: "Eco mode"
                Layout.fillWidth: true; Layout.fillHeight: true

                SLabel { text: "Refresh rate"; help: "Refresh rate used in eco mode. Applies the next time it is turned on." }
                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    Repeater {
                        model: Lib.Setup.rates
                        SBtn { label: modelData + " Hz"; accent: Lib.Configuration.ecoRefreshHz === modelData
                            onTriggered: { Lib.Configuration.ecoRefreshHz = modelData; Lib.Configuration.save() } }
                    }
                    Item { Layout.fillWidth: true }
                }
                RowLayout {
                    Layout.fillWidth: true
                    SLabel { text: "Max brightness"; help: "Anything brighter is dimmed down. Restored when eco mode ends." }
                    Item { Layout.fillWidth: true }
                    Text { text: Lib.Configuration.ecoBrightness + " %"
                        font.family: root.theme ? root.theme.textFont : ""; font.pixelSize: 13
                        color: root.theme ? root.theme.textSecondary : "#888" }
                }
                SSlider { from: 10; to: 100; value: Lib.Configuration.ecoBrightness
                    onMoved: (v) => { Lib.Configuration.ecoBrightness = v; Lib.Configuration.save() } }
                SToggle { label: "Keyboard and lightbar off"; help: "The lightbar follows the keyboard and turns off with it."; checked: Lib.Configuration.ecoKbdOff
                    onToggled: (v) => { Lib.Configuration.ecoKbdOff = v; Lib.Configuration.save() } }
                SToggle { label: "CPU power saver"; help: "Switches the power profile to \"Saver\": less power, less heat."; checked: Lib.Configuration.ecoPowerSaver
                    onToggled: (v) => { Lib.Configuration.ecoPowerSaver = v; Lib.Configuration.save() } }
                SToggle { label: "Panel power saving (ABM)"; help: "Lowers the backlight and makes up for it with contrast. Colors are a bit less accurate. Needs z13/install-panel-power.sh once."; checked: Lib.Configuration.ecoAbm
                    onToggled: (v) => { Lib.Configuration.ecoAbm = v; Lib.Configuration.save() } }
                SToggle { label: "Exit eco mode on AC"; help: "Plugging in the charger turns eco mode off and restores everything."; checked: Lib.Configuration.ecoOffOnAc
                    onToggled: (v) => { Lib.Configuration.ecoOffOnAc = v; Lib.Configuration.save() } }
            }

            //  5. Z13
            SCard {
                label: "Z13"
                Layout.fillWidth: true; Layout.fillHeight: true

                SToggle { label: "Lightbar"; help: "On: the light window on the back takes the keyboard's brightness and color. Off: dark."; checked: Lib.Configuration.lightbarFollow
                    onToggled: (v) => { Lib.Configuration.lightbarFollow = v; Lib.Configuration.save() } }
                SToggle { label: "Touchscreen gestures"; help: "From an edge: bottom = on-screen keyboard, right = hub, top = Z13 panel, left = back (as in a browser). 3 and 4 fingers: workspaces."; checked: Lib.Configuration.touchGestures
                    onToggled: (v) => { Lib.Configuration.touchGestures = v; Lib.Configuration.save() } }
            }

            //  5b. ON-SCREEN KEYBOARD (kyo-osk reads its own file and applies it within 2 s)
            SCard {
                id: oskCard
                label: "Keyboard"
                Layout.fillWidth: true; Layout.fillHeight: true

                property bool split: false
                property bool numberRow: false
                property string size: "normal"
                property bool sound: true

                function load() {
                    var t = oskFile.text()
                    var s = { split: false, number_row: false, size: "normal", sound: true }
                    t.split("\n").forEach(function(line) {
                        var i = line.indexOf("=")
                        if (i < 0) return
                        var k = line.slice(0, i).trim(), v = line.slice(i + 1).trim()
                        if (k === "split" || k === "number_row" || k === "sound") s[k] = v === "true"
                        else if (k === "size" && ["small", "normal", "large"].indexOf(v) >= 0) s.size = v
                    })
                    split = s.split; numberRow = s.number_row; size = s.size; sound = s.sound
                }
                function save() {
                    oskFile.setText("split = " + split + "\nnumber_row = " + numberRow + "\nsize = " + size + "\nsound = " + sound + "\n")
                }

                FileView {
                    id: oskFile
                    path: Quickshell.env("HOME") + "/.config/kyo-osk/settings"
                    watchChanges: true
                    printErrors: false
                    onLoaded: oskCard.load()
                    onFileChanged: reload()
                }

                SToggle { label: "Split in landscape"; help: "Two halves, one per thumb, when the screen is in landscape. Off: one full-width keyboard."; checked: oskCard.split
                    onToggled: (v) => { oskCard.split = v; oskCard.save() } }
                SToggle { label: "Key sound"; help: "A short, quiet click on every key press."; checked: oskCard.sound
                    onToggled: (v) => { oskCard.sound = v; oskCard.save() } }
                SToggle { label: "Number row"; help: "Digits above the letters, without going to the ?123 page."; checked: oskCard.numberRow
                    onToggled: (v) => { oskCard.numberRow = v; oskCard.save() } }
                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    SLabel { text: "Height"; help: "Height of the on-screen keyboard." }
                    Item { Layout.fillWidth: true }
                    SBtn { label: "Small"; accent: oskCard.size === "small"; onTriggered: { oskCard.size = "small"; oskCard.save() } }
                    SBtn { label: "Normal"; accent: oskCard.size === "normal"; onTriggered: { oskCard.size = "normal"; oskCard.save() } }
                    SBtn { label: "Large"; accent: oskCard.size === "large"; onTriggered: { oskCard.size = "large"; oskCard.save() } }
                }
            }


            //  6. POWER MENU
            SCard {
                label: "Power menu"
                Layout.fillWidth: true; Layout.fillHeight: true

                SLabel { text: "Style"; help: "Look of the menu opened with Mod+Shift+Q." }
                // Segmented switch: Living Things & Cassini
                Rectangle {
                    Layout.fillWidth: true; height: 34; radius: 8
                    color: root.theme ? root.theme.bgItem : "#2d353b"
                    border.width: 1; border.color: root.theme ? root.theme.outline : "#333"
                    RowLayout {
                        anchors.fill: parent; anchors.margins: 3; spacing: 3
                        Repeater {
                            model: [ { id: "life", label: "Living Things" }, { id: "cassini", label: "Cassini" } ]
                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool active: Lib.Configuration.powerMenuStyle === modelData.id
                                Layout.fillWidth: true; Layout.fillHeight: true; radius: 6
                                color: active ? (root.theme ? root.theme.accent : "#759b61") : "transparent"
                                Behavior on color { ColorAnimation { duration: 180 } }
                                Text {
                                    anchors.centerIn: parent; text: modelData.label
                                    font.family: root.theme ? root.theme.textFont : ""; font.pixelSize: 14
                                    font.weight: active ? 600 : 400
                                    color: active ? (root.theme ? root.theme.textOnAccent : "#232a2e")
                                                  : (root.theme ? root.theme.textSecondary : "#888")
                                    Behavior on color { ColorAnimation { duration: 180 } }
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: Lib.Configuration.setPowerMenuStyle(modelData.id)
                                }
                            }
                        }
                    }
                }
                SDivider {}

                // Accent for the *selected* skin, saved separately per theme.
                // Living Things tunes its `accent`; Cassini tunes its `selBg`.
                CPicker {
                    readonly property bool _cassini: Lib.Configuration.powerMenuStyle === "cassini"
                    readonly property bool _dark: !!(root.theme && root.theme.isDarkMode)
                    label: "Accent " + (_cassini ? "Cassini" : "Living") + ", " + (_dark ? "dark" : "light") + " theme"
                    currentHex: root.hex6(_cassini
                        ? (_dark ? Lib.Configuration.powerMenuCassiniDark : Lib.Configuration.powerMenuCassiniLight)
                        : (_dark ? Lib.Configuration.powerMenuLifeDark    : Lib.Configuration.powerMenuLifeLight))
                    onPicked: (hex) => Lib.Configuration.setPowerMenuColor(
                        Lib.Configuration.powerMenuStyle, _dark, hex)
                }

                RowLayout {
                    Layout.fillWidth: true
                    Item { Layout.fillWidth: true }
                    SBtn { label: "Default colors"; help: "Restore the menu's original colors."; onTriggered: Lib.Configuration.resetPowerMenuColors() }
                }
            }

            //  7. PROFILE AND CALENDAR
            SCard {
                label: "Profile and calendar"
                Layout.columnSpan: 2; Layout.fillWidth: true

                RowLayout {
                    Layout.fillWidth: true; spacing: 12
                    Rectangle {
                        width: 44; height: 44; radius: 8; clip: true
                        color: root.theme ? root.theme.bgItem : "#2d353b"
                        border.width: 1; border.color: root.theme ? root.theme.outline : "#333"
                        Image {
                            anchors.fill: parent
                            source: root.profileImagePath !== ""
                                ? (root.profileImagePath.startsWith("file://") ? root.profileImagePath : "file://"+root.profileImagePath)
                                : ""
                            fillMode: Image.PreserveAspectCrop; smooth: true; mipmap: true
                        }
                        Text { anchors.centerIn: parent; text: ""; font.family: root.theme ? root.theme.iconFont : ""; font.pixelSize: 20
                            color: root.theme ? root.theme.textSecondary : "#888"; opacity: 0.4
                            visible: root.profileImagePath === "" }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 3
                        Text { id: photoLbl; HoverHandler { onHoveredChanged: root.hover(photoLbl, "Image at the top of the hub. Empty = default photo.", hovered) }
                            text: "Profile picture (path)"; font.family: root.theme ? root.theme.textFont : ""; font.pixelSize: 14
                            color: root.theme ? root.theme.textSecondary : "#888" }
                        Rectangle {
                            Layout.fillWidth: true; height: 30; radius: 7
                            color: root.theme ? root.theme.bgItem : "#2d353b"
                            border.width: 1; border.color: pfpIn.activeFocus ? (root.theme ? root.theme.accent : "#759b61") : (root.theme ? root.theme.outline : "#333")
                            Behavior on border.color { ColorAnimation { duration: 150 } }
                            Text {
                                anchors { fill: parent; margins: 7 }
                                verticalAlignment: Text.AlignVCenter
                                text: "/path/to/photo.jpg"; font.family: root.theme ? root.theme.textFont : ""; font.pixelSize: 14
                                color: root.theme ? root.theme.textSecondary : "#888"; opacity: 0.45
                                visible: pfpIn.text === ""
                            }
                            TextInput {
                                id: pfpIn
                                anchors { fill: parent; margins: 7 }
                                verticalAlignment: Text.AlignVCenter
                                font.family: root.theme ? root.theme.textFont : ""; font.pixelSize: 14
                                color: root.theme ? root.theme.textPrimary : "#dde5df"; clip: true; selectByMouse: true
                                selectionColor: root.theme ? Qt.rgba(root.theme.accent.r,root.theme.accent.g,root.theme.accent.b,0.35) : "#40759b61"
                                text: Lib.Configuration.profileImageOverride
                                onEditingFinished: { Lib.Configuration.profileImageOverride=text; Lib.Configuration.save() }
                            }
                        }
                    }
                    ColumnLayout {
                        spacing: 4
                        Text { id: evLbl; HoverHandler { onHoveredChanged: root.hover(evLbl, "Number of upcoming events shown in the hub.", hovered) }
                            text: "Events shown"; font.family: root.theme ? root.theme.textFont : ""; font.pixelSize: 14
                            color: root.theme ? root.theme.textSecondary : "#888"; Layout.alignment: Qt.AlignHCenter }
                        SStepper { min: 1; max: 10; value: Lib.Configuration.maxEvents
                            onStepped: (v)=>{ Lib.Configuration.maxEvents=v; Lib.Configuration.save() }
                        }
                    }
                }
            }

            Item { Layout.preferredHeight: 4; Layout.columnSpan: 2 }
        }
    }

    // Help tooltip: a single instance, placed below (or above) the hovered row
    function hover(item, text, on) {
        if (on && text) { helpTip.pending = item; helpTip.pendingText = text; tipTimer.restart() }
        else if (helpTip.pending === item || helpTip.target === item) {
            tipTimer.stop(); helpTip.pending = null; helpTip.shown = false
        }
    }
    Timer {
        id: tipTimer; interval: 500
        onTriggered: {
            var it = helpTip.pending
            if (!it) return
            helpTip.text = helpTip.pendingText
            helpTip.target = it
            var below = it.mapToItem(root, 0, it.height + 4)
            var y = below.y
            if (y + helpTip.height > root.height - 4) y = it.mapToItem(root, 0, 0).y - helpTip.height - 4
            helpTip.x = Math.max(4, Math.min(below.x, root.width - helpTip.width - 4))
            helpTip.y = Math.max(4, y)
            helpTip.shown = true
        }
    }
    Connections { target: flickable; function onContentYChanged() { helpTip.shown = false } }

    Rectangle {
        id: helpTip
        property Item pending: null
        property string pendingText: ""
        property Item target: null
        property string text: ""
        property bool shown: false
        z: 100
        opacity: shown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 120 } }
        width: tipText.width + 20; height: tipText.implicitHeight + 14
        radius: 8
        color: root.theme ? root.theme.bgItem : "#2d353b"
        border.width: 1; border.color: root.theme ? root.theme.outline : "#333"
        Text { id: tipMeasure; visible: false; text: helpTip.text; font: tipText.font }
        Text {
            id: tipText
            x: 10; y: 7
            width: Math.min(260, tipMeasure.implicitWidth + 1)
            text: helpTip.text; wrapMode: Text.WordWrap
            font.family: root.theme ? root.theme.textFont : ""; font.pixelSize: 12
            color: root.theme ? root.theme.textPrimary : "#dde5df"
        }
    }

    //  COMPONENT LIBRARY 

    component SCard: Rectangle {
        id: sc
        default property alias items: scCol.data
        property string label: ""
        Layout.fillWidth: true
        color: root.theme ? root.theme.bgCard : "#1e2326"
        radius: root.theme ? root.theme.radiusOuter : 12
        border.width: 1
        border.color: scHov.hovered
            ? Qt.rgba(root.theme ? root.theme.accent.r : 0.46, root.theme ? root.theme.accent.g : 0.61, root.theme ? root.theme.accent.b : 0.38, 0.45)
            : (root.theme ? root.theme.outline : "#333")
        implicitHeight: scCol.implicitHeight + 20
        Behavior on color { ColorAnimation { duration: 200 } }
        Behavior on border.color { ColorAnimation { duration: 200 } }
        HoverHandler { id: scHov }

        ColumnLayout {
            id: scCol
            anchors { fill: parent; margins: 10 }
            spacing: 8
            Text {
                text: sc.label
                font.family: root.theme ? root.theme.textFont : ""; font.pixelSize: 16; font.weight: 600
                color: root.theme ? root.theme.accent : "#9da9a0"
                opacity: 0.8
                Layout.bottomMargin: 2
            }
        }
    }

    component SLabel: Text {
        id: slb; property string help: ""
        HoverHandler { enabled: slb.help !== ""; onHoveredChanged: root.hover(slb, slb.help, hovered) }
        font.family: root.theme ? root.theme.textFont : ""; font.pixelSize: 14
        color: root.theme ? root.theme.textPrimary : "#dde5df"; Layout.fillWidth: true
    }

    component SDivider: Rectangle {
        Layout.fillWidth: true; height: 1
        color: root.theme ? root.theme.outline : "#333"; opacity: 0.5
    }

    // Toggle row 
    component SToggle: Item {
        id: tog; property string label: ""; property bool checked: false; property string help: ""
        signal toggled(bool v)
        Layout.fillWidth: true
        implicitHeight: togRow.implicitHeight + 10

        Rectangle {
            anchors { fill: parent; leftMargin: -4; rightMargin: -4 }
            radius: 8
            color: togHov.hovered
                ? (root.theme ? Qt.rgba(root.theme.accent.r, root.theme.accent.g, root.theme.accent.b, 0.08) : "#1e2326")
                : "transparent"
            Behavior on color { ColorAnimation { duration: 150 } }
        }
        HoverHandler { id: togHov; cursorShape: Qt.PointingHandCursor
            onHoveredChanged: root.hover(tog, tog.help, hovered) }

        RowLayout {
            id: togRow
            anchors { fill: parent; topMargin: 5; bottomMargin: 5 }
            spacing: 8
            Text {
                text: tog.label; font.family: root.theme ? root.theme.textFont : ""; font.pixelSize: 15
                color: root.theme ? root.theme.textPrimary : "#dde5df"; Layout.fillWidth: true
            }
            Item { Layout.fillWidth: true }
            Rectangle {
                width: 42; height: 24; radius: 12
                color: tog.checked ? (root.theme ? root.theme.accent : "#759b61") : (root.theme ? root.theme.subtleFill : "#2d353b")
                Behavior on color { ColorAnimation { duration: 200 } }
                border.width: 1; border.color: root.theme ? root.theme.outline : "#333"
                Rectangle {
                    x: tog.checked ? parent.width-width-3 : 3; y: 3; width: 18; height: 18; radius: 9; color: "white"
                    Behavior on x { Lib.SpringSmooth { epsilon: 0.25 } }
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: tog.toggled(!tog.checked) }
            }
        }
    }

    component SField: ColumnLayout {
        id: sf; property string label: ""; property alias text: sfIn.text; property bool isPassword: false
        Layout.fillWidth: true; spacing: 3
        Text { text: sf.label; font.family: root.theme ? root.theme.textFont : ""; font.pixelSize: 13
            color: root.theme ? root.theme.textSecondary : "#888" }
        Rectangle {
            Layout.fillWidth: true; height: 30; radius: 7
            color: sfIn.activeFocus
                ? (root.theme ? Qt.rgba(root.theme.accent.r, root.theme.accent.g, root.theme.accent.b, 0.07) : "#2d353b")
                : sfHov.hovered ? (root.theme ? root.theme.bgItemHover : "#374145")
                : (root.theme ? root.theme.bgItem : "#2d353b")
            Behavior on color { ColorAnimation { duration: 150 } }
            border.width: 1; border.color: sfIn.activeFocus ? (root.theme ? root.theme.accent : "#759b61")
                : sfHov.hovered ? Qt.rgba(root.theme ? root.theme.accent.r : 0.46, root.theme ? root.theme.accent.g : 0.61, root.theme ? root.theme.accent.b : 0.38, 0.35)
                : (root.theme ? root.theme.outline : "#333")
            Behavior on border.color { ColorAnimation { duration: 150 } }
            HoverHandler { id: sfHov }
            TextInput {
                id: sfIn
                anchors { fill: parent; margins: 7 }
                verticalAlignment: Text.AlignVCenter
                font.family: root.theme ? root.theme.textFont : ""; font.pixelSize: 13
                color: root.theme ? root.theme.textPrimary : "#dde5df"; clip: true; selectByMouse: true
                echoMode: sf.isPassword ? TextInput.Password : TextInput.Normal
                selectionColor: root.theme ? Qt.rgba(root.theme.accent.r,root.theme.accent.g,root.theme.accent.b,0.35) : "#40759b61"
            }
        }
    }

    component SStepper: RowLayout {
        id: stp; property int value: 1; property int min: 1; property int max: 10
        signal stepped(int v)
        spacing: 4
        Rectangle {
            width: 26; height: 26; radius: 7
            color: dH.hovered ? (root.theme ? root.theme.subtleFillHover : "#374145") : (root.theme ? root.theme.subtleFill : "#2d353b")
            Behavior on color { ColorAnimation { duration: 120 } }
            border.width: 1; border.color: root.theme ? root.theme.outline : "#333"
            Text { anchors.centerIn: parent; text: "−"; font.pixelSize: 15; color: root.theme ? root.theme.textPrimary : "#dde5df" }
            HoverHandler { id: dH; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: { if(stp.value>stp.min){stp.value--;stp.stepped(stp.value)} } }
        }
        Text { text: stp.value; font.family: root.theme ? root.theme.textFont : ""; font.pixelSize: 14; font.weight: 600
            color: root.theme ? root.theme.textPrimary : "#dde5df"; width: 22; horizontalAlignment: Text.AlignHCenter }
        Rectangle {
            width: 26; height: 26; radius: 7
            color: iH.hovered ? (root.theme ? root.theme.subtleFillHover : "#374145") : (root.theme ? root.theme.subtleFill : "#2d353b")
            Behavior on color { ColorAnimation { duration: 120 } }
            border.width: 1; border.color: root.theme ? root.theme.outline : "#333"
            Text { anchors.centerIn: parent; text: "+"; font.pixelSize: 15; color: root.theme ? root.theme.textPrimary : "#dde5df" }
            HoverHandler { id: iH; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: { if(stp.value<stp.max){stp.value++;stp.stepped(stp.value)} } }
        }
    }

    component SSlider: Item {
        id: ssl; property int from: 1; property int to: 20; property int value: 7
        signal moved(int v)
        height: 28; Layout.fillWidth: true
        HoverHandler { id: slHov }
        Rectangle {
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
            height: slHov.hovered ? 7 : 5; radius: 3
            color: root.theme ? root.theme.bgItem : "#2d353b"; border.width: 1; border.color: root.theme ? root.theme.outline : "#333"
            Behavior on height { Lib.SpringSmooth { epsilon: 0.25 } }
            Rectangle {
                width: (ssl.value-ssl.from)/Math.max(1,ssl.to-ssl.from)*parent.width
                height: parent.height; radius: parent.radius
                color: root.theme ? root.theme.accent : "#759b61"
                Behavior on color { ColorAnimation { duration: 200 } }
            }
        }
        Rectangle {
            x: (ssl.value-ssl.from)/Math.max(1,ssl.to-ssl.from)*(ssl.width-width)
            anchors.verticalCenter: parent.verticalCenter
            width: 18; height: 18; radius: 9; color: "white"
            border.width: 2
            border.color: sDrag.pressed ? (root.theme ? root.theme.accent : "#759b61")
                        : slHov.hovered ? Qt.rgba(root.theme ? root.theme.accent.r : 0.46, root.theme ? root.theme.accent.g : 0.61, root.theme ? root.theme.accent.b : 0.38, 0.6)
                        : Qt.rgba(0,0,0,0.25)
            scale: sDrag.pressed ? 1.18 : (slHov.hovered ? 1.09 : 1.0)
            Behavior on scale { Lib.SpringSnappy {} }
            Behavior on border.color { ColorAnimation { duration: 150 } }
        }
        MouseArea {
            id: sDrag; anchors.fill: parent; anchors.margins: -5
            function go(mx) { var f=Math.max(0,Math.min(1,mx/ssl.width)); var v=Math.round(ssl.from+f*(ssl.to-ssl.from)); ssl.value=v; ssl.moved(v) }
            onPressed: (m)=>go(m.x); onPositionChanged: (m)=>go(m.x)
        }
    }

    component SBtn: Item {
        id: sb; property string label: ""; property bool accent: false; property string help: ""
        signal triggered()
        implicitWidth: bTxt.implicitWidth+22; implicitHeight: 30
        scale: bMa.containsPress ? 0.91 : (bMa.containsMouse ? 1.04 : 1.0)
        Behavior on scale { Lib.SpringSnappy {} }
        Rectangle {
            anchors.fill: parent; radius: 8
            color: sb.accent
                ? (bMa.containsPress ? Qt.darker(root.theme ? root.theme.accent : "#759b61", 1.08)
                    : bMa.containsMouse ? Qt.lighter(root.theme ? root.theme.accent : "#759b61", 1.14)
                    : (root.theme ? root.theme.accent : "#759b61"))
                : (bMa.containsPress ? (root.theme ? root.theme.bgItem : "#2d353b")
                    : bMa.containsMouse ? (root.theme ? root.theme.subtleFillHover : "#374145")
                    : (root.theme ? root.theme.subtleFill : "#2d353b"))
            Behavior on color { ColorAnimation { duration: 100 } }
            border.width: 1
            border.color: sb.accent
                ? Qt.rgba(1,1,1, bMa.containsMouse ? 0.18 : 0.0)
                : (root.theme ? root.theme.outline : "#333")
            Behavior on border.color { ColorAnimation { duration: 120 } }
            Text { id: bTxt; anchors.centerIn: parent; text: sb.label
                font.family: root.theme ? root.theme.textFont : ""; font.pixelSize: 14
                color: sb.accent ? (root.theme ? root.theme.textOnAccent : "#232a2e") : (root.theme ? root.theme.textPrimary : "#dde5df") }
        }
        MouseArea { id: bMa; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; hoverEnabled: true; onClicked: sb.triggered()
            onContainsMouseChanged: root.hover(sb, sb.help, containsMouse) }
    }

    // the picker lives in lib/ now so the palette panel can use it too
    component CPicker: Lib.ColorPicker {
        id: cpk; theme: root.theme; property string help: ""
        HoverHandler { onHoveredChanged: root.hover(cpk, cpk.help, hovered) }
    }
}
