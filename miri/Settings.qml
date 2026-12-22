import QtQuick
import qs.Common
import qs.Widgets
import qs.Modules.Plugins

// Die Einstellungen werden vom Daemon als ~/.config/miri/config.toml
// geschrieben; miri liest die Datei per reload-config neu ein.
PluginSettings {
    pluginId: "miri"

    StyledText {
        width: parent.width
        text: "Grid"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Medium
        color: Theme.surfaceText
    }

    StepperSetting {
        settingKey: "maxRows"
        label: "Fenster pro Spalte"
        defaultValue: 2
        minimum: 1
        maximum: 6
    }

    StepperSetting {
        settingKey: "maxColumns"
        label: "Spalten auf dem Bildschirm"
        defaultValue: 3
        minimum: 1
        maximum: 6
    }

    SelectionSetting {
        settingKey: "fill"
        label: "Füllen"
        description: "Zeilenweise: 1 und 2 nebeneinander, 3 unter 1. Schlange: wie zeilenweise, aber jede Zeile ab der zweiten läuft von rechts nach links (3 unter 2, 4 unter 1, 5 unter 3). Spaltenweise: 1 und 2 untereinander."
        options: [
            { label: "Zeilenweise", value: "columns" },
            { label: "Schlange", value: "snake" },
            { label: "Spaltenweise", value: "rows" }
        ]
        defaultValue: "columns"
    }

    SelectionSetting {
        settingKey: "direction"
        label: "Richtung"
        options: [
            { label: "Von links", value: "left-to-right" },
            { label: "Von rechts", value: "right-to-left" }
        ]
        defaultValue: "left-to-right"
    }

    SelectionSetting {
        settingKey: "newWindow"
        label: "Neue Fenster"
        options: [
            { label: "Ans Ende", value: "last" },
            { label: "Nach vorne", value: "first" },
            { label: "Hinter das fokussierte Fenster", value: "after-focused" }
        ]
        defaultValue: "last"
    }

    SelectionSetting {
        settingKey: "whenFull"
        label: "Neue Fenster, wenn voll"
        options: [
            { label: "Weitere Spalten anhängen", value: "add-column" },
            { label: "Eine weitere Zeile (Fenster werden kürzer)", value: "add-row" },
            { label: "Auf den nächsten Workspace", value: "next-workspace" }
        ]
        defaultValue: "next-workspace"
    }

    SelectionSetting {
        settingKey: "whenFullOnMove"
        label: "Verschobene Fenster, wenn voll"
        description: "Was passiert, wenn ein Fenster per Keybind auf einen schon vollen Grid-Workspace verschoben wird."
        options: [
            { label: "Weitere Spalten anhängen", value: "add-column" },
            { label: "Eine weitere Zeile (Fenster werden kürzer)", value: "add-row" },
            { label: "Auf den nächsten Workspace", value: "next-workspace" }
        ]
        defaultValue: "add-column"
    }

    Rectangle {
        width: parent.width
        height: 1
        color: Theme.outline
        opacity: 0.3
    }

    StyledText {
        width: parent.width
        text: "Modi"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Medium
        color: Theme.surfaceText
    }

    SelectionSetting {
        settingKey: "defaultWorkspaceMode"
        label: "Neue Workspaces starten in"
        options: [
            { label: "Grid", value: "grid" },
            { label: "Scrollen", value: "scroll" },
            { label: "Master", value: "master" }
        ]
        defaultValue: "grid"
    }

    SelectionSetting {
        settingKey: "modeCycle"
        label: "Mod+J schaltet durch"
        options: [
            { label: "Grid → Scrollen", value: "grid,scroll" },
            { label: "Grid → Scrollen → Master", value: "grid,scroll,master" },
            { label: "Grid → Master", value: "grid,master" },
            { label: "Master → Scrollen", value: "master,scroll" }
        ]
        defaultValue: "grid,scroll"
    }

    Rectangle {
        width: parent.width
        height: 1
        color: Theme.outline
        opacity: 0.3
    }

    StyledText {
        width: parent.width
        text: "Master-Stack"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Medium
        color: Theme.surfaceText
    }

    SliderSetting {
        settingKey: "masterWidth"
        label: "Breite der Hauptspalte (%)"
        defaultValue: 50
        minimum: 20
        maximum: 80
    }

    ToggleSetting {
        settingKey: "masterMaximizeSingle"
        label: "Einzelnes Fenster füllt den Bildschirm"
        defaultValue: true
    }

    Rectangle {
        width: parent.width
        height: 1
        color: Theme.outline
        opacity: 0.3
    }

    StyledText {
        width: parent.width
        text: "Pro Monitor"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Medium
        color: Theme.surfaceText
    }

    ListSettingWithInput {
        settingKey: "outputs"
        label: "Abweichende Einstellungen je Monitor"
        description: "Monitor-Name wie ihn `niri msg outputs` in Klammern zeigt (z. B. eDP-1). Leere Felder übernehmen den Wert von oben."
        defaultValue: []
        fields: [
            { id: "output", label: "Monitor", placeholder: "eDP-1", width: 140, required: true },
            { id: "maxRows", label: "Fenster pro Spalte", placeholder: "–", width: 130 },
            { id: "maxColumns", label: "Spalten", placeholder: "–", width: 100 },
            { id: "fill", label: "Füllen", placeholder: "columns/snake/rows", width: 150 },
            { id: "direction", label: "Richtung", placeholder: "left-to-right/right-to-left", width: 170 },
            { id: "newWindow", label: "Neues Fenster", placeholder: "last/first/after-focused", width: 180 },
            { id: "whenFull", label: "Neu, wenn voll", placeholder: "add-column/add-row/next-workspace", width: 220 },
            { id: "whenFullOnMove", label: "Move, wenn voll", placeholder: "add-column/add-row/next-workspace", width: 220 }
        ]
    }
}
