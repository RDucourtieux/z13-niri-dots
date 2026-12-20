const test = require("node:test")
const assert = require("node:assert")
const fs = require("node:fs")
const path = require("node:path")

const src = fs.readFileSync(path.join(__dirname, "../bars/WindowMenu.js"), "utf8")
    .replace(/^\.pragma library\s*$/m, "")
const P = new Function(src + "; return { placeMenu }")()

test("placeMenu: centred above the point", () =>
    assert.deepStrictEqual(P.placeMenu(500, 600, 200, 300, 1707, 1067), { x: 400, y: 300 }))

test("placeMenu: near the top it opens downward", () =>
    assert.deepStrictEqual(P.placeMenu(500, 100, 200, 300, 1707, 1067), { x: 400, y: 100 }))

test("placeMenu: corners stay 8 px inside the screen", () => {
    assert.deepStrictEqual(P.placeMenu(10, 1060, 200, 300, 1707, 1067), { x: 8, y: 759 })
    assert.deepStrictEqual(P.placeMenu(1700, 5, 200, 300, 1707, 1067), { x: 1499, y: 8 })
})
