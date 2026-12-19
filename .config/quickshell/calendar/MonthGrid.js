.pragma library
// Pure logic of the calendar overlay (tested with node: tests/calendar-grid.test.js).

var MONTHS = ["January", "February", "March", "April", "May", "June", "July",
              "August", "September", "October", "November", "December"]

function pad(n) { return (n < 10 ? "0" : "") + n }

// Date -> "YYYY-MM-DD" (local time)
function iso(d) { return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate()) }

// 42 cells (6 weeks, monday first) for the month: {iso, day, inMonth, today, marked}
function cells(year, month0, todayIso, markedIsos) {
    var first = new Date(year, month0, 1)
    var offset = (first.getDay() + 6) % 7          // monday = 0
    var marked = {}
    for (var i = 0; i < (markedIsos || []).length; i++) marked[markedIsos[i]] = true
    var out = []
    for (var k = 0; k < 42; k++) {
        var d = new Date(year, month0, 1 - offset + k)
        var s = iso(d)
        out.push({ iso: s, day: d.getDate(), inMonth: d.getMonth() === month0,
                   today: s === todayIso, marked: marked[s] === true })
    }
    return out
}

function shift(year, month0, delta) {
    var m = year * 12 + month0 + delta
    return { year: Math.floor(m / 12), month0: ((m % 12) + 12) % 12 }
}

function title(year, month0) { return MONTHS[month0] + " " + year }

// Sync state (calendar_helper.py status) -> short label for the overlay
function syncLabel(status, nowMs) {
    if (!status) return ""
    if (status.needsReconnect) return "Reconnect Google"
    if (status.lastError) return "Offline"
    if (!status.lastSuccess) return ""
    var mins = Math.floor((nowMs - Date.parse(status.lastSuccess)) / 60000)
    if (mins < 1) return "Synced just now"
    if (mins < 60) return "Synced " + mins + " min ago"
    var hours = Math.floor(mins / 60)
    if (hours < 48) return "Synced " + hours + " h ago"
    return "Synced " + Math.floor(hours / 24) + " days ago"
}

// Add / edit form -> "" when valid, else the message to show
function validateForm(f) {
    if (!f.title || !String(f.title).trim()) return "Title required"
    if (!/^\d{4}-\d{2}-\d{2}$/.test(f.date || "")) return "Date required"
    if (f.allDay) return ""
    var re = /^([01]?\d|2[0-3]):[0-5]\d$/
    if (!re.test(f.start || "") || !re.test(f.end || "")) return "Time must be HH:MM"
    var mins = function (t) { var p = t.split(":"); return +p[0] * 60 + +p[1] }
    if (mins(f.end) <= mins(f.start)) return "End must be after start"
    return ""
}

var DAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

function _at(dateIso, hhmm) {
    var d = dateIso.split("-"), t = (hhmm || "00:00").split(":")
    return new Date(+d[0], +d[1] - 1, +d[2], +t[0], +t[1]).getTime()
}
function _end(e) {
    if (e.allDay) return _at(e.date) + 86400000
    var end = _at(e.date, e.end || e.start)
    return end <= _at(e.date, e.start) ? end + 86400000 : end   // ends after midnight
}

// helper `upcoming` -> the hub's Events card: not ended yet, at most `max`
function dashboardRows(events, nowMs, max) {
    var out = []
    for (var i = 0; i < (events || []).length && out.length < max; i++) {
        var e = events[i]
        if (_end(e) <= nowMs) continue
        var p = e.date.split("-")
        out.push({ day: DAYS[new Date(+p[0], +p[1] - 1, +p[2]).getDay()],
                   title: e.title || "Untitled",
                   time: e.allDay ? "All day" : e.start + " - " + e.end,
                   location: e.location || "",
                   locked: e.readOnly === true })
    }
    return out
}

// helper `upcoming` -> the top calendar card: what overlaps the next hour
function nowRows(events, nowMs) {
    var out = []
    for (var i = 0; i < (events || []).length; i++) {
        var e = events[i]
        var start = e.allDay ? _at(e.date) : _at(e.date, e.start)
        if (start < nowMs + 3600000 && _end(e) > nowMs)
            out.push({ text: (e.title || "Untitled") + " " + (e.allDay ? "All day" : e.start + "-" + e.end),
                       locked: e.readOnly === true })
    }
    return out
}
