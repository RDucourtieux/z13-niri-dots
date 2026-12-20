.pragma library

const MARGIN = 8

// Where the window menu goes for a point (x, y): centred on x, opening upward
// (bottom edge at y, like above the bar), or downward when there is no room
// above; always kept MARGIN px inside the screen.
function placeMenu(x, y, w, h, screenW, screenH) {
    const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v))
    const top = y - h >= MARGIN ? y - h : y
    return {
        x: clamp(Math.round(x - w / 2), MARGIN, screenW - w - MARGIN),
        y: clamp(Math.round(top), MARGIN, screenH - h - MARGIN),
    }
}
