import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../lib" as Lib
import "MonthGrid.js" as G

// Google calendar above every window: month on the left, the selected day on
// the right, add / edit / delete. Data only through utils/calendar_helper.py
// (local copy kept in sync with Google by vdirsyncer). Close: Esc, a click on
// the dimmed backdrop, or the ✕.
PanelWindow {
    id: win
    color: "transparent"
    visible: false
    anchors { top: true; bottom: true; left: true; right: true }
    aboveWindows: true
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "kyo-calendar"
    focusable: visible
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // ---- Opening and closing ----

    property real shown: 0
    readonly property bool closing: closeAnim.running
    NumberAnimation { id: openAnim; target: win; property: "shown"; to: 1; duration: 220; easing.type: Easing.OutCubic }
    NumberAnimation {
        id: closeAnim; target: win; property: "shown"; to: 0; duration: 180; easing.type: Easing.OutCubic
        onFinished: win.visible = false
    }
    readonly property bool animating: openAnim.running || closeAnim.running

    function open() {
        closeAnim.stop()
        if (!visible) {
            var t = new Date()
            year = t.getFullYear(); month0 = t.getMonth(); selected = G.iso(t)
            mode = "list"; current = null; formError = ""
        }
        visible = true
        openAnim.start()
    }
    function close() {
        if (!visible) return
        hideOsk()
        openAnim.stop()
        closeAnim.start()
    }
    function toggle() { visible && !closing ? close() : open() }

    onVisibleChanged: {
        if (visible) {
            sync()
            reloadAll()
            root.forceActiveFocus()
        }
    }

    // ---- Theme ----

    Lib.ThemeEngine { id: theme }
    readonly property color surfaceCol: Lib.PopupStyle.surface(theme)
    readonly property color ink: Lib.PopupStyle.solid(theme, theme.textPrimary)
    readonly property color dim: Lib.PopupStyle.solid(theme, theme.textSecondary)
    readonly property color accent: Lib.PopupStyle.solid(theme, theme.accent)
    readonly property color onAccent: theme.textOnAccent
    readonly property color danger: Lib.PopupStyle.solid(theme, theme.accentRed)
    readonly property color itemCol: theme.bgItem
    readonly property color itemHover: theme.bgItemHover
    readonly property string serif: Lib.PopupStyle.serif
    readonly property string sans: theme.textFont

    // ---- Data ----

    readonly property string helper: Qt.resolvedUrl("../utils/calendar_helper.py").toString().replace(/^file:\/\//, "")

    property int year: 2026
    property int month0: 0
    property string selected: ""
    property var marked: []
    property var events: []
    property var calendars: []
    property var status: ({})
    property real now: Date.now()
    readonly property var writable: calendars.filter(function (c) { return !c.readOnly })
    readonly property var cells: G.cells(year, month0, G.iso(new Date(now)), marked)

    function calendarOf(id) {
        for (var i = 0; i < calendars.length; i++) if (calendars[i].id === id) return calendars[i]
        return null
    }

    function parse(text, fallback) {
        try { var v = JSON.parse(text); return (v && v.error === undefined) ? v : fallback } catch (e) { return fallback }
    }
    function monthKey() { return year + "-" + (month0 < 9 ? "0" : "") + (month0 + 1) }

    function reloadAll() { reloadCalendars(); reloadMonth(); reloadDay() }
    function reloadCalendars() { calsProc.running = false; calsProc.running = true }
    function reloadMonth() { daysProc.command = ["python3", helper, "days", monthKey()]; daysProc.running = false; daysProc.running = true }
    function reloadDay() { eventsProc.command = ["python3", helper, "events", selected]; eventsProc.running = false; eventsProc.running = true }
    function sync() { Quickshell.execDetached(["python3", helper, "sync"]) }

    Process {
        id: calsProc
        command: ["python3", win.helper, "calendars"]
        stdout: StdioCollector { onStreamFinished: win.calendars = win.parse(text, win.calendars) }
    }
    Process {
        id: daysProc
        stdout: StdioCollector { onStreamFinished: win.marked = win.parse(text, win.marked) }
    }
    Process {
        id: eventsProc
        stdout: StdioCollector { onStreamFinished: win.events = win.parse(text, []) }
    }

    // A write: JSON form through stdin, then everything is read again
    property bool busy: false
    function write(args, form) {
        busy = true
        formError = ""
        writeProc.command = ["sh", "-c", 'j=$1; shift; printf "%s" "$j" | python3 "$@"', "sh",
                             JSON.stringify(form || {}), helper].concat(args)
        writeProc.running = true
    }
    Process {
        id: writeProc
        stdout: StdioCollector { onStreamFinished: win.writeDone(text) }
    }
    function writeDone(text) {
        busy = false
        var out = null
        try { out = JSON.parse(text) } catch (e) {}
        if (!out || out.error !== undefined) {
            var msg = out && out.error ? String(out.error) : "Couldn't save."
            formError = msg.charAt(0).toUpperCase() + msg.slice(1)
            return
        }
        mode = "list"
        current = null
        hideOsk()
        root.forceActiveFocus()
        reloadMonth()
        reloadDay()
    }

    // Sync state written by the helper (sync.json is replaced atomically, so it
    // is polled while open; a finished sync reloads the data)
    function readStatus() { statusProc.running = false; statusProc.running = true }
    Process {
        id: statusProc
        command: ["python3", win.helper, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                var next = win.parse(text, {})
                var changed = next.lastSuccess !== win.status.lastSuccess
                win.status = next
                win.now = Date.now()
                if (changed && win.visible) { win.reloadCalendars(); win.reloadMonth(); win.reloadDay() }
            }
        }
    }
    Timer {
        interval: 5000; repeat: true; triggeredOnStart: true; running: win.visible
        onTriggered: win.readStatus()
    }
    readonly property string syncText: G.syncLabel(status, now)
    readonly property bool recentConflict: (status.conflicts || 0) > 0 && status.conflictsAt
        && now - Date.parse(status.conflictsAt) < 24 * 3600 * 1000

    // ---- Navigation ----

    property string mode: "list"      // list | detail | form
    property var current: null        // event shown or edited (null = new)
    property string formError: ""

    function selectDay(iso) {
        selected = iso
        var p = iso.split("-")
        if (+p[0] !== year || +p[1] - 1 !== month0) { year = +p[0]; month0 = +p[1] - 1; reloadMonth() }
        mode = "list"
        reloadDay()
    }
    function shiftMonth(delta) {
        var s = G.shift(year, month0, delta)
        year = s.year; month0 = s.month0
        reloadMonth()
    }
    function goToday() { now = Date.now(); selectDay(G.iso(new Date())) }

    function openEvent(ev) {
        current = ev
        formError = ""
        if (ev.readOnly) { mode = "detail"; return }
        form.load(ev)
        mode = "form"
    }
    function newEvent() {
        if (writable.length === 0) return
        current = null
        formError = ""
        form.load(null)
        mode = "form"
    }
    function back() {
        if (mode !== "list") { mode = "list"; current = null; formError = ""; hideOsk(); root.forceActiveFocus() }
        else close()
    }

    // ---- On-screen keyboard (tablet mode) ----

    property bool oskShownByUs: false
    function fieldFocused(focused) {
        if (focused && Lib.TabletMode.tablet && !Lib.TabletMode.oskVisible) {
            Quickshell.execDetached([Lib.TabletMode.osk, "--show"])
            oskShownByUs = true
        }
    }
    function hideOsk() {
        if (oskShownByUs) Quickshell.execDetached([Lib.TabletMode.osk, "--hide"])
        oskShownByUs = false
    }

    // ---- Look ----

    Item {
        id: root
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: win.back()

        // Dimmed backdrop, closes on click
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.45 * win.shown)
            MouseArea { anchors.fill: parent; onPressed: win.close() }
        }

        Rectangle {
            id: shadowSrc
            anchors.fill: card
            radius: card.radius
            color: win.surfaceCol
            visible: false
        }
        MultiEffect {
            anchors.fill: card
            source: shadowSrc
            opacity: card.opacity
            transform: Translate { y: (1 - win.shown) * 20 }
            shadowEnabled: true
            shadowColor: Lib.PopupStyle.shadowColor(theme)
            shadowBlur: Lib.PopupStyle.shadowBlur
            blurMax: Lib.PopupStyle.shadowBlurMax
            shadowVerticalOffset: Lib.PopupStyle.shadowOffset
            autoPaddingEnabled: true
        }

        Rectangle {
            id: card
            width: Math.min(900, win.width * 0.92)
            height: Math.min(600, win.height * 0.92)
            x: (win.width - width) / 2
            // niri already lays this window out above the on-screen keyboard's exclusive zone
            y: Math.max(8, (win.height - height) / 2)
            radius: 9
            color: win.surfaceCol
            border.width: Lib.PopupStyle.hairline(theme)
            border.color: theme.outline
            opacity: win.shown
            transform: Translate { y: (1 - win.shown) * 20 }
            layer.enabled: win.animating
            layer.smooth: true
            // Clicks on the card don't reach the backdrop
            MouseArea { anchors.fill: parent; onPressed: (m) => m.accepted = true }

            // ✕
            IconButton {
                anchors { top: parent.top; right: parent.right; margins: 12 }
                text: "✕"
                onClicked: win.close()
            }

            // ---- Month ----
            Item {
                id: monthPane
                x: 27; y: 22
                width: Math.min(420, card.width * 0.47)
                height: card.height - 44

                Row {
                    id: monthHead
                    width: parent.width
                    height: 48
                    spacing: 4
                    Text {
                        width: parent.width - prev.width - next.width - todayBtn.width - 3 * parent.spacing
                        anchors.verticalCenter: parent.verticalCenter
                        text: G.title(win.year, win.month0)
                        font.family: win.serif
                        font.pixelSize: 29
                        color: win.ink
                        elide: Text.ElideRight
                        renderType: Text.NativeRendering
                    }
                    IconButton { id: prev; anchors.verticalCenter: parent.verticalCenter; text: "‹"; onClicked: win.shiftMonth(-1) }
                    IconButton { id: next; anchors.verticalCenter: parent.verticalCenter; text: "›"; onClicked: win.shiftMonth(1) }
                    PillButton { id: todayBtn; anchors.verticalCenter: parent.verticalCenter; text: "Today"; onClicked: win.goToday() }
                }

                Grid {
                    id: grid
                    anchors { top: monthHead.bottom; topMargin: 12 }
                    columns: 7
                    readonly property real cell: Math.floor(Math.min(monthPane.width / 7, (monthPane.height - 48 - 12 - 30) / 6))
                    Repeater {
                        model: ["M", "T", "W", "T", "F", "S", "S"]
                        Text {
                            required property string modelData
                            width: grid.cell; height: 30
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: modelData
                            font.family: win.sans
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            color: win.dim
                        }
                    }
                    Repeater {
                        model: win.cells
                        Item {
                            id: dayCell
                            required property var modelData
                            readonly property bool isSel: modelData.iso === win.selected
                            width: grid.cell; height: grid.cell
                            Rectangle {
                                anchors.centerIn: parent
                                width: Math.min(parent.width, parent.height) - 6
                                height: width
                                radius: width / 2
                                color: dayCell.modelData.today ? win.accent
                                     : (dayMouse.containsMouse ? win.itemHover : "transparent")
                                border.width: dayCell.isSel && !dayCell.modelData.today ? 2 : 0
                                border.color: win.accent
                            }
                            Text {
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: -2
                                text: dayCell.modelData.day
                                font.family: win.sans
                                font.pixelSize: 16
                                font.weight: dayCell.modelData.today || dayCell.isSel ? Font.Bold : Font.Normal
                                color: dayCell.modelData.today ? win.onAccent : win.ink
                                opacity: dayCell.modelData.inMonth ? 1 : 0.35
                            }
                            Rectangle {
                                visible: dayCell.modelData.marked
                                width: 5; height: 5; radius: 2.5
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: Math.max(6, parent.height * 0.18)
                                color: dayCell.modelData.today ? win.onAccent : win.accent
                                opacity: dayCell.modelData.inMonth ? 1 : 0.4
                            }
                            MouseArea {
                                id: dayMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: win.selectDay(dayCell.modelData.iso)
                            }
                        }
                    }
                }
            }

            Rectangle {
                id: rule
                x: monthPane.x + monthPane.width + 22
                y: 22
                width: 1
                height: card.height - 44
                color: theme.outline
            }

            // ---- Day ----
            Item {
                id: dayPane
                x: rule.x + 23
                y: 22
                width: card.width - x - 27
                height: card.height - 44

                Text {
                    id: dayTitle
                    width: parent.width - 60
                    height: 48
                    verticalAlignment: Text.AlignVCenter
                    text: {
                        var p = win.selected.split("-")
                        if (p.length !== 3) return ""
                        return new Date(+p[0], +p[1] - 1, +p[2]).toLocaleDateString(Qt.locale("en_GB"), "dddd d MMMM")
                    }
                    font.family: win.serif
                    font.pixelSize: 22
                    color: win.ink
                    elide: Text.ElideRight
                    renderType: Text.NativeRendering
                }

                // List of the day
                Item {
                    anchors { top: dayTitle.bottom; topMargin: 8; left: parent.left; right: parent.right; bottom: footer.top }
                    visible: win.mode === "list"

                    ListView {
                        id: list
                        anchors { fill: parent; bottomMargin: 56 }
                        clip: true
                        spacing: 6
                        model: win.events
                        delegate: EventRow {
                            required property var modelData
                            width: list.width
                            ev: modelData
                            cal: win.calendarOf(modelData.calendar)
                            onClicked: win.openEvent(modelData)
                        }
                    }
                    Text {
                        visible: win.events.length === 0
                        anchors { top: parent.top; topMargin: 12 }
                        text: "Nothing planned."
                        font.family: win.serif
                        font.italic: true
                        font.pixelSize: 17
                        color: win.dim
                    }
                    PillButton {
                        anchors { right: parent.right; bottom: parent.bottom }
                        visible: win.writable.length > 0
                        text: "+  New event"
                        primary: true
                        onClicked: win.newEvent()
                    }
                }

                // Read-only event
                EventDetail {
                    anchors { top: dayTitle.bottom; topMargin: 8; left: parent.left; right: parent.right; bottom: footer.top }
                    visible: win.mode === "detail"
                    ev: win.current
                    cal: win.current ? win.calendarOf(win.current.calendar) : null
                    onBack: win.back()
                }

                // Add / edit
                EventForm {
                    id: form
                    anchors { top: dayTitle.bottom; topMargin: 8; left: parent.left; right: parent.right; bottom: footer.top }
                    visible: win.mode === "form"
                    selectedDay: win.selected
                    calendars: win.writable
                    error: win.formError
                    busy: win.busy
                    editing: win.current !== null
                    onFieldFocused: (focused) => win.fieldFocused(focused)
                    onCancel: win.back()
                    onSave: (data) => {
                        var e = G.validateForm(data)
                        if (e) { win.formError = e; return }
                        if (win.current) win.write(["edit", win.current.uid, win.current.calendar], data)
                        else win.write(["add"], data)
                    }
                    onRemove: if (win.current) win.write(["delete", win.current.uid, win.current.calendar], {})
                }

                // Sync state
                Column {
                    id: footer
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    spacing: 2
                    Text {
                        visible: win.recentConflict
                        width: parent.width
                        text: (win.status.conflicts || 0) + " change" + ((win.status.conflicts || 0) > 1 ? "s" : "")
                            + " replaced by Google — copy kept"
                        font.family: win.sans; font.pixelSize: 12
                        color: win.danger
                        wrapMode: Text.WordWrap
                    }
                    Text {
                        width: parent.width
                        text: win.syncText === "Reconnect Google"
                            ? "Reconnect Google: run  ~/z13-niri-dots/z13/install-calendar.sh --reconnect"
                            : win.syncText
                        font.family: win.sans; font.pixelSize: 12
                        color: win.syncText === "Reconnect Google" || win.syncText === "Offline" ? win.danger : win.dim
                        wrapMode: Text.WordWrap
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: win.sync()
                        }
                    }
                }
            }
        }
    }

    // ---- Small pieces ----

    component IconButton: Rectangle {
        id: ib
        property alias text: ibLabel.text
        signal clicked()
        width: 44; height: 44; radius: 22
        color: ibMouse.containsMouse ? win.itemHover : "transparent"
        Text {
            id: ibLabel
            anchors.centerIn: parent
            font.family: win.sans
            font.pixelSize: 20
            color: win.ink
        }
        MouseArea { id: ibMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ib.clicked() }
    }

    component PillButton: Rectangle {
        id: pb
        property alias text: pbLabel.text
        property bool primary: false
        property bool danger: false
        property bool enabled: true
        signal clicked()
        height: 42
        width: pbLabel.implicitWidth + 32
        radius: 21
        opacity: enabled ? 1 : 0.5
        color: primary ? win.accent : (pbMouse.containsMouse ? win.itemHover : win.itemCol)
        Text {
            id: pbLabel
            anchors.centerIn: parent
            font.family: win.sans
            font.pixelSize: 14
            font.weight: Font.DemiBold
            color: pb.primary ? win.onAccent : (pb.danger ? win.danger : win.ink)
        }
        MouseArea {
            id: pbMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: if (pb.enabled) pb.clicked()
        }
    }

    component EventRow: Rectangle {
        id: row
        property var ev
        property var cal
        signal clicked()
        height: Math.max(52, info.implicitHeight + 16)
        radius: 8
        color: rowMouse.containsMouse ? win.itemHover : win.itemCol
        Rectangle {
            x: 8; width: 4; radius: 2
            anchors { top: parent.top; bottom: parent.bottom; margins: 9 }
            color: row.cal && row.cal.color ? row.cal.color : win.accent
        }
        Column {
            id: times
            x: 22
            anchors.verticalCenter: parent.verticalCenter
            width: 52
            Text {
                text: row.ev.allDay ? "All day" : row.ev.start
                font.family: win.sans; font.pixelSize: 13; font.weight: Font.DemiBold
                color: win.ink
            }
            Text {
                visible: !row.ev.allDay
                text: row.ev.end || ""
                font.family: win.sans; font.pixelSize: 12
                color: win.dim
            }
        }
        Column {
            id: info
            anchors { left: times.right; leftMargin: 10; right: lock.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
            Text {
                width: parent.width
                text: row.ev.title || "(no title)"
                font.family: win.sans; font.pixelSize: 15
                color: win.ink
                elide: Text.ElideRight
                maximumLineCount: 2
                wrapMode: Text.Wrap
            }
            Text {
                visible: (row.ev.location || "") !== ""
                width: parent.width
                text: row.ev.location || ""
                font.family: win.sans; font.pixelSize: 12
                color: win.dim
                elide: Text.ElideRight
            }
        }
        Text {
            id: lock
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            text: row.ev.readOnly ? "" : ""   // lock
            font.family: theme.iconFont
            font.pixelSize: 14
            color: win.dim
        }
        MouseArea { id: rowMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: row.clicked() }
    }

    component EventDetail: Item {
        id: det
        property var ev: null
        property var cal: null
        signal back()
        Column {
            width: parent.width
            spacing: 10
            Text {
                width: parent.width
                text: det.ev ? (det.ev.title || "(no title)") : ""
                font.family: win.serif; font.pixelSize: 24
                color: win.ink
                wrapMode: Text.Wrap
            }
            Text {
                text: det.ev ? (det.ev.allDay ? "All day" : det.ev.start + " – " + det.ev.end) : ""
                font.family: win.sans; font.pixelSize: 15
                color: win.ink
            }
            Text {
                visible: det.ev && (det.ev.location || "") !== ""
                width: parent.width
                text: det.ev ? (det.ev.location || "") : ""
                font.family: win.sans; font.pixelSize: 14
                color: win.dim
                wrapMode: Text.Wrap
            }
            Text {
                text: det.cal ? det.cal.name : ""
                font.family: win.sans; font.pixelSize: 13
                color: det.cal && det.cal.color ? det.cal.color : win.dim
            }
            Text {
                width: parent.width
                text: "  " + (det.ev && det.ev.recurring ? "Repeating event — edit it from Google Calendar"
                                    : det.cal && det.cal.readOnly ? "Read-only calendar"
                                    : "Read-only — edit it from Google Calendar")
                font.family: win.sans; font.pixelSize: 13
                color: win.dim
                wrapMode: Text.Wrap
            }
        }
        PillButton { anchors { right: parent.right; bottom: parent.bottom } text: "Back"; onClicked: det.back() }
    }

    component TextBox: Rectangle {
        id: tb
        property alias value: input.text
        property string placeholder: ""
        property alias input: input
        signal accepted()
        height: 44
        radius: 8
        color: win.itemCol
        border.width: input.activeFocus ? 2 : 0
        border.color: win.accent
        TextInput {
            id: input
            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
            verticalAlignment: TextInput.AlignVCenter
            font.family: win.sans
            font.pixelSize: 15
            color: win.ink
            selectionColor: win.accent
            selectedTextColor: win.onAccent
            clip: true
            activeFocusOnTab: true
            selectByMouse: true
            onActiveFocusChanged: form.fieldFocused(activeFocus)
            onAccepted: tb.accepted()
            Keys.onEscapePressed: win.back()
        }
        Text {
            anchors { fill: input }
            verticalAlignment: Text.AlignVCenter
            visible: input.text === "" && !input.activeFocus
            text: tb.placeholder
            font: input.font
            color: win.dim
            opacity: 0.7
        }
    }

    component FieldLabel: Text {
        font.family: win.sans
        font.pixelSize: 11
        font.weight: Font.DemiBold
        font.letterSpacing: 0.6
        color: win.dim
    }

    component EventForm: Item {
        id: ef
        property string selectedDay: ""
        property var calendars: []
        property string error: ""
        property bool busy: false
        property bool editing: false
        property bool allDay: false
        property string calendarId: ""
        signal fieldFocused(bool focused)
        signal save(var data)
        signal cancel()
        signal remove()

        function pad(n) { return (n < 10 ? "0" : "") + n }
        function load(ev) {
            if (ev) {
                title.value = ev.title || ""
                date.value = ef.selectedDay
                ef.allDay = ev.allDay
                start.value = ev.start || "09:00"
                end.value = ev.end || "10:00"
                place.value = ev.location || ""
                ef.calendarId = ev.calendar
            } else {
                var now = new Date()
                var h = ef.selectedDay === G.iso(now) ? Math.min(22, now.getHours() + 1) : 9
                title.value = ""
                date.value = ef.selectedDay
                ef.allDay = false
                start.value = pad(h) + ":00"
                end.value = pad(h + 1) + ":00"
                place.value = ""
                var def = ef.calendars.filter(function (c) { return c.default })[0] || ef.calendars[0]
                ef.calendarId = def ? def.id : ""
            }
            title.input.forceActiveFocus()
        }
        function shiftDate(delta) {
            var p = date.value.split("-")
            if (p.length !== 3) return
            date.value = G.iso(new Date(+p[0], +p[1] - 1, +p[2] + delta))
        }
        function submit() {
            if (ef.busy) return
            var data = { title: title.value, date: date.value.trim(), allDay: ef.allDay,
                         start: start.value.trim(), end: end.value.trim(), location: place.value }
            if (!ef.editing) data.calendar = ef.calendarId
            ef.save(data)
        }

        Flickable {
            anchors { fill: parent; bottomMargin: 54 }
            contentHeight: fields.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: fields
                width: parent.width
                spacing: 6
                FieldLabel { text: "TITLE" }
                TextBox { id: title; width: parent.width; placeholder: "What"; onAccepted: ef.submit() }
                Item { width: 1; height: 4 }
                FieldLabel { text: "DATE" }
                Row {
                    spacing: 6
                    TextBox { id: date; width: 130; placeholder: "YYYY-MM-DD"; onAccepted: ef.submit() }
                    IconButton { text: "‹"; onClicked: ef.shiftDate(-1) }
                    IconButton { text: "›"; onClicked: ef.shiftDate(1) }
                    PillButton {
                        text: "All day"
                        primary: ef.allDay
                        onClicked: ef.allDay = !ef.allDay
                    }
                }
                Item { width: 1; height: 4; visible: !ef.allDay }
                FieldLabel { text: "TIME"; visible: !ef.allDay }
                Row {
                    visible: !ef.allDay
                    spacing: 8
                    TextBox { id: start; width: 90; placeholder: "09:00"; onAccepted: ef.submit() }
                    Text { anchors.verticalCenter: parent.verticalCenter; text: "–"; color: win.dim; font.pixelSize: 16 }
                    TextBox { id: end; width: 90; placeholder: "10:00"; onAccepted: ef.submit() }
                }
                Item { width: 1; height: 4 }
                FieldLabel { text: "PLACE" }
                TextBox { id: place; width: parent.width; placeholder: "Optional"; onAccepted: ef.submit() }
                Item { width: 1; height: 4; visible: calRow.visible }
                FieldLabel { text: "CALENDAR"; visible: calRow.visible }
                Flow {
                    id: calRow
                    visible: !ef.editing && ef.calendars.length > 1
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: ef.calendars
                        PillButton {
                            required property var modelData
                            text: modelData.name
                            primary: ef.calendarId === modelData.id
                            onClicked: ef.calendarId = modelData.id
                        }
                    }
                }
                Text {
                    visible: ef.error !== ""
                    width: parent.width
                    topPadding: 6
                    text: ef.error
                    font.family: win.sans; font.pixelSize: 13
                    color: win.danger
                    wrapMode: Text.WordWrap
                }
            }
        }
        Row {
            anchors { right: parent.right; bottom: parent.bottom }
            spacing: 8
            // Deleting reaches Google: a second tap within 3 s confirms
            PillButton {
                id: delBtn
                property bool armed: false
                visible: ef.editing
                text: armed ? "Tap again to delete" : "Delete"
                danger: true
                primary: false
                enabled: !ef.busy
                onClicked: {
                    if (armed) { armed = false; disarm.stop(); ef.remove() }
                    else { armed = true; disarm.restart() }
                }
                Timer { id: disarm; interval: 3000; onTriggered: delBtn.armed = false }
                Connections { target: ef; function onVisibleChanged() { delBtn.armed = false } }
            }
            PillButton { text: "Cancel"; onClicked: ef.cancel() }
            PillButton { text: ef.busy ? "Saving…" : "Save"; primary: true; enabled: !ef.busy; onClicked: ef.submit() }
        }
    }
}
