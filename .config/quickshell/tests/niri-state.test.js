const test = require("node:test")
const assert = require("node:assert")
const fs = require("node:fs")
const path = require("node:path")

const src = fs.readFileSync(path.join(__dirname, "../lib/NiriState.js"), "utf8")
    .replace(/^\.pragma library\s*$/m, "")
const N = new Function(src + "; return { empty, reduce, focusedOutput, activeIdx, wsMap, toToplevel, focusedTitle, focusWorkspaceArgs, windowActionArgs, windowWidthArgs, workspaceTargets, moveToWorkspaceArgs }")()

const ws = (id, idx, output, extra = {}) => ({
    id, idx, name: null, output, is_urgent: false, is_active: false, is_focused: false,
    active_window_id: null, ...extra,
})
const win = (id, workspace_id, extra = {}) => ({
    id, title: "t" + id, app_id: "app" + id, workspace_id, is_focused: false, is_urgent: false, ...extra,
})

function twoOutputs() {
    let s = N.empty()
    s = N.reduce(s, { WorkspacesChanged: { workspaces: [
        ws(1, 1, "eDP-1", { is_active: true, is_focused: true }),
        ws(2, 2, "eDP-1"),
        ws(3, 1, "HDMI-A-1", { is_active: true }),
        ws(4, 2, "HDMI-A-1"),
    ] } })
    s = N.reduce(s, { WindowsChanged: { windows: [
        win(10, 1), win(11, 2), win(12, 2), win(20, 3),
    ] } })
    return s
}

test("focusedOutput is the output of the focused workspace", () => {
    assert.strictEqual(N.focusedOutput(twoOutputs()), "eDP-1")
})

test("WorkspaceActivated focused moves activity on its own output only and moves focus", () => {
    const s = N.reduce(twoOutputs(), { WorkspaceActivated: { id: 4, focused: true } })
    assert.strictEqual(N.activeIdx(s, "HDMI-A-1"), 2)
    assert.strictEqual(N.activeIdx(s, "eDP-1"), 1)
    assert.strictEqual(N.focusedOutput(s), "HDMI-A-1")
})

test("activeIdx defaults to 1 for an unknown output", () => {
    assert.strictEqual(N.activeIdx(twoOutputs(), "DP-9"), 1)
})

test("wsMap groups windows by workspace idx for one output", () => {
    const m = N.wsMap(twoOutputs(), "eDP-1")
    assert.deepStrictEqual(Object.keys(m).sort(), ["1", "2"])
    assert.deepStrictEqual(m[2].map(t => t.id), [11, 12])
    assert.strictEqual(m[1][0].workspace.id, 1)
})

test("WindowClosed removes the window", () => {
    const s = N.reduce(twoOutputs(), { WindowClosed: { id: 11 } })
    assert.deepStrictEqual(N.wsMap(s, "eDP-1")[2].map(t => t.id), [12])
})

test("WindowOpenedOrChanged adds then updates a window", () => {
    let s = N.reduce(twoOutputs(), { WindowOpenedOrChanged: { window: win(30, 1, { title: "a" }) } })
    s = N.reduce(s, { WindowOpenedOrChanged: { window: win(30, 1, { title: "b" }) } })
    const t = N.wsMap(s, "eDP-1")[1].find(x => x.id === 30)
    assert.strictEqual(t.title, "b")
})

test("focusedTitle follows WindowFocusChanged and falls back to Desktop", () => {
    let s = N.reduce(twoOutputs(), { WindowFocusChanged: { id: 12 } })
    assert.strictEqual(N.focusedTitle(s), "t12")
    s = N.reduce(s, { WindowFocusChanged: { id: null } })
    assert.strictEqual(N.focusedTitle(s), "Desktop")
})

test("WindowUrgencyChanged sets urgent on the toplevel", () => {
    const s = N.reduce(twoOutputs(), { WindowUrgencyChanged: { id: 10, urgent: true } })
    assert.strictEqual(N.wsMap(s, "eDP-1")[1][0].urgent, true)
})

test("toToplevel tolerates null title and app_id", () => {
    const t = N.toToplevel(win(5, 1, { title: null, app_id: null }), ws(1, 3, "eDP-1"))
    assert.strictEqual(t.title, "")
    assert.strictEqual(t.lastIpcObject.class, "")
    assert.strictEqual(t.workspace.id, 3)
})

test("focusWorkspaceArgs on the focused output switches workspace only", () => {
    assert.deepStrictEqual(N.focusWorkspaceArgs(twoOutputs(), "eDP-1", 7),
        ["niri", "msg", "action", "focus-workspace", "7"])
})

test("focusWorkspaceArgs on another output focuses that monitor first, in one command", () => {
    assert.deepStrictEqual(N.focusWorkspaceArgs(twoOutputs(), "HDMI-A-1", 2),
        ["sh", "-c", 'niri msg action focus-monitor "$1" && niri msg action focus-workspace "$2"', "sh", "HDMI-A-1", "2"])
})

test("focusWorkspaceArgs on the already active workspace of the focused output does nothing", () => {
    assert.strictEqual(N.focusWorkspaceArgs(twoOutputs(), "eDP-1", 1), null)
})

test("focusWorkspaceArgs on the active workspace of an unfocused output only focuses the monitor", () => {
    assert.deepStrictEqual(N.focusWorkspaceArgs(twoOutputs(), "HDMI-A-1", 1),
        ["niri", "msg", "action", "focus-monitor", "HDMI-A-1"])
})

test("unknown event leaves state unchanged", () => {
    const s = twoOutputs()
    assert.deepStrictEqual(N.reduce(s, { Foo: {} }), s)
})

test("reduce does not mutate the previous state", () => {
    const s = twoOutputs()
    const snapshot = JSON.stringify(s)
    N.reduce(s, { WindowClosed: { id: 10 } })
    N.reduce(s, { WorkspaceActivated: { id: 2, focused: true } })
    assert.strictEqual(JSON.stringify(s), snapshot)
})

test("windowActionArgs targets one window by id", () => {
    assert.deepStrictEqual(N.windowActionArgs("close", 12), ["niri", "msg", "action", "close-window", "--id", "12"])
    assert.deepStrictEqual(N.windowActionArgs("fullscreen", 12), ["niri", "msg", "action", "fullscreen-window", "--id", "12"])
    assert.deepStrictEqual(N.windowActionArgs("floating", 12), ["niri", "msg", "action", "toggle-window-floating", "--id", "12"])
})

test("windowActionArgs rejects unknown actions and missing ids", () => {
    assert.strictEqual(N.windowActionArgs("quit", 12), null)
    assert.strictEqual(N.windowActionArgs("close", undefined), null)
})

test("windowWidthArgs focuses the window then sets its column width", () => {
    assert.deepStrictEqual(N.windowWidthArgs(0.5, 12, false), ["sh", "-c",
        "niri msg action focus-window --id 12 && niri msg action set-column-width 50%"])
    assert.deepStrictEqual(N.windowWidthArgs(1, 7, false), ["sh", "-c",
        "niri msg action focus-window --id 7 && niri msg action set-column-width 100%"])
})

test("windowWidthArgs sizes a floating window itself", () => {
    assert.deepStrictEqual(N.windowWidthArgs(0.25, 12, true), ["sh", "-c",
        "niri msg action focus-window --id 12 && niri msg action set-window-width 25%"])
})

test("windowWidthArgs only takes the menu widths and a numeric id", () => {
    assert.strictEqual(N.windowWidthArgs(0.4, 12, false), null)
    assert.strictEqual(N.windowWidthArgs(0.5, "12; rm -rf ~", false), null)
    assert.strictEqual(N.windowWidthArgs(0.5, undefined, false), null)
})

test("workspaceTargets: window's output, by idx, name as ref, current marked", () => {
    let s = N.empty()
    s = N.reduce(s, { WorkspacesChanged: { workspaces: [
        ws(11, 2, "eDP-1", { name: "2" }), ws(10, 1, "eDP-1", { name: "1" }),
        ws(17, 3, "eDP-1"), ws(20, 1, "HDMI-A-1"),
    ] } })
    s = N.reduce(s, { WindowsChanged: { windows: [win(5, 11)] } })
    assert.deepStrictEqual(N.workspaceTargets(s, 5), [
        { idx: 1, ref: "1", current: false },
        { idx: 2, ref: "2", current: true },
        { idx: 3, ref: "3", current: false },
    ])
    assert.deepStrictEqual(N.workspaceTargets(s, 99), [])
})

test("workspaceTargets: ref is the position, even when a name says otherwise", () => {
    // niri reads a numeric reference as a position: after move-workspace-up/down
    // the workspace named "3" can sit at idx 1
    let s = N.empty()
    s = N.reduce(s, { WorkspacesChanged: { workspaces: [
        ws(13, 1, "eDP-1", { name: "3" }), ws(11, 2, "eDP-1", { name: "1" }),
    ] } })
    s = N.reduce(s, { WindowsChanged: { windows: [win(5, 11)] } })
    assert.deepStrictEqual(N.workspaceTargets(s, 5), [
        { idx: 1, ref: "1", current: false },
        { idx: 2, ref: "2", current: true },
    ])
})

test("moveToWorkspaceArgs moves one window without following it", () => {
    assert.deepStrictEqual(N.moveToWorkspaceArgs(5, "2"),
        ["niri", "msg", "action", "move-window-to-workspace", "--window-id", "5", "--focus", "false", "2"])
    assert.strictEqual(N.moveToWorkspaceArgs("5; rm", "2"), null)
    assert.strictEqual(N.moveToWorkspaceArgs(5, ""), null)
})
