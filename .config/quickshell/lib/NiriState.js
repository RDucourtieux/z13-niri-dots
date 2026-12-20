.pragma library

// Pure reducer over `niri msg --json event-stream`.
// State = { workspaces: {id -> ws}, windows: {id -> win}, focusedWindowId }
// Selectors return Hyprland-shaped "toplevels" so the bars need few changes.

function empty() {
    return { workspaces: {}, windows: {}, focusedWindowId: null }
}

function byId(list) {
    const m = {}
    for (const x of list || []) m[x.id] = x
    return m
}

function withWindow(state, id, patch) {
    const w = state.windows[id]
    if (!w) return state
    const windows = Object.assign({}, state.windows)
    windows[id] = Object.assign({}, w, patch)
    return Object.assign({}, state, { windows: windows })
}

function reduce(state, event) {
    if (!event || typeof event !== "object") return state
    const name = Object.keys(event)[0]
    const e = event[name] || {}

    switch (name) {
    case "WorkspacesChanged":
        return Object.assign({}, state, { workspaces: byId(e.workspaces) })

    case "WorkspaceActivated": {
        const target = state.workspaces[e.id]
        if (!target) return state
        const workspaces = {}
        for (const id in state.workspaces) {
            const w = state.workspaces[id]
            const patch = {}
            if (w.output === target.output) patch.is_active = (w.id === e.id)
            if (e.focused) patch.is_focused = (w.id === e.id)
            workspaces[id] = Object.assign({}, w, patch)
        }
        return Object.assign({}, state, { workspaces: workspaces })
    }

    case "WorkspaceActiveWindowChanged": {
        const w = state.workspaces[e.workspace_id]
        if (!w) return state
        const workspaces = Object.assign({}, state.workspaces)
        workspaces[w.id] = Object.assign({}, w, { active_window_id: e.active_window_id })
        return Object.assign({}, state, { workspaces: workspaces })
    }

    case "WindowsChanged": {
        const windows = byId(e.windows)
        let focused = null
        for (const id in windows) if (windows[id].is_focused) focused = windows[id].id
        return Object.assign({}, state, { windows: windows, focusedWindowId: focused })
    }

    case "WindowOpenedOrChanged": {
        const win = e.window
        if (!win) return state
        const windows = Object.assign({}, state.windows)
        windows[win.id] = win
        const focused = win.is_focused ? win.id : state.focusedWindowId
        return Object.assign({}, state, { windows: windows, focusedWindowId: focused })
    }

    case "WindowClosed": {
        if (!state.windows[e.id]) return state
        const windows = Object.assign({}, state.windows)
        delete windows[e.id]
        const focused = state.focusedWindowId === e.id ? null : state.focusedWindowId
        return Object.assign({}, state, { windows: windows, focusedWindowId: focused })
    }

    case "WindowFocusChanged":
        return Object.assign({}, state, { focusedWindowId: e.id === undefined ? null : e.id })

    case "WindowUrgencyChanged":
        return withWindow(state, e.id, { is_urgent: !!e.urgent })

    default:
        return state
    }
}

function focusedOutput(state) {
    for (const id in state.workspaces) {
        const w = state.workspaces[id]
        if (w.is_focused) return w.output
    }
    return null
}

function activeIdx(state, output) {
    for (const id in state.workspaces) {
        const w = state.workspaces[id]
        if (w.output === output && w.is_active) return w.idx
    }
    return 1
}

function toToplevel(win, ws) {
    const title = win.title || ""
    const appId = win.app_id || ""
    return {
        id: win.id,
        title: title,
        urgent: !!win.is_urgent,
        lastIpcObject: { class: appId, initialClass: appId, initialTitle: title },
        workspace: { id: ws.idx },
    }
}

function wsMap(state, output) {
    const m = {}
    const ids = Object.keys(state.windows).map(Number).sort((a, b) => a - b)
    for (const id of ids) {
        const win = state.windows[id]
        const ws = state.workspaces[win.workspace_id]
        if (!ws || ws.output !== output) continue
        if (!m[ws.idx]) m[ws.idx] = []
        m[ws.idx].push(toToplevel(win, ws))
    }
    return m
}

function focusedTitle(state) {
    const w = state.windows[state.focusedWindowId]
    return (w && w.title) ? w.title : "Desktop"
}

// Command for a click on workspace `idx` in the bar of `output`, or null.
// `focus-workspace N` targets the focused output, so another output's monitor
// is focused first (one sh call, no race). Re-clicking the active workspace
// does nothing: workspace-auto-back-and-forth would otherwise jump away.
function focusWorkspaceArgs(state, output, idx) {
    const onFocused = focusedOutput(state) === output
    const isActive = activeIdx(state, output) === idx
    if (onFocused && isActive) return null
    if (onFocused) return ["niri", "msg", "action", "focus-workspace", String(idx)]
    if (isActive) return ["niri", "msg", "action", "focus-monitor", output]
    return ["sh", "-c", 'niri msg action focus-monitor "$1" && niri msg action focus-workspace "$2"',
            "sh", output, String(idx)]
}

// Per-window actions for the taskbar's long-press menu.
const WINDOW_ACTIONS = { close: "close-window", fullscreen: "fullscreen-window", floating: "toggle-window-floating" }

function windowActionArgs(action, id) {
    const a = WINDOW_ACTIONS[action]
    if (!a || id === undefined || id === null) return null
    return ["niri", "msg", "action", a, "--id", String(id)]
}

// Width presets of the window menu (tablet: no Mod+R, no mouse drag)
const WINDOW_WIDTHS = [0.25, 0.5, 0.75, 1]

// set-column-width acts on the focused column, so focus the window first;
// a floating window has no column and is sized on its own
function windowWidthArgs(fraction, id, floating) {
    if (WINDOW_WIDTHS.indexOf(fraction) < 0 || !/^[0-9]+$/.test(String(id))) return null
    const act = floating ? "set-window-width" : "set-column-width"
    return ["sh", "-c", "niri msg action focus-window --id " + id +
        " && niri msg action " + act + " " + Math.round(fraction * 100) + "%"]
}

// Workspace row of the window menu: the workspaces of the window's output, by idx.
// ref is what move-window-to-workspace is given: always the idx, since niri reads
// any numeric reference as a position (a workspace named "3" may sit at idx 1).
function workspaceTargets(state, windowId) {
    const win = state.windows[windowId]
    const home = win && state.workspaces[win.workspace_id]
    if (!home) return []
    const out = []
    for (const id in state.workspaces) {
        const w = state.workspaces[id]
        if (w.output !== home.output) continue
        out.push({ idx: w.idx, ref: String(w.idx), current: w.id === home.id })
    }
    return out.sort((a, b) => a.idx - b.idx)
}

// Sends one window to a workspace; the focus stays where it is (like Mod+Shift+N)
function moveToWorkspaceArgs(windowId, ref) {
    if (!/^[0-9]+$/.test(String(windowId)) || !ref) return null
    return ["niri", "msg", "action", "move-window-to-workspace",
        "--window-id", String(windowId), "--focus", "false", String(ref)]
}
