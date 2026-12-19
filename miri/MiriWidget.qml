import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Widgets
import qs.Modules.Plugins

// Anzeige des Fenster-Layouts (grid/scroll/master) des fokussierten
// Workspaces. Der Modus kommt live aus `miri get focused-workspace-mode
// --watch`; ein Klick schaltet den Workspace per miri action weiter.
PluginComponent {
    id: root

    property var popoutService: null

    // "grid", "scroll", "master" oder "" (kein Workspace / miri laeuft nicht)
    property string mode: ""

    readonly property bool dimmed: root.mode === ""
    readonly property real barIconPx: Theme.barIconSize(root.barThickness, -4,
        root.barConfig?.maximizeWidgetIcons, root.barConfig?.iconScale)
    readonly property real barTextPx: Theme.barTextSize(root.barThickness,
        root.barConfig?.fontScale, root.barConfig?.maximizeWidgetText)

    readonly property string iconName: {
        switch (root.mode) {
        case "grid":
            return "grid_view"
        case "scroll":
            return "view_column"
        case "master":
            return "vertical_split"
        default:
            return "grid_off"
        }
    }

    readonly property string label: {
        switch (root.mode) {
        case "grid":
            return "Grid"
        case "scroll":
            return "Scrollen"
        case "master":
            return "Master"
        default:
            return "–"
        }
    }

    Process {
        id: watchProcess
        command: ["miri", "get", "focused-workspace-mode", "--watch"]
        running: true

        stdout: SplitParser {
            onRead: line => {
                const value = String(line).trim()
                root.mode = (value === "grid" || value === "scroll" || value === "master")
                    ? value : ""
            }
        }

        stderr: StdioCollector {
            waitForEnd: true
        }

        // Dienst weg: Anzeige leeren und spaeter neu verbinden -- miri kann
        // per systemd oder von Hand neu starten.
        onExited: (exitCode, exitStatus) => {
            root.mode = ""
            restartTimer.restart()
        }
    }

    Timer {
        id: restartTimer
        interval: 3000
        repeat: false
        onTriggered: {
            if (!watchProcess.running)
                watchProcess.running = true
        }
    }

    pillClickAction: () => Quickshell.execDetached(["miri", "action", "cycle-focused-workspace-mode"])

    horizontalBarPill: Component {
        Row {
            spacing: Theme.spacingXS
            opacity: root.dimmed ? 0.45 : 1

            DankIcon {
                name: root.iconName
                size: root.barIconPx
                color: Theme.widgetTextColor
                anchors.verticalCenter: parent.verticalCenter
            }

            StyledText {
                text: root.label
                color: Theme.widgetTextColor
                font.pixelSize: root.barTextPx
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    verticalBarPill: Component {
        DankIcon {
            name: root.iconName
            size: root.barIconPx
            color: Theme.widgetTextColor
            opacity: root.dimmed ? 0.45 : 1
        }
    }
}
