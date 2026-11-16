import QtQuick
import qs.Common
import qs.DCommon.Widgets

// Wie StringSetting, aber verdeckt (Passwortfeld mit Auge zum Aufdecken).
// StringSetting kennt kein echoMode. Gespeichert wird trotzdem im Klartext
// in plugin_settings.json -- das Feld verhindert nur Schulterblicke.
Column {
    id: root

    required property var settings
    required property string settingKey
    required property string label
    property string description: ""
    property string placeholder: ""

    property bool isInitialized: false

    width: parent.width
    spacing: Theme.spacingS

    function loadValue() {
        if (!root.settings?.pluginService || (field.activeFocus && root.isInitialized))
            return;
        field.text = root.settings.loadValue(root.settingKey, "") ?? "";
        root.isInitialized = true;
    }

    function commit() {
        if (!root.isInitialized)
            return;
        const value = field.text.trim();
        if (value === (root.settings.loadValue(root.settingKey, "") ?? ""))
            return;
        root.settings.saveValue(root.settingKey, value);
    }

    Component.onCompleted: Qt.callLater(loadValue)

    StyledText {
        text: root.label
        font.pixelSize: Theme.fontSizeMedium
        font.weight: Theme.fontWeightMedium
        color: Theme.surfaceText
    }

    StyledText {
        text: root.description
        visible: text !== ""
        width: parent.width
        wrapMode: Text.WordWrap
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
    }

    DTextField {
        id: field
        width: parent.width
        placeholderText: root.placeholder
        echoMode: TextInput.Password
        showPasswordToggle: true
        onEditingFinished: root.commit()
        onActiveFocusChanged: {
            if (!activeFocus)
                root.commit();
        }
    }
}
