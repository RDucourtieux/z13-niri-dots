const test = require("node:test")
const assert = require("node:assert")
const fs = require("node:fs")
const path = require("node:path")

const src = fs.readFileSync(path.join(__dirname, "../lib/PowerProfiles.js"), "utf8")
    .replace(/^\.pragma library\s*$/m, "")
const P = new Function(src + "; return { OPTIONS, label, next, icon, parse, fromPlatform }")()

test("names match the Z13 panel selector", () => {
    assert.deepStrictEqual(P.OPTIONS, [
        ["power-saver", "Saver"], ["balanced", "Balanced"], ["performance", "Performance"]])
    assert.strictEqual(P.label("power-saver"), "Saver")
    assert.strictEqual(P.label("balanced"), "Balanced")
    assert.strictEqual(P.label("performance"), "Performance")
})

test("a click goes to the next profile, in the panel's order", () => {
    assert.strictEqual(P.next("power-saver"), "balanced")
    assert.strictEqual(P.next("balanced"), "performance")
    assert.strictEqual(P.next("performance"), "power-saver")
    assert.strictEqual(P.next(""), "balanced")
})

test("each profile has its icon", () => {
    assert.strictEqual(P.icon("power-saver"), "cpu_powersave.svg")
    assert.strictEqual(P.icon("balanced"), "cpu_auto.svg")
    assert.strictEqual(P.icon("performance"), "cpu_max.svg")
})

test("parse keeps only real profiles from powerprofilesctl get", () => {
    assert.strictEqual(P.parse("performance\n"), "performance")
    assert.strictEqual(P.parse("  power-saver "), "power-saver")
    assert.strictEqual(P.parse(""), "")
    assert.strictEqual(P.parse("Error: daemon not running"), "")
})

test("the kernel's platform_profile (changed at once by Fn+F5) maps to a profile", () => {
    assert.strictEqual(P.fromPlatform("quiet\n"), "power-saver")
    assert.strictEqual(P.fromPlatform("low-power"), "power-saver")
    assert.strictEqual(P.fromPlatform("balanced\n"), "balanced")
    assert.strictEqual(P.fromPlatform("performance"), "performance")
    assert.strictEqual(P.fromPlatform(""), "")
    assert.strictEqual(P.fromPlatform("custom"), "")
})
