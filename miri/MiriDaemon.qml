import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Modules.Plugins
import "toml.js" as Toml

// Schreibt die Einstellungen aus DMS nach ~/.config/miri/config.toml und
// laesst miri sie per `miri action reload-config` neu einlesen. Die Datei
// gehoert damit DMS; von Hand hineingeschriebenes wird beim naechsten
// Speichern ueberschrieben.
PluginComponent {
    id: root

    property var popoutService: null

    // Was zuletzt erfolgreich geschrieben wurde; verhindert doppelte Writes
    // und unnoetige reload-Aufrufe.
    property string lastWritten: ""
    property string pendingText: ""
    property string writingText: ""
    property bool pendingWrite: false
    property bool pendingReload: false

    readonly property string writeScript: 'f="${XDG_CONFIG_HOME:-$HOME/.config}/miri/config.toml"; mkdir -p "$(dirname "$f")" && printf "%s" "$1" > "$f.tmp" && mv "$f.tmp" "$f"'

    Connections {
        target: root.pluginService
        enabled: root.pluginService !== null

        function onPluginDataChanged(changedId) {
            if (changedId === root.pluginId)
                debounce.restart()
        }
    }

    // Einstellungen kommen meist in Schueben (mehrere Klicks, Listeneintraege
    // anlegen/entfernen) -- erst nach kurzer Ruhe schreiben.
    Timer {
        id: debounce
        interval: 300
        repeat: false
        onTriggered: root.applySettings()
    }

    Component.onCompleted: {
        debounce.restart()
    }

    function currentSettings() {
        const service = root.pluginService
        const id = root.pluginId
        return {
            maxRows: service.loadPluginData(id, "maxRows", 2),
            maxColumns: service.loadPluginData(id, "maxColumns", 3),
            fill: service.loadPluginData(id, "fill", "columns"),
            direction: service.loadPluginData(id, "direction", "left-to-right"),
            newWindow: service.loadPluginData(id, "newWindow", "last"),
            whenFull: service.loadPluginData(id, "whenFull", "next-workspace"),
            whenFullOnMove: service.loadPluginData(id, "whenFullOnMove", "add-column"),
            defaultWorkspaceMode: service.loadPluginData(id, "defaultWorkspaceMode", "grid"),
            modeCycle: service.loadPluginData(id, "modeCycle", "grid,scroll"),
            masterWidth: service.loadPluginData(id, "masterWidth", 50),
            masterMaximizeSingle: service.loadPluginData(id, "masterMaximizeSingle", true),
            outputs: service.loadPluginData(id, "outputs", [])
        }
    }

    function applySettings() {
        if (!root.pluginService || !root.pluginId)
            return
        const text = Toml.buildConfig(root.currentSettings())
        if (text === root.lastWritten)
            return
        root.pendingText = text
        if (writeProcess.running) {
            root.pendingWrite = true
            return
        }
        root.startWrite()
    }

    function startWrite() {
        if (writeProcess.running || root.pendingText === "")
            return
        root.writingText = root.pendingText
        // Inhalt als Argument statt in das Skript interpoliert.
        writeProcess.command = ["sh", "-c", root.writeScript, "sh", root.writingText]
        writeProcess.running = true
    }

    function reloadConfig() {
        if (reloadProcess.running) {
            root.pendingReload = true
            return
        }
        reloadProcess.running = true
    }

    Process {
        id: writeProcess

        stderr: StdioCollector {
            id: writeErr
            waitForEnd: true
        }

        onExited: (exitCode) => Qt.callLater(() => {
            if (exitCode === 0) {
                root.lastWritten = root.writingText
                root.reloadConfig()
            } else {
                console.warn("[miri] config.toml konnte nicht geschrieben werden (Exit " + exitCode + ")"
                    + (writeErr.text.trim() ? ": " + writeErr.text.trim() : ""))
            }
            if (root.pendingWrite) {
                root.pendingWrite = false
                if (root.pendingText !== root.writingText)
                    root.startWrite()
            }
        })
    }

    Process {
        id: reloadProcess
        command: ["miri", "action", "reload-config"]

        stderr: StdioCollector {
            id: reloadErr
            waitForEnd: true
        }

        // Laeuft miri gerade nicht, ist reload-config ein Fehler -- der Daemon
        // holt die Datei beim naechsten Start selbst; nur ins Log damit.
        onExited: (exitCode) => Qt.callLater(() => {
            if (exitCode !== 0)
                console.warn("[miri] reload-config fehlgeschlagen (Exit " + exitCode + ")"
                    + (reloadErr.text.trim() ? ": " + reloadErr.text.trim() : ""))
            if (root.pendingReload) {
                root.pendingReload = false
                root.reloadConfig()
            }
        })
    }
}
