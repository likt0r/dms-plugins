.pragma library

// Reine Funktion: aus den DMS-Einstellungen den Text von
// ~/.config/miri/config.toml bauen. Keine Seiteneffekte, damit sich das
// Ergebnis leicht pruefen laesst (node -e ...).

var DEFAULTS = {
    maxRows: 2,
    maxColumns: 3,
    fill: "columns",
    direction: "left-to-right",
    newWindow: "last",
    whenFull: "next-workspace",
    whenFullOnMove: "add-column",
    defaultWorkspaceMode: "grid",
    modeCycle: "grid,scroll",
    masterWidth: 50,
    masterMaximizeSingle: true
}

var FILL = ["columns", "snake", "rows"]
var DIRECTION = ["left-to-right", "right-to-left"]
var NEW_WINDOW = ["last", "first", "after-focused"]
var WHEN_FULL = ["add-column", "add-row", "next-workspace"]
var WORKSPACE_MODES = ["grid", "scroll", "master"]

function tomlString(value) {
    return "\"" + String(value)
        .replace(/\\/g, "\\\\")
        .replace(/"/g, "\\\"")
        .replace(/\n/g, "\\n")
        .replace(/\r/g, "\\r")
        .replace(/\t/g, "\\t")
        + "\""
}

function isMissing(value) {
    return value === undefined || value === null || value === ""
}

function toNumber(value) {
    if (typeof value === "number")
        return value
    if (typeof value === "string" && value.trim() !== "")
        return Number(value)
    return NaN
}

// Ganzzahl in [min, max]; fehlend -> fallback, ungueltig -> null (weglassen).
function intSetting(value, min, max, fallback) {
    if (isMissing(value))
        return fallback
    var n = toNumber(value)
    if (!isFinite(n))
        return null
    n = Math.round(n)
    if (n < min)
        n = min
    if (n > max)
        n = max
    return n
}

// Prozentwert in [min, max]; fehlend oder ungueltig -> fallback.
function floatSetting(value, min, max, fallback) {
    if (isMissing(value))
        return fallback
    var n = toNumber(value)
    if (!isFinite(n))
        return fallback
    if (n < min)
        n = min
    if (n > max)
        n = max
    return n
}

// Erlaubter Wert; fehlend -> fallback, ungueltig -> null (weglassen).
function enumSetting(value, allowed, fallback) {
    if (isMissing(value))
        return fallback
    var s = String(value)
    return allowed.indexOf(s) !== -1 ? s : null
}

function boolSetting(value, fallback) {
    if (isMissing(value))
        return fallback
    if (value === true || value === "true")
        return true
    if (value === false || value === "false")
        return false
    return fallback
}

// Kommaliste zu Modus-Array; ungueltige Eintraege fallen raus.
// Fehlend -> Standard, alles ungueltig -> null (Zeile weglassen).
function modeList(value, fallback) {
    if (isMissing(value)) {
        if (fallback === null)
            return null
        return fallback.split(",")
    }
    var parts = String(value).split(",")
    var out = []
    for (var i = 0; i < parts.length; i++) {
        var mode = parts[i].trim()
        if (WORKSPACE_MODES.indexOf(mode) !== -1 && out.indexOf(mode) === -1)
            out.push(mode)
    }
    return out.length > 0 ? out : null
}

// Nur [A-Za-z0-9._-] behalten; alles andere (auch Leerzeichen) faellt weg.
function outputName(value) {
    if (isMissing(value))
        return ""
    return String(value).replace(/[^A-Za-z0-9._-]/g, "")
}

function buildConfig(settings) {
    var s = settings || {}
    var sections = []

    sections.push([
        "# Erzeugt vom DMS-Plugin \"miri\" -- Aenderungen hier werden ueberschrieben.",
        "# Einstellen: DMS-Einstellungen -> Plugins -> miri."
    ].join("\n"))

    // [global]
    var globalLines = ["[global]"]
    var defaultMode = enumSetting(s.defaultWorkspaceMode, WORKSPACE_MODES, DEFAULTS.defaultWorkspaceMode)
    if (defaultMode !== null)
        globalLines.push("default_workspace_mode = " + tomlString(defaultMode))
    var modes = modeList(s.modeCycle, DEFAULTS.modeCycle)
    if (modes !== null) {
        var modeStrings = []
        for (var m = 0; m < modes.length; m++)
            modeStrings.push(tomlString(modes[m]))
        globalLines.push("mode_cycle = [" + modeStrings.join(", ") + "]")
    }
    sections.push(globalLines.join("\n"))

    // [grid]
    var gridLines = ["[grid]"]
    var maxRows = intSetting(s.maxRows, 1, 20, DEFAULTS.maxRows)
    if (maxRows !== null)
        gridLines.push("max_rows = " + maxRows)
    var maxColumns = intSetting(s.maxColumns, 1, 20, DEFAULTS.maxColumns)
    if (maxColumns !== null)
        gridLines.push("max_columns = " + maxColumns)
    var fill = enumSetting(s.fill, FILL, DEFAULTS.fill)
    if (fill !== null)
        gridLines.push("fill = " + tomlString(fill))
    var direction = enumSetting(s.direction, DIRECTION, DEFAULTS.direction)
    if (direction !== null)
        gridLines.push("direction = " + tomlString(direction))
    var newWindow = enumSetting(s.newWindow, NEW_WINDOW, DEFAULTS.newWindow)
    if (newWindow !== null)
        gridLines.push("new_window = " + tomlString(newWindow))
    var whenFull = enumSetting(s.whenFull, WHEN_FULL, DEFAULTS.whenFull)
    if (whenFull !== null)
        gridLines.push("when_full = " + tomlString(whenFull))
    var whenFullOnMove = enumSetting(s.whenFullOnMove, WHEN_FULL, DEFAULTS.whenFullOnMove)
    if (whenFullOnMove !== null)
        gridLines.push("when_full_on_move = " + tomlString(whenFullOnMove))
    sections.push(gridLines.join("\n"))

    // [grid.outputs."<name>"] -- eine Tabelle je Eintrag, nur gueltige Felder.
    var outputs = Array.isArray(s.outputs) ? s.outputs : []
    for (var i = 0; i < outputs.length; i++) {
        var entry = outputs[i] || {}
        var name = outputName(entry.output)
        if (name === "")
            continue
        var outputLines = ["[grid.outputs." + tomlString(name) + "]"]
        var oRows = intSetting(entry.maxRows, 1, 20, null)
        if (oRows !== null)
            outputLines.push("max_rows = " + oRows)
        var oColumns = intSetting(entry.maxColumns, 1, 20, null)
        if (oColumns !== null)
            outputLines.push("max_columns = " + oColumns)
        var oFill = enumSetting(entry.fill, FILL, null)
        if (oFill !== null)
            outputLines.push("fill = " + tomlString(oFill))
        var oDirection = enumSetting(entry.direction, DIRECTION, null)
        if (oDirection !== null)
            outputLines.push("direction = " + tomlString(oDirection))
        var oNewWindow = enumSetting(entry.newWindow, NEW_WINDOW, null)
        if (oNewWindow !== null)
            outputLines.push("new_window = " + tomlString(oNewWindow))
        var oWhenFull = enumSetting(entry.whenFull, WHEN_FULL, null)
        if (oWhenFull !== null)
            outputLines.push("when_full = " + tomlString(oWhenFull))
        var oWhenFullOnMove = enumSetting(entry.whenFullOnMove, WHEN_FULL, null)
        if (oWhenFullOnMove !== null)
            outputLines.push("when_full_on_move = " + tomlString(oWhenFullOnMove))
        // Eintrag ohne einziges gueltiges Feld (ausser dem Namen) faellt weg.
        if (outputLines.length > 1)
            sections.push(outputLines.join("\n"))
    }

    // [master] -- Breite immer mit einer Nachkommastelle.
    var masterLines = ["[master]"]
    var width = floatSetting(s.masterWidth, 20, 80, DEFAULTS.masterWidth)
    masterLines.push("column_width_percentage = " + width.toFixed(1))
    masterLines.push("maximize_single_window = " + (boolSetting(s.masterMaximizeSingle, DEFAULTS.masterMaximizeSingle) ? "true" : "false"))
    sections.push(masterLines.join("\n"))

    return sections.join("\n\n") + "\n"
}
