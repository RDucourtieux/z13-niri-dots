const test = require("node:test")
const assert = require("node:assert")
const fs = require("node:fs")
const path = require("node:path")

const src = fs.readFileSync(path.join(__dirname, "../lock/colors.js"), "utf8")
    .replace(/^\.pragma library\s*$/m, "")
const C = new Function(src + "; return { parse, pick }")()

test("parse reads the JSON written by lock-colors.sh", () => {
    assert.deepStrictEqual(C.parse('{"accent":"#d3bcfd"}'), { accent: "#d3bcfd" })
})

test("parse survives a missing or broken file", () => {
    assert.deepStrictEqual(C.parse(""), {})
    assert.deepStrictEqual(C.parse("{oops"), {})
    assert.deepStrictEqual(C.parse("[1,2]"), {})
    assert.deepStrictEqual(C.parse(undefined), {})
})

test("pick returns the palette colour when valid", () => {
    assert.strictEqual(C.pick({ accent: "#d3bcfd" }, "accent", "#a7c080"), "#d3bcfd")
})

test("pick falls back to the lock's own colour", () => {
    assert.strictEqual(C.pick({}, "accent", "#a7c080"), "#a7c080")
    assert.strictEqual(C.pick({ accent: "red" }, "accent", "#a7c080"), "#a7c080")
    assert.strictEqual(C.pick({ accent: 12 }, "accent", "#a7c080"), "#a7c080")
})
