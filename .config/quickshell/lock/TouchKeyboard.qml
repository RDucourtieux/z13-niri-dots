// On-screen keyboard for the lock screen. The session lock hides every other
// surface (kyo-osk included), so in tablet mode the password is typed here.
// US layout, like the "kyo" xkb layout: letters, two symbol pages (one with accents).
// Looks like kyo-osk (.source_codes/kyo-osk/src/render.rs): same colours, radii, font.

import QtQuick

Rectangle {
    id: kbd

    signal typed(string text)
    signal backspace()
    signal enter()
    signal hide()

    property string page: "abc"   // abc | sym | more
    property int shift: 0         // 0 off, 1 next letter, 2 caps lock

    readonly property int keyH: 54
    readonly property int gap: 6
    readonly property real unit: (width - 24 - gap * 9) / 10

    implicitHeight: 4 * keyH + 3 * gap + 28
    radius: 16
    color: root.alpha(root.surface, 0.92)

    readonly property color keyColor: root.cfg("item", "#2d353b")

    // Rows: a key is "x" (types x) or "@name:width" (special key, width in key units)
    readonly property var pages: ({
        "abc": [
            "qwertyuiop".split(""),
            "asdfghjkl".split(""),
            ["@shift:1.5"].concat("zxcvbnm".split("")).concat(["@back:1.5"]),
            ["@sym:1.5", "@hide:1", "@space:5", "@enter:2.5"]
        ],
        "sym": [
            "1234567890".split(""),
            ["@", "#", "$", "%", "&", "-", "+", "(", ")", "/"],
            ["@more:1.5", "*", "\"", "'", ":", ";", "!", "?", "@back:1.5"],
            ["@abc:1.5", ",", "@space:4", ".", "@enter:2.5"]
        ],
        "more": [
            ["~", "`", "|", "\\", "<", ">", "{", "}", "[", "]"],
            ["^", "_", "=", "é", "è", "ê", "à", "ç", "ù", "€"],
            ["@sym:1.5", "ë", "ï", "ô", "â", "î", "£", "°", "@back:1.5"],
            ["@abc:1.5", ",", "@space:4", ".", "@enter:2.5"]
        ]
    })

    function label(k) {
        if (!k.startsWith("@") || k.length === 1) {
            return (kbd.page === "abc" && kbd.shift > 0) ? k.toUpperCase() : k
        }
        switch (k.split(":")[0]) {
        case "@shift": return kbd.shift === 2 ? "⇪" : "⇧"
        case "@back":  return "⌫"
        case "@sym":   return "?123"
        case "@more":  return "=\\<"
        case "@abc":   return "ABC"
        case "@hide":  return "▾"
        case "@space": return ""
        case "@enter": return "Unlock"
        }
        return k
    }

    function press(k) {
        if (!k.startsWith("@") || k.length === 1) {
            kbd.typed(label(k))
            if (kbd.shift === 1) kbd.shift = 0
            return
        }
        switch (k.split(":")[0]) {
        case "@shift": kbd.shift = (kbd.shift + 1) % 3; break
        case "@back":  kbd.backspace(); break
        case "@sym":   kbd.page = "sym"; break
        case "@more":  kbd.page = "more"; break
        case "@abc":   kbd.page = "abc"; break
        case "@hide":  kbd.hide(); break
        case "@space": kbd.typed(" "); break
        case "@enter": kbd.enter(); break
        }
    }

    Column {
        anchors.centerIn: parent
        spacing: kbd.gap

        Repeater {
            model: kbd.pages[kbd.page]

            Row {
                required property var modelData
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: kbd.gap

                Repeater {
                    model: parent.modelData

                    Rectangle {
                        id: key
                        required property string modelData
                        readonly property bool special: modelData.startsWith("@") && modelData.length > 1
                        readonly property real span: special ? Number(modelData.split(":")[1]) : 1
                        // latched Shift / caps lock lights up like a pressed key
                        readonly property bool lit: tap.pressed || (modelData === "@shift:1.5" && kbd.shift > 0)

                        width: kbd.unit * span + kbd.gap * (span - 1)
                        height: kbd.keyH
                        radius: 10
                        color: lit ? root.accent : kbd.keyColor

                        Text {
                            anchors.centerIn: parent
                            text: kbd.label(key.modelData)
                            color: key.lit ? root.onAccent : key.special ? root.colInkSoft : root.colInk
                            font.family: root.fontSerif
                            font.weight: Font.Medium
                            font.pixelSize: key.special ? 18 : 22
                        }

                        MouseArea {
                            id: tap
                            anchors.fill: parent
                            onClicked: kbd.press(key.modelData)
                            // Hold backspace to keep deleting
                            onPressAndHold: if (key.modelData.startsWith("@back")) repeat.start()
                            onReleased: repeat.stop()
                            onCanceled: repeat.stop()
                        }
                        Timer {
                            id: repeat
                            interval: 80; repeat: true
                            onTriggered: kbd.backspace()
                        }
                    }
                }
            }
        }
    }
}
