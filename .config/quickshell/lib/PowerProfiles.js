.pragma library

// power-profiles-daemon profiles, named like the Z13 panel selector (surface/).

var OPTIONS = [["power-saver", "Saver"], ["balanced", "Balanced"], ["performance", "Performance"]]

function _index(p) {
    for (var i = 0; i < OPTIONS.length; i++) if (OPTIONS[i][0] === p) return i
    return -1
}

function label(p) { var i = _index(p); return i < 0 ? "…" : OPTIONS[i][1] }

// a click cycles in the panel's order; unknown -> balanced
function next(p) {
    var i = _index(p)
    return i < 0 ? "balanced" : OPTIONS[(i + 1) % OPTIONS.length][0]
}

function icon(p) {
    return p === "performance" ? "cpu_max.svg" : p === "power-saver" ? "cpu_powersave.svg" : "cpu_auto.svg"
}

function parse(text) {
    var p = String(text === undefined || text === null ? "" : text).trim()
    return _index(p) < 0 ? "" : p
}

// /sys/firmware/acpi/platform_profile -> profile name. Fn+F5 changes it in the
// kernel at once; power-profiles-daemon only follows about 2 s later.
function fromPlatform(text) {
    var p = String(text === undefined || text === null ? "" : text).trim()
    if (p === "quiet" || p === "low-power" || p === "cool") return "power-saver"
    return p === "balanced" || p === "performance" ? p : ""
}
