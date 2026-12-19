import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../lib" as Lib

Lib.TopCard {
  id: root
  signal closeRequested()
  signal batteryToggleRequested()
  signal wifiRequested()
  signal bluetoothRequested()
  property bool active: true

  function sh(cmd) { return ["bash","-lc", cmd] }
  function det(cmd) { Quickshell.execDetached(sh(cmd)) }

  // --- WIFI ---
  Lib.CommandPoll {
    id: wifiOn
    running: root.active && root.visible
    interval: 2500
    command: sh("nmcli -t -f WIFI g 2>/dev/null | head -n1 || true")
    parse: function(o) { return String(o).trim() === "enabled" }
  }

  Lib.CommandPoll {
    id: wifiSSID
    running: root.active && root.visible
    interval: 5000
    command: sh("nmcli -t -f ACTIVE,SSID dev wifi 2>/dev/null | awk -F: '$1==\"yes\"{print $2; exit}' || true")
    parse: function(o) {
      var s = String(o).trim() || "WiFi"
      return s.length > 9 ? s.slice(0, 9) : s
    }
  }

  function toggleWifi() {
    var next = !Boolean(wifiOn.value)
    det("nmcli radio wifi " + (next ? "on" : "off"))
  }

  // --- BLUETOOTH ---
  property bool _optBt: false       
  property bool _toggling: false    
  Timer { id: optTimer; interval: 3500; onTriggered: root._toggling = false }

  // BT ON
  Lib.CommandPoll {
    id: btOn;
    running: root.active && root.visible; interval: 3000
    command: sh("rfkill list bluetooth")
    parse: function(o) { return String(o).includes("Soft blocked: no") }
    onUpdated: if (!root._toggling) root._optBt = value 
  }

  // BT Device ID, from the default sink when it is a bluez one
  QtObject {
    id: btDev
    readonly property string value: {
      var d = Lib.Audio.bluetoothName
      if (d.length > 0) return d.length > 9 ? d.slice(0, 9) : d
      // Fallback: Use the strict btOn value.
      return btOn.value ? "On" : "Off"
    }
  }
  
  // BT on/off
  function toggleBt() { 
      root._toggling = true;
      root._optBt = !btOn.value;
      optTimer.restart();
      // 'rfkill unblock' forces the kernel to wake it up.
      det("rfkill " + (root._optBt ? "unblock" : "block") + " bluetooth") 
  }

  // --- VOLUME / BRIGHTNESS ---
  // Hold-off so the slider stays put until pipewire echoes the new value
  Timer { id: volHold; interval: 300 }
  Binding {
    target: volS; property: "value"
    value: Math.round(Lib.Audio.volume * 100)
    // Volume reads 0 mid sink switch
    when: !volS.pressed && !volHold.running && Lib.Audio.ready
  }

  Timer { id: briHold; interval: 300 }
  Binding {
    target: briS; property: "value"
    value: Lib.Brightness.available ? Lib.Brightness.percent : 50
    when: !briS.pressed && !briHold.running
  }

  // Power profile: Lib.PowerProfile follows power-profiles-daemon live,
  // names as in the Z13 panel (lib/PowerProfiles.js)
  function getPerfColor() {
    var p = Lib.PowerProfile.profile
    if (p === "balanced") return root.theme ? root.theme.accent : "#a7c080"
    return (p === "performance")
        ? (root.theme ? root.theme.accentRed : "#e67e80")
        : (root.theme ? root.theme.textPrimary : "#d3c6aa")
  }

// --- DND ---
  readonly property bool dnd: Lib.Notifs.dnd

  function toggleDnd() { Lib.Notifs.dnd = !Lib.Notifs.dnd }

  // --- UI ---
  ColumnLayout {
    spacing: 12
    width: parent.width

    RowLayout {
      spacing: 12
      Layout.fillWidth: true

      Lib.ExpressiveButton {
        theme: root.theme
        cornerRadius: 17
        icon: wifiOn.value ? "wifi_connected.svg" : "wifi_off.svg"
        label: String(wifiSSID.value || "WiFi")
        active: Boolean(wifiOn.value)
        onClicked: toggleWifi()
        onRightClicked: root.wifiRequested()
      }

      Lib.ExpressiveButton {
        theme: root.theme
        cornerRadius: 17
        icon: !btOn.value ? "bt_off.svg" : (String(btDev.value) !== "On" ? "bt_connected.svg" : "bt_on.svg")
        label: String(btDev.value || "Off")
        active: Boolean(btOn.value)
        onClicked: toggleBt()
        onRightClicked: root.bluetoothRequested()
      }

      Lib.ExpressiveButton {
        theme: root.theme
        cornerRadius: 17
        icon: Lib.PowerProfile.icon
        label: Lib.PowerProfile.label
        active: Lib.PowerProfile.profile === "performance"
        customIconColor: root.getPerfColor()
        hasCustomColor: true
        onClicked: Lib.PowerProfile.cycle()
        onRightClicked: root.batteryToggleRequested()
      }

      // Mode éco (lib/EcoMode.qml) : 60 Hz, clavier éteint, luminosité, power-saver
      Lib.ExpressiveButton {
        theme: root.theme
        cornerRadius: 17
        icon: "eco.svg"
        label: Lib.EcoMode.on ? "Éco on" : "Éco"
        active: Lib.EcoMode.on
        onClicked: Lib.EcoMode.toggle()
      }

      Lib.ExpressiveButton {
        theme: root.theme
        cornerRadius: 17
        icon: root.dnd ? "silent.svg" : "notify.svg"
        label: root.dnd ? "Silent" : "Notify"
        active: root.dnd
        onClicked: toggleDnd()
      }
    }

  ColumnLayout {
    spacing: 8
    Layout.fillWidth: true

      Lib.ExpressiveSlider {
        theme: root.theme
        id: briS
        // Logic: 0-39 | 40-74 | 75-100
        icon: {
             if (value < 40) return "bness_less40.svg"
             if (value < 75) return "bness_40to75.svg"
             return "bnessmax.svg"
        }
        from: 0; to: 100
        value: 50
        Layout.fillWidth: true
        accentColor: (root.theme && root.theme.isDarkMode !== undefined && !root.theme.isDarkMode)
            ? root.theme.accentSlider
            : "#83C092"
        onPressedChanged: briHold.restart()
        onUserChanged: { briHold.restart(); Lib.Brightness.set(value) }
      }

      Lib.ExpressiveSlider {
        theme: root.theme
        id: volS
        // Logic: Muted/0 -> mute | Headphones -> headphones | <50 -> 50m | >50 -> 50p
        icon: {
            if (value === 0) return "mute.svg"
            if (Lib.Audio.bluetoothName !== "") return "vol_headphones.svg"
            return (value > 50) ? "vol_50p.svg" : "vol_50m.svg"
        }
        from: 0; to: 100
        value: 0
        Layout.fillWidth: true
        accentColor: (root.theme && root.theme.isDarkMode !== undefined && !root.theme.isDarkMode)
            ? root.theme.accentSlider
            : "#83C092"
        onPressedChanged: volHold.restart()
        onUserChanged: { volHold.restart(); Lib.Audio.setVolume(value / 100) }
      }
    }

  }
}
