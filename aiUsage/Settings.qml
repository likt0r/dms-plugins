import QtQuick
import qs.Common
import qs.Widgets
import qs.Modules.Plugins

// Einstellungen von aiUsage. Zugangsdaten landen im Klartext in DMS'
// settings.json (wie bei allen Plugin-Einstellungen); die Felder sind nur
// verdeckt.
PluginSettings {
    id: root
    pluginId: "aiUsage"

    // --- Claude ----------------------------------------------------------------

    StyledText {
        width: parent.width
        text: "Claude (Anthropic)"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Medium
        color: Theme.surfaceText
    }

    ToggleSetting {
        settingKey: "anthropicEnabled"
        label: "Claude anzeigen"
        description: "Ringe: Woche außen, 5 Stunden innen. Wochenlimits einzelner Modelle stehen nur im Popout"
        defaultValue: true
    }

    SelectionSetting {
        id: anthropicSource
        settingKey: "anthropicSource"
        label: "Anmeldung"
        description: "Die Abfrage braucht den Abo-Token, den Claude Code beim Anmelden bekommt und alle paar Stunden erneuert. Ein API-Key (sk-ant-api…) reicht nicht"
        options: [
            { label: "Claude Code auf diesem Rechner", value: "local" },
            { label: "Befehl (z. B. per ssh aus einer VM)", value: "command" },
            { label: "Token eintragen", value: "token" }
        ]
        defaultValue: "local"
    }

    StringSetting {
        visible: anthropicSource.value === "command"
        settingKey: "anthropicCommand"
        label: "Befehl"
        description: "Muss die credentials-JSON von Claude Code ausgeben. Claude Code in der VM hält den Token frisch; hier läuft nichts davon. Für ssh einen Schlüssel ohne Rückfrage verwenden (BatchMode)"
        placeholder: "ssh -o BatchMode=yes devvm cat .claude/.credentials.json"
        defaultValue: ""
    }

    SecretSetting {
        visible: anthropicSource.value === "token"
        settings: root
        settingKey: "anthropicToken"
        label: "Token"
        description: "Ein OAuth-Token des Abos (sk-ant-oat…). Der normale Token läuft nach rund 8 Stunden ab; ob ein Langzeit-Token aus `claude setup-token` für diese Abfrage reicht, ist nicht geprüft"
        placeholder: "sk-ant-oat01-…"
    }

    // --- opencode Go -------------------------------------------------------------

    StyledText {
        width: parent.width
        topPadding: Theme.spacingM
        text: "opencode Go"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Medium
        color: Theme.surfaceText
    }

    ToggleSetting {
        settingKey: "opencodeGoEnabled"
        label: "opencode Go anzeigen"
        description: "Ringe: Monat außen, Woche, 5 Stunden innen"
        defaultValue: false
    }

    SecretSetting {
        settings: root
        settingKey: "opencodeGoKey"
        label: "API-Key"
        description: "Der Key aus dem opencode-Workspace, in dem Go gebucht ist (opencode.ai → Workspace → API Keys). Leer: OPENCODE_GO_API_KEY oder eine lokale opencode-Anmeldung, falls vorhanden"
        placeholder: "sk-…"
    }

    // --- Anzeige -------------------------------------------------------------------

    StyledText {
        width: parent.width
        topPadding: Theme.spacingM
        text: "Anzeige"
        font.pixelSize: Theme.fontSizeLarge
        font.weight: Font.Medium
        color: Theme.surfaceText
    }

    SelectionSetting {
        settingKey: "interval"
        label: "Abfrage alle"
        description: "Bei Fehlern wird der Abstand bis auf eine Stunde verlängert"
        options: [
            { label: "2 min", value: "120" },
            { label: "5 min", value: "300" },
            { label: "10 min", value: "600" },
            { label: "30 min", value: "1800" }
        ]
        defaultValue: "300"
    }

    SelectionSetting {
        settingKey: "pillText"
        label: "Text neben den Ringen"
        options: [
            { label: "Keiner", value: "none" },
            { label: "Höchster Wert in %", value: "peak" }
        ]
        defaultValue: "none"
    }
}
