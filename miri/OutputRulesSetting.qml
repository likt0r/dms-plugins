import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets

// Pro-Monitor-Regeln fuer das miri-Grid:
// - Bestimmter Monitor: eindeutig ueber EDID (Hersteller + Modell + Seriennummer),
//   unabhaengig vom Anschluss-Port (DP-7 / DP-9 / HDMI ...); Port-Name bleibt moeglich.
// - Nach Aufloesung / Groesse: logische Breite/Hoehe in px und/oder Diagonale in Zoll.
// Jede Regel ist eine klappbare Karte mit Dropdowns statt Rohtext-Feldern.
Column {
    id: root

    required property string settingKey
    required property string label
    property string description: ""
    property var defaultValue: []

    property var items: []
    property int expandedIndex: -1
    property bool _loaded: false

    width: parent ? parent.width : 0
    spacing: Theme.spacingM

    readonly property var matchTypeOptions: [
        { label: "Bestimmter Monitor", value: "output" },
        { label: "Auflösung / Größe", value: "size" }
    ]

    readonly property var countOptions: [
        { label: "Standard", value: "" },
        { label: "1", value: "1" },
        { label: "2", value: "2" },
        { label: "3", value: "3" },
        { label: "4", value: "4" },
        { label: "5", value: "5" },
        { label: "6", value: "6" }
    ]

    readonly property var fillOptions: [
        { label: "Standard", value: "" },
        { label: "Zeilenweise", value: "columns" },
        { label: "Schlange", value: "snake" },
        { label: "Spaltenweise", value: "rows" }
    ]

    readonly property var directionOptions: [
        { label: "Standard", value: "" },
        { label: "Von links", value: "left-to-right" },
        { label: "Von rechts", value: "right-to-left" }
    ]

    readonly property var newWindowOptions: [
        { label: "Standard", value: "" },
        { label: "Ans Ende", value: "last" },
        { label: "Nach vorne", value: "first" },
        { label: "Hinter das fokussierte Fenster", value: "after-focused" }
    ]

    readonly property var whenFullOptions: [
        { label: "Standard", value: "" },
        { label: "Weitere Spalten anhängen", value: "add-column" },
        { label: "Eine weitere Zeile", value: "add-row" },
        { label: "Auf den nächsten Workspace", value: "next-workspace" }
    ]

    // Erkannte Monitore aus NiriService.outputs (inkl. aktuell deaktivierter wie eDP-1).
    readonly property var detectedOutputs: {
        const raw = NiriService.outputs || ({});
        const list = [];
        for (const port in raw) {
            const o = raw[port];
            if (!o)
                continue;
            const make = (o.make || "").trim();
            const model = (o.model || "").trim();
            const rawSerial = (o.serial || "").trim();
            const serial = (rawSerial && rawSerial.toLowerCase() !== "unknown") ? rawSerial : "";
            const makeModel = [make, model].filter(Boolean).join(" ");
            const stableId = serial
                ? (makeModel ? (makeModel + " " + serial) : serial)
                : (makeModel || port);
            const niriDesc = makeModel ? (makeModel + " " + (serial || "Unknown")) : port;

            let width = 0;
            let height = 0;
            if (o.logical && o.logical.width > 0 && o.logical.height > 0) {
                width = o.logical.width;
                height = o.logical.height;
            } else if (Array.isArray(o.modes) && o.modes.length > 0) {
                const mode = (o.current_mode !== null && o.current_mode !== undefined && o.modes[o.current_mode])
                    || o.modes.find(m => m && m.is_preferred)
                    || o.modes[0];
                if (mode) {
                    width = mode.width || 0;
                    height = mode.height || 0;
                }
            }

            let diagonal = 0;
            if (Array.isArray(o.physical_size) && o.physical_size[0] > 0 && o.physical_size[1] > 0) {
                diagonal = Math.hypot(o.physical_size[0], o.physical_size[1]) / 25.4;
            }

            const isInternal = /^(eDP|LVDS|DSI)/i.test(port);
            const parts = [];
            if (width > 0 && height > 0)
                parts.push(width + "×" + height);
            if (diagonal > 0)
                parts.push(diagonal.toFixed(1).replace(".", ",") + "″");
            parts.push(port);

            list.push({
                port: port,
                make: make,
                model: model,
                serial: serial,
                makeModel: makeModel,
                stableId: stableId,
                niriDesc: niriDesc,
                width: width,
                height: height,
                diagonal: diagonal,
                isInternal: isInternal,
                displayName: makeModel || port,
                specs: parts.join(" · "),
                buttonLabel: (makeModel || port) + (width > 0 ? (" (" + width + "×" + height + (diagonal > 0 ? (", " + Math.round(diagonal) + "″") : "") + ")") : "") + " [" + port + "]"
            });
        }
        list.sort((a, b) => {
            if (a.isInternal !== b.isInternal)
                return a.isInternal ? 1 : -1;
            return a.displayName.localeCompare(b.displayName);
        });
        return list;
    }

    Component.onCompleted: {
        loadValue();
        if (NiriService.fetchOutputs)
            NiriService.fetchOutputs();
    }

    function findSettings() {
        let item = root.parent;
        while (item) {
            if (item.saveValue !== undefined && item.loadValue !== undefined)
                return item;
            item = item.parent;
        }
        return null;
    }

    function normalizeText(value) {
        return String(value || "").replace(/\s+/g, " ").trim().toLowerCase();
    }

    function parseNum(value) {
        if (value === undefined || value === null || value === "")
            return NaN;
        const n = Number(String(value).trim().replace(",", "."));
        return isFinite(n) ? n : NaN;
    }

    function inferMatchType(rule) {
        if (!rule)
            return "output";
        if (rule.matchType === "size")
            return "size";
        if (rule.matchType === "output")
            return "output";
        const hasOutput = String(rule.output || "").trim() !== "";
        const hasSize = !isNaN(parseNum(rule.minWidth)) || !isNaN(parseNum(rule.maxWidth))
            || !isNaN(parseNum(rule.minHeight)) || !isNaN(parseNum(rule.maxHeight))
            || !isNaN(parseNum(rule.minDiagonal)) || !isNaN(parseNum(rule.maxDiagonal));
        return (!hasOutput && hasSize) ? "size" : "output";
    }

    function hasAnyOverride(rule) {
        if (!rule)
            return false;
        return (rule.maxRows !== undefined && rule.maxRows !== "")
            || (rule.maxColumns !== undefined && rule.maxColumns !== "")
            || !!rule.fill
            || !!rule.direction
            || !!rule.newWindow
            || !!rule.whenFull
            || !!rule.whenFullOnMove;
    }

    function loadValue() {
        const settings = findSettings();
        if (!settings)
            return;
        const loaded = settings.loadValue(root.settingKey, root.defaultValue);
        const next = Array.isArray(loaded) ? loaded : [];
        const firstLoad = !root._loaded;
        if (JSON.stringify(next) !== JSON.stringify(root.items)) {
            root.items = next;
            if (root.expandedIndex >= next.length)
                root.expandedIndex = next.length - 1;
        }
        if (firstLoad && root.expandedIndex === -1 && next.length > 0) {
            const incompleteIdx = next.findIndex(r => !hasAnyOverride(r));
            if (incompleteIdx !== -1)
                root.expandedIndex = incompleteIdx;
        }
        root._loaded = true;
    }

    function saveItems(next) {
        root.items = next;
        const settings = findSettings();
        if (settings)
            settings.saveValue(root.settingKey, next);
    }

    function updateRule(index, patch) {
        if (index < 0 || index >= root.items.length)
            return;
        const next = root.items.slice();
        const merged = Object.assign({}, next[index] || {});
        for (const k in patch) {
            const val = patch[k];
            if (val === undefined || val === null || val === "")
                delete merged[k];
            else
                merged[k] = val;
        }
        next[index] = merged;
        saveItems(next);
    }

    function addMonitorRule() {
        // Bevorzugt den ersten erkannten Monitor, fuer den noch keine Regel existiert.
        let preset = "";
        for (let i = 0; i < root.detectedOutputs.length; i++) {
            const cand = root.detectedOutputs[i];
            const already = root.items.some(r => matchesOutputPattern(r.output, cand));
            if (!already) {
                preset = cand.stableId;
                break;
            }
        }
        if (preset === "" && root.detectedOutputs.length > 0)
            preset = root.detectedOutputs[0].stableId;

        const next = root.items.concat([{ matchType: "output", output: preset }]);
        root.expandedIndex = next.length - 1;
        saveItems(next);
    }

    function addSizeRule() {
        const next = root.items.concat([{ matchType: "size" }]);
        root.expandedIndex = next.length - 1;
        saveItems(next);
    }

    function removeRule(index) {
        if (index < 0 || index >= root.items.length)
            return;
        const next = root.items.slice();
        next.splice(index, 1);
        if (root.expandedIndex === index)
            root.expandedIndex = -1;
        else if (root.expandedIndex > index)
            root.expandedIndex -= 1;
        saveItems(next);
    }

    function matchesOutputPattern(pattern, detected) {
        const p = normalizeText(pattern);
        if (!p || !detected)
            return false;
        return p === normalizeText(detected.stableId)
            || p === normalizeText(detected.niriDesc)
            || p === normalizeText(detected.makeModel)
            || p === normalizeText(detected.port);
    }

    function matchingOutputsForRule(rule) {
        if (!rule)
            return [];
        const mode = inferMatchType(rule);
        if (mode === "output") {
            return root.detectedOutputs.filter(o => matchesOutputPattern(rule.output, o));
        }
        const minW = parseNum(rule.minWidth);
        const maxW = parseNum(rule.maxWidth);
        const minH = parseNum(rule.minHeight);
        const maxH = parseNum(rule.maxHeight);
        const minD = parseNum(rule.minDiagonal);
        const maxD = parseNum(rule.maxDiagonal);
        const hasRes = !isNaN(minW) || !isNaN(maxW) || !isNaN(minH) || !isNaN(maxH);
        const hasDiag = !isNaN(minD) || !isNaN(maxD);
        if (!hasRes && !hasDiag)
            return [];
        return root.detectedOutputs.filter(o => {
            if (hasRes) {
                if (!o.width || !o.height)
                    return false;
                if (!isNaN(minW) && o.width < minW)
                    return false;
                if (!isNaN(maxW) && o.width > maxW)
                    return false;
                if (!isNaN(minH) && o.height < minH)
                    return false;
                if (!isNaN(maxH) && o.height > maxH)
                    return false;
            }
            if (hasDiag) {
                if (!o.diagonal)
                    return false;
                if (!isNaN(minD) && o.diagonal + 0.05 < minD)
                    return false;
                if (!isNaN(maxD) && o.diagonal - 0.05 > maxD)
                    return false;
            }
            return true;
        });
    }

    function optionLabels(options) {
        return options.map(o => o.label);
    }

    function labelForValue(options, value) {
        const v = (value === undefined || value === null) ? "" : String(value);
        const hit = options.find(o => o.value === v);
        return hit ? hit.label : options[0].label;
    }

    function valueForLabel(options, label) {
        const hit = options.find(o => o.label === label);
        return hit ? hit.value : "";
    }

    function formatRange(name, minVal, maxVal, unit) {
        const hasMin = !isNaN(parseNum(minVal));
        const hasMax = !isNaN(parseNum(maxVal));
        if (hasMin && hasMax)
            return name + " " + String(minVal).trim() + "–" + String(maxVal).trim() + unit;
        if (hasMin)
            return name + " ≥ " + String(minVal).trim() + unit;
        if (hasMax)
            return name + " ≤ " + String(maxVal).trim() + unit;
        return "";
    }

    function ruleTitle(rule) {
        if (!rule)
            return "Neue Regel";
        if (inferMatchType(rule) === "size") {
            const parts = [
                formatRange("Breite", rule.minWidth, rule.maxWidth, " px"),
                formatRange("Höhe", rule.minHeight, rule.maxHeight, " px"),
                formatRange("Diagonale", rule.minDiagonal, rule.maxDiagonal, "″")
            ].filter(Boolean);
            return parts.length > 0 ? parts.join(" · ") : "Auflösung / Größe (unvollständig)";
        }
        const id = String(rule.output || "").trim();
        if (!id)
            return "Monitor (noch nicht gewählt)";
        const matched = root.detectedOutputs.find(o => matchesOutputPattern(id, o));
        if (matched && normalizeText(id) === normalizeText(matched.port))
            return matched.displayName + " (über Port " + matched.port + ")";
        if (matched && matched.serial && normalizeText(id) === normalizeText(matched.stableId))
            return matched.displayName;
        return id;
    }

    function ruleOverridesSummary(rule) {
        if (!rule)
            return "";
        const parts = [];
        if (rule.maxRows !== undefined && rule.maxRows !== "")
            parts.push("Zeilen: " + rule.maxRows);
        if (rule.maxColumns !== undefined && rule.maxColumns !== "")
            parts.push("Spalten: " + rule.maxColumns);
        if (rule.fill)
            parts.push("Füllen: " + labelForValue(root.fillOptions, rule.fill));
        if (rule.direction)
            parts.push("Richtung: " + labelForValue(root.directionOptions, rule.direction));
        if (rule.newWindow)
            parts.push("Neu: " + labelForValue(root.newWindowOptions, rule.newWindow));
        if (rule.whenFull)
            parts.push("Voll: " + labelForValue(root.whenFullOptions, rule.whenFull));
        if (rule.whenFullOnMove)
            parts.push("Move: " + labelForValue(root.whenFullOptions, rule.whenFullOnMove));
        return parts.length > 0 ? parts.join(" · ") : "Noch keine Abweichungen gesetzt";
    }

    function ruleStatusLine(rule) {
        const matches = matchingOutputsForRule(rule);
        if (inferMatchType(rule) === "size") {
            if (matches.length === 0)
                return "Passt aktuell auf keinen angeschlossenen Monitor";
            return "Passt aktuell auf: " + matches.map(m => m.displayName + " (" + m.specs + ")").join(", ");
        }
        if (!rule || !String(rule.output || "").trim())
            return "";
        if (matches.length === 0)
            return "Aktuell nicht angeschlossen";
        return "Aktiv: " + matches.map(m => m.specs).join(", ");
    }

    function portUpgradeCandidate(rule) {
        if (!rule || inferMatchType(rule) !== "output")
            return null;
        const p = normalizeText(rule.output);
        if (!p)
            return null;
        const hit = root.detectedOutputs.find(o => normalizeText(o.port) === p && normalizeText(o.stableId) !== p);
        return hit || null;
    }

    Column {
        width: parent.width
        spacing: Theme.spacingXS

        StyledText {
            width: parent.width
            text: root.label
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Theme.fontWeightMedium
            color: Theme.surfaceText
            wrapMode: Text.WordWrap
        }

        StyledText {
            width: parent.width
            text: root.description
            visible: text !== ""
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            wrapMode: Text.WordWrap
        }
    }

    // Kartenliste bestehender Monitor-Regeln
    Column {
        width: parent.width
        spacing: Theme.spacingS

        Repeater {
            model: root.items.length

            StyledRect {
                id: card
                required property int index
                readonly property var rule: root.items[index] || ({})
                readonly property bool isExpanded: root.expandedIndex === index
                readonly property string mode: root.inferMatchType(rule)
                readonly property var upgradeTarget: root.portUpgradeCandidate(rule)
                readonly property var liveMatches: root.matchingOutputsForRule(rule)

                width: parent.width
                implicitHeight: cardContent.implicitHeight + Theme.spacingM * 2
                height: implicitHeight
                radius: Theme.cornerRadius
                color: cardHeaderArea.containsMouse && !card.isExpanded
                    ? Theme.surfaceHover
                    : Theme.chipSurfaceNested
                border.width: 1
                border.color: card.isExpanded ? Theme.primary : Theme.outlineVariant

                Column {
                    id: cardContent
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.spacingM
                    spacing: Theme.spacingS

                    // Kopfzeile: Titel, Zusammenfassung, Bearbeiten & Entfernen
                    Item {
                        width: parent.width
                        implicitHeight: Math.max(headerTexts.implicitHeight, headerActions.implicitHeight)
                        height: implicitHeight

                        MouseArea {
                            id: cardHeaderArea
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.right: headerActions.left
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.expandedIndex = card.isExpanded ? -1 : card.index
                        }

                        DIcon {
                            id: ruleIcon
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            size: Theme.iconSize
                            color: card.liveMatches.length > 0 ? Theme.primary : Theme.surfaceVariantText
                            name: {
                                if (card.mode === "size")
                                    return "aspect_ratio";
                                const hit = card.liveMatches[0];
                                return (hit && hit.isInternal) ? "laptop" : "monitor";
                            }
                        }

                        Column {
                            id: headerTexts
                            anchors.left: ruleIcon.right
                            anchors.leftMargin: Theme.spacingS
                            anchors.right: headerActions.left
                            anchors.rightMargin: Theme.spacingS
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2

                            StyledText {
                                width: parent.width
                                text: root.ruleTitle(card.rule)
                                font.pixelSize: Theme.fontSizeMedium
                                font.weight: Theme.fontWeightMedium
                                color: Theme.surfaceText
                                wrapMode: Text.WordWrap
                            }

                            StyledText {
                                width: parent.width
                                text: root.ruleOverridesSummary(card.rule)
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceVariantText
                                wrapMode: Text.WordWrap
                            }

                            StyledText {
                                width: parent.width
                                visible: !card.isExpanded && text !== ""
                                text: root.ruleStatusLine(card.rule)
                                font.pixelSize: Theme.fontSizeSmall
                                color: card.liveMatches.length > 0 ? Theme.primary : Theme.surfaceVariantText
                                opacity: 0.85
                                wrapMode: Text.WordWrap
                            }
                        }

                        Row {
                            id: headerActions
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.spacingXS

                            DButton {
                                anchors.verticalCenter: parent.verticalCenter
                                iconName: card.isExpanded ? "expand_less" : "edit"
                                text: card.isExpanded ? "Fertig" : "Bearbeiten"
                                backgroundColor: card.isExpanded ? Theme.primary : Theme.chipSurface
                                textColor: card.isExpanded ? Theme.primaryText : Theme.surfaceText
                                onClicked: root.expandedIndex = card.isExpanded ? -1 : card.index
                            }

                            DActionButton {
                                anchors.verticalCenter: parent.verticalCenter
                                iconName: "delete"
                                iconColor: Theme.error
                                tooltipText: "Entfernen"
                                onClicked: root.removeRule(card.index)
                            }
                        }
                    }

                    // Ausgeklappter Editor
                    Column {
                        width: parent.width
                        visible: card.isExpanded
                        spacing: Theme.spacingS

                        Rectangle {
                            width: parent.width
                            height: 1
                            color: Theme.outline
                            opacity: 0.25
                        }

                        DDropdown {
                            width: parent.width
                            downKeyOpens: false
                            backgroundColor: Theme.chipSurface
                            dropdownWidth: 200
                            popupWidth: 220
                            text: "Erkennung"
                            currentValue: root.labelForValue(root.matchTypeOptions, card.mode)
                            options: root.optionLabels(root.matchTypeOptions)
                            onValueChanged: newLabel => {
                                const nextMode = root.valueForLabel(root.matchTypeOptions, newLabel);
                                if (nextMode === card.mode)
                                    return;
                                if (nextMode === "size") {
                                    root.updateRule(card.index, { matchType: "size", output: "" });
                                } else {
                                    root.updateRule(card.index, {
                                        matchType: "output",
                                        minWidth: "",
                                        maxWidth: "",
                                        minHeight: "",
                                        maxHeight: "",
                                        minDiagonal: "",
                                        maxDiagonal: ""
                                    });
                                }
                            }
                        }

                        // --- Modus: Bestimmter Monitor ---
                        Column {
                            width: parent.width
                            visible: card.mode === "output"
                            spacing: Theme.spacingS

                            Item {
                                width: parent.width
                                implicitHeight: Math.max(detectedLabel.implicitHeight, refreshBtn.implicitHeight)
                                height: implicitHeight

                                StyledText {
                                    id: detectedLabel
                                    anchors.left: parent.left
                                    anchors.right: refreshBtn.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.detectedOutputs.length > 0
                                        ? "Angeschlossene Monitore (klicken für eindeutige Kennung)"
                                        : "Keine Monitore von niri erkannt"
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceVariantText
                                    wrapMode: Text.WordWrap
                                }

                                DActionButton {
                                    id: refreshBtn
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    iconName: "refresh"
                                    tooltipText: "Monitore neu einlesen"
                                    onClicked: {
                                        if (NiriService.fetchOutputs)
                                            NiriService.fetchOutputs();
                                    }
                                }
                            }

                            Flow {
                                width: parent.width
                                visible: root.detectedOutputs.length > 0
                                spacing: Theme.spacingXS

                                Repeater {
                                    model: root.detectedOutputs

                                    DButton {
                                        required property var modelData
                                        readonly property bool selected: root.normalizeText(card.rule.output) === root.normalizeText(modelData.stableId)

                                        text: modelData.buttonLabel
                                        iconName: modelData.isInternal ? "laptop" : "monitor"
                                        maximumWidth: parent.width
                                        wrapText: true
                                        backgroundColor: selected ? Theme.primary : Theme.chipSurface
                                        textColor: selected ? Theme.primaryText : Theme.surfaceText
                                        onClicked: root.updateRule(card.index, { matchType: "output", output: modelData.stableId })
                                    }
                                }
                            }

                            Column {
                                width: parent.width
                                spacing: Theme.spacingXS

                                StyledText {
                                    width: parent.width
                                    text: "Monitor-Kennung (EDID oder Anschluss-Port)"
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: Theme.fontWeightMedium
                                    color: Theme.surfaceText
                                }

                                DTextField {
                                    id: outputField
                                    width: parent.width
                                    backgroundColor: Theme.chipSurface
                                    placeholderText: "z. B. Acer Technologies XB323U TKWEE0018521"
                                    Component.onCompleted: text = card.rule.output || ""
                                    onTextEdited: {
                                        if (getActiveFocus())
                                            root.updateRule(card.index, { matchType: "output", output: text });
                                    }

                                    Connections {
                                        target: card
                                        function onRuleChanged() {
                                            const next = card.rule.output || "";
                                            if (!outputField.getActiveFocus() && outputField.text !== next)
                                                outputField.text = next;
                                        }
                                    }
                                }

                                StyledText {
                                    width: parent.width
                                    visible: text !== ""
                                    text: root.ruleStatusLine(card.rule)
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: card.liveMatches.length > 0 ? Theme.primary : Theme.surfaceVariantText
                                    wrapMode: Text.WordWrap
                                }

                                DButton {
                                    visible: card.upgradeTarget !== null
                                    maximumWidth: parent.width
                                    wrapText: true
                                    iconName: "auto_fix_high"
                                    backgroundColor: Theme.primaryContainer
                                    textColor: Theme.onPrimaryContainer
                                    text: card.upgradeTarget
                                        ? ("Auf eindeutige Kennung umstellen (" + card.upgradeTarget.stableId + ")")
                                        : ""
                                    onClicked: {
                                        if (card.upgradeTarget)
                                            root.updateRule(card.index, { matchType: "output", output: card.upgradeTarget.stableId });
                                    }
                                }
                            }
                        }

                        // --- Modus: Aufloesung / Groesse ---
                        Column {
                            width: parent.width
                            visible: card.mode === "size"
                            spacing: Theme.spacingS

                            StyledText {
                                width: parent.width
                                visible: root.detectedOutputs.length > 0
                                text: "Aktuell erkannt: " + root.detectedOutputs.map(o => o.displayName + " (" + o.specs + ")").join(" · ")
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceVariantText
                                wrapMode: Text.WordWrap
                            }

                            // Breite (logische Pixel)
                            Row {
                                width: parent.width
                                spacing: Theme.spacingS

                                Column {
                                    width: (parent.width - Theme.spacingS) / 2
                                    spacing: Theme.spacingXS

                                    StyledText {
                                        width: parent.width
                                        text: "Mindestbreite (px)"
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceText
                                    }

                                    DTextField {
                                        id: minWField
                                        width: parent.width
                                        backgroundColor: Theme.chipSurface
                                        placeholderText: "z. B. 2560"
                                        Component.onCompleted: text = card.rule.minWidth !== undefined ? String(card.rule.minWidth) : ""
                                        onTextEdited: {
                                            if (getActiveFocus())
                                                root.updateRule(card.index, { matchType: "size", minWidth: text.trim() });
                                        }

                                        Connections {
                                            target: card
                                            function onRuleChanged() {
                                                const next = card.rule.minWidth !== undefined ? String(card.rule.minWidth) : "";
                                                if (!minWField.getActiveFocus() && minWField.text !== next)
                                                    minWField.text = next;
                                            }
                                        }
                                    }
                                }

                                Column {
                                    width: (parent.width - Theme.spacingS) / 2
                                    spacing: Theme.spacingXS

                                    StyledText {
                                        width: parent.width
                                        text: "Maximalbreite (px)"
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceText
                                    }

                                    DTextField {
                                        id: maxWField
                                        width: parent.width
                                        backgroundColor: Theme.chipSurface
                                        placeholderText: "z. B. 1920"
                                        Component.onCompleted: text = card.rule.maxWidth !== undefined ? String(card.rule.maxWidth) : ""
                                        onTextEdited: {
                                            if (getActiveFocus())
                                                root.updateRule(card.index, { matchType: "size", maxWidth: text.trim() });
                                        }

                                        Connections {
                                            target: card
                                            function onRuleChanged() {
                                                const next = card.rule.maxWidth !== undefined ? String(card.rule.maxWidth) : "";
                                                if (!maxWField.getActiveFocus() && maxWField.text !== next)
                                                    maxWField.text = next;
                                            }
                                        }
                                    }
                                }
                            }

                            // Hoehe (logische Pixel)
                            Row {
                                width: parent.width
                                spacing: Theme.spacingS

                                Column {
                                    width: (parent.width - Theme.spacingS) / 2
                                    spacing: Theme.spacingXS

                                    StyledText {
                                        width: parent.width
                                        text: "Mindesthöhe (px)"
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceText
                                    }

                                    DTextField {
                                        id: minHField
                                        width: parent.width
                                        backgroundColor: Theme.chipSurface
                                        placeholderText: "z. B. 1440"
                                        Component.onCompleted: text = card.rule.minHeight !== undefined ? String(card.rule.minHeight) : ""
                                        onTextEdited: {
                                            if (getActiveFocus())
                                                root.updateRule(card.index, { matchType: "size", minHeight: text.trim() });
                                        }

                                        Connections {
                                            target: card
                                            function onRuleChanged() {
                                                const next = card.rule.minHeight !== undefined ? String(card.rule.minHeight) : "";
                                                if (!minHField.getActiveFocus() && minHField.text !== next)
                                                    minHField.text = next;
                                            }
                                        }
                                    }
                                }

                                Column {
                                    width: (parent.width - Theme.spacingS) / 2
                                    spacing: Theme.spacingXS

                                    StyledText {
                                        width: parent.width
                                        text: "Maximalhöhe (px)"
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceText
                                    }

                                    DTextField {
                                        id: maxHField
                                        width: parent.width
                                        backgroundColor: Theme.chipSurface
                                        placeholderText: "z. B. 1200"
                                        Component.onCompleted: text = card.rule.maxHeight !== undefined ? String(card.rule.maxHeight) : ""
                                        onTextEdited: {
                                            if (getActiveFocus())
                                                root.updateRule(card.index, { matchType: "size", maxHeight: text.trim() });
                                        }

                                        Connections {
                                            target: card
                                            function onRuleChanged() {
                                                const next = card.rule.maxHeight !== undefined ? String(card.rule.maxHeight) : "";
                                                if (!maxHField.getActiveFocus() && maxHField.text !== next)
                                                    maxHField.text = next;
                                            }
                                        }
                                    }
                                }
                            }

                            // Physische Diagonale (Zoll)
                            Row {
                                width: parent.width
                                spacing: Theme.spacingS

                                Column {
                                    width: (parent.width - Theme.spacingS) / 2
                                    spacing: Theme.spacingXS

                                    StyledText {
                                        width: parent.width
                                        text: "Min. Diagonale (Zoll)"
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceText
                                    }

                                    DTextField {
                                        id: minDField
                                        width: parent.width
                                        backgroundColor: Theme.chipSurface
                                        placeholderText: "z. B. 27"
                                        Component.onCompleted: text = card.rule.minDiagonal !== undefined ? String(card.rule.minDiagonal) : ""
                                        onTextEdited: {
                                            if (getActiveFocus())
                                                root.updateRule(card.index, { matchType: "size", minDiagonal: text.trim() });
                                        }

                                        Connections {
                                            target: card
                                            function onRuleChanged() {
                                                const next = card.rule.minDiagonal !== undefined ? String(card.rule.minDiagonal) : "";
                                                if (!minDField.getActiveFocus() && minDField.text !== next)
                                                    minDField.text = next;
                                            }
                                        }
                                    }
                                }

                                Column {
                                    width: (parent.width - Theme.spacingS) / 2
                                    spacing: Theme.spacingXS

                                    StyledText {
                                        width: parent.width
                                        text: "Max. Diagonale (Zoll)"
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceText
                                    }

                                    DTextField {
                                        id: maxDField
                                        width: parent.width
                                        backgroundColor: Theme.chipSurface
                                        placeholderText: "z. B. 16"
                                        Component.onCompleted: text = card.rule.maxDiagonal !== undefined ? String(card.rule.maxDiagonal) : ""
                                        onTextEdited: {
                                            if (getActiveFocus())
                                                root.updateRule(card.index, { matchType: "size", maxDiagonal: text.trim() });
                                        }

                                        Connections {
                                            target: card
                                            function onRuleChanged() {
                                                const next = card.rule.maxDiagonal !== undefined ? String(card.rule.maxDiagonal) : "";
                                                if (!maxDField.getActiveFocus() && maxDField.text !== next)
                                                    maxDField.text = next;
                                            }
                                        }
                                    }
                                }
                            }

                            StyledText {
                                width: parent.width
                                text: root.ruleStatusLine(card.rule)
                                font.pixelSize: Theme.fontSizeSmall
                                color: card.liveMatches.length > 0 ? Theme.primary : Theme.surfaceVariantText
                                wrapMode: Text.WordWrap
                            }
                        }

                        Rectangle {
                            width: parent.width
                            height: 1
                            color: Theme.outline
                            opacity: 0.25
                        }

                        StyledText {
                            width: parent.width
                            text: "Abweichende Grid-Einstellungen („Standard“ übernimmt den Wert von oben)"
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceVariantText
                            wrapMode: Text.WordWrap
                        }

                        DDropdown {
                            width: parent.width
                            downKeyOpens: false
                            backgroundColor: Theme.chipSurface
                            dropdownWidth: 185
                            popupWidth: 210
                            text: "Fenster pro Spalte"
                            currentValue: root.labelForValue(root.countOptions, card.rule.maxRows)
                            options: root.optionLabels(root.countOptions)
                            onValueChanged: label => root.updateRule(card.index, { maxRows: root.valueForLabel(root.countOptions, label) })
                        }

                        DDropdown {
                            width: parent.width
                            downKeyOpens: false
                            backgroundColor: Theme.chipSurface
                            dropdownWidth: 185
                            popupWidth: 210
                            text: "Spalten"
                            currentValue: root.labelForValue(root.countOptions, card.rule.maxColumns)
                            options: root.optionLabels(root.countOptions)
                            onValueChanged: label => root.updateRule(card.index, { maxColumns: root.valueForLabel(root.countOptions, label) })
                        }

                        DDropdown {
                            width: parent.width
                            downKeyOpens: false
                            backgroundColor: Theme.chipSurface
                            dropdownWidth: 185
                            popupWidth: 220
                            text: "Füllen"
                            currentValue: root.labelForValue(root.fillOptions, card.rule.fill)
                            options: root.optionLabels(root.fillOptions)
                            onValueChanged: label => root.updateRule(card.index, { fill: root.valueForLabel(root.fillOptions, label) })
                        }

                        DDropdown {
                            width: parent.width
                            downKeyOpens: false
                            backgroundColor: Theme.chipSurface
                            dropdownWidth: 185
                            popupWidth: 220
                            text: "Richtung"
                            currentValue: root.labelForValue(root.directionOptions, card.rule.direction)
                            options: root.optionLabels(root.directionOptions)
                            onValueChanged: label => root.updateRule(card.index, { direction: root.valueForLabel(root.directionOptions, label) })
                        }

                        DDropdown {
                            width: parent.width
                            downKeyOpens: false
                            backgroundColor: Theme.chipSurface
                            dropdownWidth: 185
                            popupWidth: 260
                            text: "Neue Fenster"
                            currentValue: root.labelForValue(root.newWindowOptions, card.rule.newWindow)
                            options: root.optionLabels(root.newWindowOptions)
                            onValueChanged: label => root.updateRule(card.index, { newWindow: root.valueForLabel(root.newWindowOptions, label) })
                        }

                        DDropdown {
                            width: parent.width
                            downKeyOpens: false
                            backgroundColor: Theme.chipSurface
                            dropdownWidth: 185
                            popupWidth: 260
                            text: "Neu, wenn voll"
                            currentValue: root.labelForValue(root.whenFullOptions, card.rule.whenFull)
                            options: root.optionLabels(root.whenFullOptions)
                            onValueChanged: label => root.updateRule(card.index, { whenFull: root.valueForLabel(root.whenFullOptions, label) })
                        }

                        DDropdown {
                            width: parent.width
                            downKeyOpens: false
                            backgroundColor: Theme.chipSurface
                            dropdownWidth: 185
                            popupWidth: 260
                            text: "Verschoben, wenn voll"
                            currentValue: root.labelForValue(root.whenFullOptions, card.rule.whenFullOnMove)
                            options: root.optionLabels(root.whenFullOptions)
                            onValueChanged: label => root.updateRule(card.index, { whenFullOnMove: root.valueForLabel(root.whenFullOptions, label) })
                        }
                    }
                }
            }
        }

        StyledText {
            width: parent.width
            visible: root.items.length === 0
            text: "Noch keine Monitor-Regeln angelegt."
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
        }
    }

    // Hinzufuegen-Schaltflaechen (automatische Breite, kein Text-Ueberlauf)
    Flow {
        width: parent.width
        spacing: Theme.spacingS

        DButton {
            iconName: "monitor"
            text: "Monitor hinzufügen"
            onClicked: root.addMonitorRule()
        }

        DButton {
            iconName: "aspect_ratio"
            text: "Nach Auflösung / Größe"
            backgroundColor: Theme.chipSurface
            textColor: Theme.surfaceText
            onClicked: root.addSizeRule()
        }
    }
}
