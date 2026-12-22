// toml.js ist eine reine Funktion, also laesst sich das Schreiben von
// ~/.config/miri/config.toml hier pruefen, ohne DMS zu starten: welche
// Einstellungen landen in welcher Sektion, was faellt bei Muell weg, und
// bleibt der Default erhalten.

const test = require("node:test")
const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")

const src = fs.readFileSync(path.join(__dirname, "..", "toml.js"), "utf8")
// .pragma ist QML-Syntax; fuer node allein abschneiden
const Toml = new Function(src.replace(/^\.pragma library\s*$/m, "") + "\nreturn { buildConfig, DEFAULTS };")()

function gridSection(text) {
    const section = text.split("\n\n").find((s) => s.startsWith("[grid]\n"))
    assert.ok(section, "no [grid] section")
    return section
}

test("when_full_on_move defaults to add-column", () => {
    const text = Toml.buildConfig({ maxColumns: 2 })
    assert.match(gridSection(text), /^when_full_on_move = "add-column"$/m)
})

test("add-row is accepted for both when_full settings", () => {
    const text = Toml.buildConfig({ whenFull: "add-row", whenFullOnMove: "add-row" })
    const grid = gridSection(text)
    assert.match(grid, /^when_full = "add-row"$/m)
    assert.match(grid, /^when_full_on_move = "add-row"$/m)
})

test("when_full_on_move is written from the setting", () => {
    const text = Toml.buildConfig({ whenFullOnMove: "next-workspace" })
    assert.match(gridSection(text), /^when_full_on_move = "next-workspace"$/m)
})

test("an invalid when_full_on_move is left out, the rest survives", () => {
    const text = Toml.buildConfig({ whenFull: "next-workspace", whenFullOnMove: "quatsch" })
    const grid = gridSection(text)
    assert.match(grid, /^when_full = "next-workspace"$/m)
    assert.doesNotMatch(grid, /when_full_on_move/)
})

test("per-output when_full_on_move overrides the global one only where set", () => {
    const text = Toml.buildConfig({
        whenFullOnMove: "next-workspace",
        outputs: [
            { output: "eDP-1", whenFullOnMove: "add-column" },
            { output: "DP-7" },
        ],
    })
    const output = text.split("\n\n").find((s) => s.startsWith('[grid.outputs."eDP-1"]'))
    assert.match(output, /^when_full_on_move = "add-column"$/m)
    // DP-7 hat kein gueltiges Feld ausser dem Namen und faellt deshalb weg
    assert.doesNotMatch(text, /DP-7/)
})

test("the daemon reads whenFullOnMove with the same default", () => {
    const qml = fs.readFileSync(path.join(__dirname, "..", "MiriDaemon.qml"), "utf8")
    assert.match(qml, /whenFullOnMove: service\.loadPluginData\(id, "whenFullOnMove", "add-column"\)/)
})

test("the settings UI offers every choice for both full-grid settings", () => {
    const qml = fs.readFileSync(path.join(__dirname, "..", "Settings.qml"), "utf8")
    assert.match(qml, /settingKey: "whenFullOnMove"/)
    for (const key of ["whenFull", "whenFullOnMove"]) {
        const block = qml.slice(qml.indexOf(`settingKey: "${key}"`)).slice(0, 700)
        for (const value of ["add-column", "add-row", "next-workspace"]) {
            assert.match(block, new RegExp(`"${value}"`), `${key} missing ${value}`)
        }
    }
})