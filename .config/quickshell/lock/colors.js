.pragma library

// Wallpaper palette handed over by utils/lock-colors.sh (a flat JSON object).

function parse(text) {
    try {
        const o = JSON.parse(text)
        return (o && typeof o === "object" && !Array.isArray(o)) ? o : {}
    } catch (e) {
        return {}
    }
}

function pick(colours, key, fallback) {
    const c = colours[key]
    return (typeof c === "string" && /^#[0-9a-fA-F]{6}$/.test(c)) ? c : fallback
}
