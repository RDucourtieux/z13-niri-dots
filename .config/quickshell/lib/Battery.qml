pragma Singleton
import QtQuick
import Quickshell.Services.UPower

QtObject {
    id: root

    readonly property var dev: UPower.displayDevice

    readonly property bool present: dev !== null && dev.isPresent
    readonly property int percent: present ? Math.round(dev.percentage * 100) : 0
    readonly property int state: dev ? dev.state : UPowerDeviceState.Unknown
    // "Fully charged" not the enum's "Fully Charged"
    readonly property string stateText: {
        const s = UPowerDeviceState.toString(state)
        return s.charAt(0) + s.slice(1).toLowerCase()
    }
    readonly property bool charging:
        state === UPowerDeviceState.Charging || state === UPowerDeviceState.FullyCharged
    readonly property bool discharging: state === UPowerDeviceState.Discharging
    readonly property bool plugged: !UPower.onBattery
    readonly property real timeToEmpty: dev ? dev.timeToEmpty : 0
    readonly property real timeToFull: dev ? dev.timeToFull : 0
    readonly property real energyRate: dev ? dev.changeRate : 0
    // health is from actual battery,the display device has none
    readonly property var cell: {
        const list = UPower.devices.values
        for (let i = 0; i < list.length; i++)
            if (list[i].isLaptopBattery) return list[i]
        return null
    }
    readonly property bool healthSupported: cell !== null && cell.healthSupported
    readonly property real healthPercent: healthSupported ? cell.healthPercentage : 0

    // Low battery notifications, once per level per discharge. Kept here so
    // there is one copy for the whole shell, not one per bar or screen. Only
    // the percentage re-arms a level (charged back 3 points above it), so a
    // state that flickers away from "Discharging" cannot repeat the alert.
    readonly property var alertLevels: [20, 10]
    property int alertedAt: 101   // lowest level already notified

    function checkAlerts() {
        if (!present || percent <= 0) return
        let rearm = 101
        for (const l of alertLevels) if (l >= percent - 2) rearm = Math.min(rearm, l)
        alertedAt = Math.max(alertedAt, rearm)
        if (plugged) return
        let level = 101
        for (const l of alertLevels) if (percent <= l) level = Math.min(level, l)
        if (level >= alertedAt) return
        alertedAt = level
        if (level <= 10)
            Shell.det("notify-send -u critical 'Battery Critically Low' 'Please Plug in your Charger'")
        else
            Shell.det("notify-send 'Battery Low' 'Please Plug in your Charger'")
    }
    onPercentChanged: checkAlerts()
    onPluggedChanged: checkAlerts()
    onPresentChanged: checkAlerts()
    Component.onCompleted: checkAlerts()

    // "4.4 hours" like upower prints
    function formatDuration(sec) {
        if (!(sec > 0)) return ""
        if (sec < 3600) return Math.round(sec / 60) + " minutes"
        return (sec / 3600).toFixed(1) + " hours"
    }
}
