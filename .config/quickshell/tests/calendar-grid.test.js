const test = require("node:test")
const assert = require("node:assert")
const fs = require("node:fs")
const path = require("node:path")

const src = fs.readFileSync(path.join(__dirname, "../calendar/MonthGrid.js"), "utf8")
    .replace(/^\.pragma library\s*$/m, "")
const G = new Function(src + "; return { cells, shift, title, iso, syncLabel, validateForm, dashboardRows, nowRows }")()

test("march 2026 starts on sunday: 6 weeks from monday 23 feb", () => {
    const c = G.cells(2026, 2, "2026-03-15", [])
    assert.strictEqual(c.length, 42)
    assert.strictEqual(c[0].iso, "2026-02-23")
    assert.strictEqual(c[0].inMonth, false)
    assert.strictEqual(c[6].iso, "2026-03-01")
    assert.strictEqual(c[6].day, 1)
    assert.strictEqual(c[6].inMonth, true)
    assert.strictEqual(c[36].iso, "2026-03-31")
    assert.strictEqual(c[37].inMonth, false)
})

test("a month starting on monday starts the grid on the 1st", () => {
    assert.strictEqual(G.cells(2026, 5, "", [])[0].iso, "2026-06-01")
})

test("today and marked flags", () => {
    const c = G.cells(2026, 11, "2026-12-19", ["2026-12-03", "2026-12-21"])
    assert.deepStrictEqual(c.filter(x => x.today).map(x => x.iso), ["2026-12-19"])
    assert.deepStrictEqual(c.filter(x => x.marked).map(x => x.iso), ["2026-12-03", "2026-12-21"])
})

test("shift wraps years", () => {
    assert.deepStrictEqual(G.shift(2026, 11, 1), { year: 2027, month0: 0 })
    assert.deepStrictEqual(G.shift(2026, 0, -1), { year: 2025, month0: 11 })
    assert.deepStrictEqual(G.shift(2026, 4, 0), { year: 2026, month0: 4 })
})

test("title and iso", () => {
    assert.strictEqual(G.title(2026, 11), "December 2026")
    assert.strictEqual(G.iso(new Date(2026, 0, 5)), "2026-01-05")
})

test("sync label", () => {
    const now = Date.parse("2026-12-19T15:00:00+01:00")
    assert.strictEqual(G.syncLabel({}, now), "")
    assert.strictEqual(G.syncLabel({ lastSuccess: "2026-12-19T14:58:00+01:00", lastError: null }, now),
        "Synced 2 min ago")
    assert.strictEqual(G.syncLabel({ lastSuccess: "2026-12-19T14:59:40+01:00", lastError: null }, now),
        "Synced just now")
    assert.strictEqual(G.syncLabel({ lastSuccess: "2026-12-19T12:00:00+01:00", lastError: null }, now),
        "Synced 3 h ago")
    assert.strictEqual(G.syncLabel({ lastSuccess: "2026-12-19T14:00:00+01:00", lastError: "Cannot connect",
        lastErrorAt: "2026-12-19T14:59:00+01:00", needsReconnect: false }, now), "Offline")
    assert.strictEqual(G.syncLabel({ lastError: "invalid_grant", needsReconnect: true }, now),
        "Reconnect Google")
    // an old error followed by a success is not "Offline"
    assert.strictEqual(G.syncLabel({ lastSuccess: "2026-12-19T14:58:00+01:00", lastError: null,
        lastErrorAt: "2026-12-19T10:00:00+01:00" }, now), "Synced 2 min ago")
})

test("form validation", () => {
    const ok = { title: "Dentiste", date: "2026-12-22", allDay: false, start: "14:00", end: "15:00" }
    assert.strictEqual(G.validateForm(ok), "")
    assert.strictEqual(G.validateForm({ ...ok, title: "  " }), "Title required")
    assert.strictEqual(G.validateForm({ ...ok, end: "13:00" }), "End must be after start")
    assert.strictEqual(G.validateForm({ ...ok, end: "14:00" }), "End must be after start")
    assert.strictEqual(G.validateForm({ ...ok, start: "9h" }), "Time must be HH:MM")
    assert.strictEqual(G.validateForm({ ...ok, allDay: true, start: "", end: "" }), "")
    assert.strictEqual(G.validateForm({ ...ok, date: "" }), "Date required")
})

// helper `upcoming` rows -> the dashboard cards
const up = [
    { date: "2026-12-19", uid: "a", title: "Fini", start: "08:00", end: "09:00", allDay: false, location: "", readOnly: false },
    { date: "2026-12-19", uid: "b", title: "En cours", start: "14:30", end: "15:30", allDay: false, location: "Bureau", readOnly: true },
    { date: "2026-12-19", uid: "c", title: "Bientôt", start: "15:45", end: "16:00", allDay: false, location: "", readOnly: false },
    { date: "2026-12-20", uid: "d", title: "Noël", start: null, end: null, allDay: true, location: "", readOnly: true },
    { date: "2026-12-21", uid: "e", title: "Plus tard", start: "10:00", end: "11:00", allDay: false, location: "", readOnly: false },
]
const at = new Date(2026, 11, 19, 15, 0).getTime()

test("dashboard rows skip ended events, keep the lock, stop at the max", () => {
    const rows = G.dashboardRows(up, at, 3)
    assert.deepStrictEqual(rows.map(r => r.title), ["En cours", "Bientôt", "Noël"])
    assert.deepStrictEqual(rows[0], { day: "Sat", title: "En cours", time: "14:30 - 15:30", location: "Bureau", locked: true })
    assert.strictEqual(rows[2].time, "All day")
    assert.strictEqual(rows[2].day, "Sun")
    assert.strictEqual(G.dashboardRows([], at, 3).length, 0)
})

test("now rows: what overlaps the next hour", () => {
    assert.deepStrictEqual(G.nowRows(up, at), [
        { text: "En cours 14:30-15:30", locked: true },
        { text: "Bientôt 15:45-16:00", locked: false }])
})
