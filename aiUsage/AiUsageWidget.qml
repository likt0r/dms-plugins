import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets
import qs.Modules.Plugins
import "Model.js" as Model

// Verbrauch der KI-Abos als konzentrische Ringe in der Bar, ein Ringstapel je
// Anbieter: das längste Limit außen (Claude: Woche, opencode Go: Monat), das
// kürzeste innen (5 Stunden). Klick öffnet die genaue Aufstellung mit
// Reset-Zeiten, Rechtsklick fragt sofort neu ab.
//
// Abgefragt wird über bin/ai-usage (je Anbieter ein Aufruf, JSON auf stdout);
// was daraus Ring und Zeile wird, steht in Model.js. Die letzte Antwort liegt
// im Plugin-State, damit die Ringe nach einem Shell-Neustart sofort da sind.
PluginComponent {
    id: root

    property var popoutService: null

    // --- Einstellungen -------------------------------------------------------

    readonly property bool anthropicEnabled: root.pluginData.anthropicEnabled ?? true
    readonly property bool goEnabled: root.pluginData.opencodeGoEnabled ?? false
    readonly property int intervalSeconds: parseInt(root.pluginData.interval ?? "300", 10) || 300
    readonly property string pillText: root.pluginData.pillText ?? "none"
    // Größe der Ringe in Prozent der Bar-Icon-Größe.
    readonly property int ringScale: Math.max(40, Math.min(100, parseInt(root.pluginData.ringScale ?? 80, 10) || 80))
    // Ab 75 % orange, ab 90 % rot -- statt der eigenen Ringfarbe.
    readonly property bool warnColors: root.pluginData.warnColors ?? true

    // Reihenfolge in Bar und Popout.
    readonly property var activeIds: {
        const ids = [];
        if (root.anthropicEnabled)
            ids.push("anthropic");
        if (root.goEnabled)
            ids.push("opencode-go");
        return ids;
    }

    // --- Zustand ---------------------------------------------------------------

    // Je Bildschirm läuft eine Instanz. Damit nicht jede selbst abfragt, liegt
    // der Zustand in PluginService.globalVars und gilt für alle; wer zuerst
    // einen Abruf startet, trägt ihn in "running" ein, die anderen warten.
    readonly property var shared: PluginService.globalVars["aiUsage"] ?? ({})
    // id -> normalisierter Anbieter (siehe Model.js)
    readonly property var providers: root.shared.providers ?? ({})
    // id -> { failures, nextAt }
    readonly property var schedule: root.shared.schedule ?? ({})
    // id -> Startzeit des laufenden Abrufs (ms)
    readonly property var running: root.shared.running ?? ({})
    property real now: Date.now()

    function setShared(name, value) {
        PluginService.setGlobalVar("aiUsage", name, value);
    }

    // Ein Abruf gilt höchstens eine Minute als laufend -- verschwindet die
    // Instanz, die ihn gestartet hat (Bildschirm abgesteckt), käme sonst nie
    // wieder einer.
    function isRunning(id) {
        const started = root.running[id];
        return !!started && Date.now() - started < 60 * 1000;
    }

    readonly property string scriptPath: {
        const base = root.pluginService?.getPluginPath?.(root.pluginId) ?? "";
        return base !== "" ? base + "/bin/ai-usage" : "";
    }

    readonly property real barIconPx: Theme.barIconSize(root.barThickness, -4,
        root.barConfig?.maximizeWidgetIcons, root.barConfig?.iconScale)

    function protokoll(text) {
        console.warn("[aiUsage] " + text);
    }

    function providerOf(id) {
        return root.providers[id] ?? null;
    }

    function displayName(id) {
        return id === "opencode-go" ? "opencode Go" : "Claude";
    }

    function severityColor(severity, accent) {
        if (root.warnColors && severity === "critical")
            return Theme.error;
        if (root.warnColors && severity === "warning")
            return Theme.warning;
        return accent;
    }

    function accentOf(id) {
        return id === "opencode-go" ? Theme.tertiary : Theme.primary;
    }

    // Eigene Farbe des Rings (Einstellungen), sonst die Theme-Farbe des
    // Anbieters. Leer heißt: Theme folgen.
    function slotColor(id, slot) {
        const custom = slot ? (root.pluginData[Model.colorKey(id, slot)] ?? "") : "";
        return custom !== "" ? custom : root.accentOf(id);
    }

    // --- Abruf -----------------------------------------------------------------

    // Zugangsdaten nur über die Umgebung, nie als Argument (sonst stünden sie
    // in `ps`). Leere Werte heißen für bin/ai-usage "nicht gesetzt".
    function environmentFor(id) {
        const d = root.pluginData;
        const env = {};
        if (id === "anthropic") {
            const source = d.anthropicSource ?? "local";
            env.AI_USAGE_CLAUDE_COMMAND = source === "command" ? (d.anthropicCommand ?? "") : "";
            env.AI_USAGE_ANTHROPIC_TOKEN = source === "token" ? (d.anthropicToken ?? "") : "";
        } else if (id === "opencode-go") {
            env.AI_USAGE_OPENCODE_KEY = d.opencodeGoKey ?? "";
        }
        return env;
    }

    function refresh(id, force) {
        if (root.scriptPath === "" || root.isRunning(id))
            return;
        const s = root.schedule[id];
        if (!force && s && s.nextAt > Date.now())
            return;
        const r = Object.assign({}, root.running);
        r[id] = Date.now();
        root.setShared("running", r);
        fetcher.createObject(root, {
            providerId: id,
            command: [root.scriptPath, id],
            environment: root.environmentFor(id)
        });
    }

    function refreshAll(force) {
        for (const id of root.activeIds)
            root.refresh(id, force);
    }

    function accept(id, stdout, exitCode) {
        const r = Object.assign({}, root.running);
        delete r[id];
        root.setShared("running", r);

        let raw = null;
        try {
            raw = JSON.parse(stdout);
        } catch (e) {
            raw = {
                provider: id,
                error: exitCode === 0 ? "Antwort von ai-usage nicht lesbar" : "ai-usage endete mit Code " + exitCode,
                errorKind: "parse"
            };
        }
        const next = Model.normalize(raw);
        const merged = Model.merge(root.providerOf(id), next);
        const all = Object.assign({}, root.providers);
        all[id] = merged;
        root.setShared("providers", all);

        const prev = root.schedule[id] ?? { failures: 0 };
        const failures = next.error ? prev.failures + 1 : 0;
        const sched = Object.assign({}, root.schedule);
        sched[id] = {
            failures: failures,
            nextAt: Date.now() + Model.nextDelay(root.intervalSeconds, failures) * 1000
        };
        root.setShared("schedule", sched);

        if (next.error)
            root.protokoll(id + ": " + next.errorKind + ": " + next.error);
        root.pluginService?.savePluginState(root.pluginId, "providers", root.providers);
    }

    Component {
        id: fetcher

        Process {
            id: proc

            property string providerId: ""

            running: true
            stdout: StdioCollector {
                id: out
                waitForEnd: true
            }
            onExited: exitCode => {
                // exited und streamFinished kommen in keiner festen Reihenfolge.
                Qt.callLater(() => {
                    root.accept(proc.providerId, out.text, exitCode);
                    proc.destroy();
                });
            }
        }
    }

    // Prüft jede Minute, ob ein Anbieter fällig ist (Intervall bzw. Backoff),
    // und hält "now" für Restzeiten und abgelaufene Fenster aktuell.
    Timer {
        interval: 60 * 1000
        running: true
        repeat: true
        triggeredOnStart: false
        onTriggered: {
            root.now = Date.now();
            root.refreshAll(false);
        }
    }

    // Neu abfragen nur, wenn sich Anbieter oder Zugangsdaten ändern -- nicht
    // bei Farbe, Größe oder Intervall.
    readonly property string fetchConfig: JSON.stringify(root.activeIds.map(id => [id, root.environmentFor(id)]))
    onFetchConfigChanged: Qt.callLater(() => root.refreshAll(true))

    Component.onCompleted: {
        if (root.shared.providers === undefined) {
            const cached = root.pluginService?.loadPluginState(root.pluginId, "providers", {}) ?? {};
            root.setShared("providers", cached || {});
        }
        Qt.callLater(() => root.refreshAll(true));
    }

    // Steuerung und Test von außen:
    //   dms ipc call aiUsage refresh   fragt alle Anbieter sofort ab
    //   dms ipc call aiUsage status    eine Zeile je Anbieter
    //   dms ipc call aiUsage open      öffnet das Popout
    IpcHandler {
        target: "aiUsage"

        function refresh(): string {
            root.refreshAll(true);
            return "ok";
        }

        // Popout an der Pille öffnen (zum Prüfen ohne Maus).
        function open(): string {
            root.triggerPopout();
            return "ok";
        }

        function status(): string {
            const t = Date.now();
            return root.activeIds.map(id => {
                const p = root.providerOf(id);
                if (!p)
                    return id + ": noch keine Daten";
                const limits = (p.limits || []).map(l => l.label + (l.detail ? " " + l.detail : "") + " "
                    + Model.formatPercent(Model.effectivePercent(l, t))).join(", ");
                return id + ": " + (limits || "-") + (p.error ? " [" + p.error + "]" : "");
            }).join("\n");
        }
    }

    function openSettings() {
        Quickshell.execDetached(["dms", "ipc", "call", "settings", "openWith", "plugins"]);
    }

    pillRightClickAction: () => root.refreshAll(true)

    popoutWidth: 400

    // --- Bausteine (Inline-Komponenten gehören ins Wurzelobjekt) ---------------

    // Konzentrische Ringe eines Anbieters, längstes Limit außen.
    component RingStack: Item {
        id: stack

        property string providerId: ""
        property real size: Math.round(root.barIconPx * root.ringScale / 100)
        property real stroke: Math.max(1.5, size * 0.1)
        property real gap: Math.max(1, size * 0.05)
        property bool animated: true
        readonly property var provider: root.providerOf(providerId)
        readonly property var ringList: Model.rings(provider, root.now)
        readonly property bool stale: !!provider && !!provider.error

        implicitWidth: size
        implicitHeight: size
        opacity: stale ? 0.55 : 1

        // Noch keine Daten: ein leerer Ring als Platzhalter.
        DRingGauge {
            anchors.centerIn: parent
            visible: stack.ringList.length === 0
            width: stack.size
            height: width
            value: 0
            strokeWidth: stack.stroke
        }

        Repeater {
            model: stack.ringList

            DRingGauge {
                required property var modelData
                required property int index

                anchors.centerIn: parent
                width: stack.size - index * 2 * (stack.stroke + stack.gap)
                height: width
                value: modelData.percent === null ? 0 : modelData.percent / 100
                strokeWidth: stack.stroke
                ringColor: root.severityColor(modelData.severity, root.slotColor(stack.providerId, modelData.slot))
                animated: stack.animated
            }
        }
    }

    component LimitRow: Column {
        id: row

        property var limit: null
        property color accent: Theme.primary
        readonly property real pct: Model.effectivePercent(limit, root.now) ?? 0

        width: parent.width
        spacing: Theme.spacingXXS

        Item {
            width: parent.width
            height: rowLabel.implicitHeight

            StyledText {
                id: rowLabel
                anchors.left: parent.left
                text: row.limit.label + (row.limit.detail ? " · " + row.limit.detail : "")
                font.pixelSize: Theme.fontSizeMedium
                color: Theme.surfaceText
            }

            StyledText {
                anchors.right: parent.right
                text: Model.formatPercent(Model.effectivePercent(row.limit, root.now))
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Font.Medium
                color: root.severityColor(Model.severity(row.pct), Theme.surfaceText)
            }
        }

        Rectangle {
            width: parent.width
            height: Theme.spacingXS
            radius: height / 2
            color: Theme.withAlpha(Theme.surfaceText, 0.12)

            Rectangle {
                width: parent.width * Math.min(1, row.pct / 100)
                height: parent.height
                radius: parent.radius
                color: root.severityColor(Model.severity(row.pct), row.accent)

                Behavior on width {
                    NumberAnimation { duration: Theme.shortDuration }
                }
            }
        }

        StyledText {
            text: Model.describeReset(row.limit.resetsAt, root.now)
            visible: text !== ""
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
        }
    }

    // --- Popout ----------------------------------------------------------------

    popoutContent: Component {
        PopoutComponent {
            id: popout

            headerText: "KI-Nutzung"
            detailsText: root.activeIds.length === 0 ? "Kein Anbieter eingeschaltet" : ""
            showCloseButton: true

            Connections {
                target: popout.parentPopout
                function onShouldBeVisibleChanged() {
                    if (popout.parentPopout.shouldBeVisible) {
                        root.now = Date.now();
                        root.refreshAll(false);
                    }
                }
            }

            headerActions: Component {
                Row {
                    spacing: Theme.spacingXS

                    DActionButton {
                        iconName: "refresh"
                        tooltipText: "Jetzt abfragen"
                        onClicked: root.refreshAll(true)
                    }

                    DActionButton {
                        iconName: "settings"
                        tooltipText: "Einstellungen"
                        onClicked: {
                            if (popout.closePopout)
                                popout.closePopout();
                            root.openSettings();
                        }
                    }
                }
            }

            Column {
                width: parent.width
                spacing: Theme.spacingM
                topPadding: Theme.spacingS

                StyledText {
                    visible: root.activeIds.length === 0
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: "In den Einstellungen Claude oder opencode Go einschalten."
                    color: Theme.surfaceVariantText
                }

                Repeater {
                    model: root.activeIds

                    DCard {
                        id: card

                        required property string modelData
                        readonly property var provider: root.providerOf(modelData)
                        readonly property bool busy: root.isRunning(modelData)

                        width: parent.width
                        height: cardBody.implicitHeight + pad * 2

                        Column {
                            id: cardBody
                            width: parent.width
                            spacing: Theme.spacingM

                            Row {
                                width: parent.width
                                spacing: Theme.spacingM

                                RingStack {
                                    id: bigRings
                                    providerId: card.modelData
                                    size: Theme.iconButtonSize + Theme.spacingM
                                    stroke: Theme.spacingXS
                                    gap: Theme.spacingXXS
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Column {
                                    width: parent.width - bigRings.width - parent.spacing
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: Theme.spacingXXS

                                    StyledText {
                                        width: parent.width
                                        text: root.displayName(card.modelData)
                                            + (card.provider && card.provider.plan ? "  ·  " + card.provider.plan : "")
                                        font.pixelSize: Theme.fontSizeLarge
                                        font.weight: Font.Medium
                                        color: Theme.surfaceText
                                        elide: Text.ElideRight
                                    }

                                    StyledText {
                                        width: parent.width
                                        text: card.busy ? "Fragt ab …"
                                            : card.provider ? "Stand " + Model.describeAge(card.provider.fetchedAt, root.now)
                                            : "Noch keine Daten"
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceVariantText
                                    }
                                }
                            }

                            StyledText {
                                visible: !!card.provider && !!card.provider.error
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: card.provider ? card.provider.error : ""
                                font.pixelSize: Theme.fontSizeSmall
                                color: card.provider && card.provider.errorKind === "network" ? Theme.warning : Theme.error
                            }

                            Repeater {
                                model: card.provider ? card.provider.limits : []

                                LimitRow {
                                    required property var modelData
                                    limit: modelData
                                    accent: root.slotColor(card.modelData, modelData.slot)
                                }
                            }

                            StyledText {
                                visible: !!card.provider && !!card.provider.extra
                                width: parent.width
                                wrapMode: Text.WordWrap
                                text: {
                                    const e = card.provider ? card.provider.extra : null;
                                    if (!e)
                                        return "";
                                    const amount = e.used !== null && e.limit !== null
                                        ? " (" + e.used + " / " + e.limit + " " + e.currency + ")" : "";
                                    return "Zusatz-Guthaben: " + Model.formatPercent(e.percent) + amount;
                                }
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceVariantText
                            }
                        }
                    }
                }
            }
        }
    }

    // --- Bar ---------------------------------------------------------------------

    horizontalBarPill: Component {
        Row {
            spacing: Theme.spacingS

            Repeater {
                model: root.activeIds

                Row {
                    required property string modelData
                    spacing: Theme.spacingXS
                    anchors.verticalCenter: parent.verticalCenter

                    RingStack {
                        providerId: parent.modelData
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    StyledText {
                        visible: root.pillText === "peak"
                        anchors.verticalCenter: parent.verticalCenter
                        text: {
                            const p = Model.peak(root.providerOf(parent.modelData), root.now);
                            return p === null ? "–" : Math.round(p) + "%";
                        }
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.widgetTextColor
                    }
                }
            }

            DIcon {
                visible: root.activeIds.length === 0
                name: "token"
                size: root.barIconPx
                color: Theme.widgetTextColor
            }
        }
    }

    verticalBarPill: Component {
        Column {
            spacing: Theme.spacingS

            Repeater {
                model: root.activeIds

                RingStack {
                    required property string modelData
                    providerId: modelData
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }

            DIcon {
                visible: root.activeIds.length === 0
                name: "token"
                size: root.barIconPx
                color: Theme.widgetTextColor
            }
        }
    }
}
