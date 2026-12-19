import QtQuick
import qs.Common
import qs.DCommon.Widgets

// Ganzzahl mit − und + statt Schieberegler: Bezeichnung links, [−] Wert [+] rechts.
// Speichert wie SliderSetting ueber das umgebende PluginSettings (saveValue/loadValue).
Item {
    id: root

    required property string settingKey
    required property string label
    property string description: ""
    property int defaultValue: 0
    property int minimum: 0
    property int maximum: 100
    property int value: defaultValue

    width: parent.width
    implicitHeight: Math.max(texts.implicitHeight, controls.implicitHeight)
    height: implicitHeight

    function findSettings() {
        let item = root.parent;
        while (item) {
            if (item.saveValue !== undefined && item.loadValue !== undefined)
                return item;
            item = item.parent;
        }
        return null;
    }

    function setValue(next) {
        const clamped = Math.max(root.minimum, Math.min(root.maximum, next));
        if (clamped === root.value)
            return;
        root.value = clamped;
        const settings = findSettings();
        if (settings)
            settings.saveValue(root.settingKey, clamped);
    }

    Component.onCompleted: {
        const settings = findSettings();
        if (settings && settings.pluginService) {
            const stored = parseInt(settings.loadValue(root.settingKey, root.defaultValue));
            root.value = isNaN(stored) ? root.defaultValue : Math.max(root.minimum, Math.min(root.maximum, stored));
        }
    }

    Column {
        id: texts
        anchors.left: parent.left
        anchors.right: controls.left
        anchors.rightMargin: Theme.spacingM
        anchors.verticalCenter: parent.verticalCenter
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

    Row {
        id: controls
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.spacingS

        DActionButton {
            anchors.verticalCenter: parent.verticalCenter
            iconName: "remove"
            enabled: root.value > root.minimum
            opacity: enabled ? 1 : 0.4
            tooltipText: "Weniger"
            onClicked: root.setValue(root.value - 1)
        }

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.fontSizeLarge * 2
            horizontalAlignment: Text.AlignHCenter
            text: root.value
            isMonospace: true
            font.pixelSize: Theme.fontSizeLarge
            font.weight: Theme.fontWeightMedium
            color: Theme.surfaceText
        }

        DActionButton {
            anchors.verticalCenter: parent.verticalCenter
            iconName: "add"
            enabled: root.value < root.maximum
            opacity: enabled ? 1 : 0.4
            tooltipText: "Mehr"
            onClicked: root.setValue(root.value + 1)
        }
    }
}
