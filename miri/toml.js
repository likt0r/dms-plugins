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
        return Number(value.trim().replace(",", "."))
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

// Optionale Dezimalzahl in [min, max]; fehlend -> fallback, ungueltig -> null (weglassen).
function optionalFloatSetting(value, min, max, fallback) {
    if (isMissing(value))
        return fallback
    var n = toNumber(value)
    if (!isFinite(n))
        return null
    if (n < min)
        n = min
    if (n > max)
        n = max
    return n
}

// Monitor-Kennung (EDID "Hersteller Modell Seriennummer", "Hersteller Modell" oder Port):
// Steuerzeichen raus, Leerzeichen zusammenziehen, sonst unveraendert erhalten.
function outputIdentifier(value) {
    if (isMissing(value))
        return ""
    return String(value)
        // control characters are exactly what is being removed here
        // eslint-disable-next-line no-control-regex
        .replace(/[\x00-\x1f\x7f]/g, " ")
        .replace(/\s+/g, " ")
        .trim()
}

/* exported buildConfig -- called from MiriDaemon.qml as Toml.buildConfig() */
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

    // [[grid.output_rules]] -- geordnete Monitor-Regeln (eindeutige EDID-Kennung, Port oder Groesse/Aufloesung).
    var outputs = Array.isArray(s.outputs) ? s.outputs : []
    for (var i = 0; i < outputs.length; i++) {
        var entry = outputs[i] || {}
        var matchLines = []
        if (entry.matchType !== "size") {
            var identifier = outputIdentifier(entry.output)
            if (identifier !== "")
                matchLines.push("output = " + tomlString(identifier))
        }
        var minW = intSetting(entry.minWidth, 1, 20000, null)
        if (minW !== null)
            matchLines.push("min_width = " + minW)
        var maxW = intSetting(entry.maxWidth, 1, 20000, null)
        if (maxW !== null)
            matchLines.push("max_width = " + maxW)
        var minH = intSetting(entry.minHeight, 1, 20000, null)
        if (minH !== null)
            matchLines.push("min_height = " + minH)
        var maxH = intSetting(entry.maxHeight, 1, 20000, null)
        if (maxH !== null)
            matchLines.push("max_height = " + maxH)
        var minDiag = optionalFloatSetting(entry.minDiagonal, 1, 200, null)
        if (minDiag !== null)
            matchLines.push("min_diagonal = " + minDiag.toFixed(1))
        var maxDiag = optionalFloatSetting(entry.maxDiagonal, 1, 200, null)
        if (maxDiag !== null)
            matchLines.push("max_diagonal = " + maxDiag.toFixed(1))
        if (matchLines.length === 0)
            continue

        var overrideLines = []
        var oRows = intSetting(entry.maxRows, 1, 20, null)
        if (oRows !== null)
            overrideLines.push("max_rows = " + oRows)
        var oColumns = intSetting(entry.maxColumns, 1, 20, null)
        if (oColumns !== null)
            overrideLines.push("max_columns = " + oColumns)
        var oFill = enumSetting(entry.fill, FILL, null)
        if (oFill !== null)
            overrideLines.push("fill = " + tomlString(oFill))
        var oDirection = enumSetting(entry.direction, DIRECTION, null)
        if (oDirection !== null)
            overrideLines.push("direction = " + tomlString(oDirection))
        var oNewWindow = enumSetting(entry.newWindow, NEW_WINDOW, null)
        if (oNewWindow !== null)
            overrideLines.push("new_window = " + tomlString(oNewWindow))
        var oWhenFull = enumSetting(entry.whenFull, WHEN_FULL, null)
        if (oWhenFull !== null)
            overrideLines.push("when_full = " + tomlString(oWhenFull))
        var oWhenFullOnMove = enumSetting(entry.whenFullOnMove, WHEN_FULL, null)
        if (oWhenFullOnMove !== null)
            overrideLines.push("when_full_on_move = " + tomlString(oWhenFullOnMove))
        // Regel ohne einziges gueltiges Feld faellt weg.
        if (overrideLines.length > 0)
            sections.push(["[[grid.output_rules]]"].concat(matchLines, overrideLines).join("\n"))
    }

    // [master] -- Breite immer mit einer Nachkommastelle.
    var masterLines = ["[master]"]
    var width = floatSetting(s.masterWidth, 20, 80, DEFAULTS.masterWidth)
    masterLines.push("column_width_percentage = " + width.toFixed(1))
    masterLines.push("maximize_single_window = " + (boolSetting(s.masterMaximizeSingle, DEFAULTS.masterMaximizeSingle) ? "true" : "false"))
    sections.push(masterLines.join("\n"))

    return sections.join("\n\n") + "\n"
}
