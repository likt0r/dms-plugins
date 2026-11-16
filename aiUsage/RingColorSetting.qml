import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets

// Farbe eines Rings: Feld zum Anklicken (DMS-Farbwähler) und ein Knopf
// zurück zur Theme-Farbe. Gespeichert wird "#rrggbb" oder "" für "Theme
// folgen" -- DMS' ColorSetting kennt kein Zurück und würde die Theme-Farbe
// beim ersten Wählen fest einfrieren.
Row {
    id: root

    required property var settings
    required property string settingKey
    required property string label
    // Theme-Farbe, solange nichts gewählt ist.
    property color fallback: Theme.primary

    property string value: ""
    readonly property color shown: root.value !== "" ? root.value : root.fallback

    width: parent.width
    height: 36
    spacing: Theme.spacingS

    function save(next) {
        root.value = next;
        root.settings.saveValue(root.settingKey, next);
    }

    Component.onCompleted: Qt.callLater(() => {
        const v = root.settings?.loadValue(root.settingKey, "") ?? "";
        root.value = typeof v === "string" ? v : "";
    })

    StyledText {
        width: parent.width - swatch.width - hex.width - reset.width - parent.spacing * 3
        anchors.verticalCenter: parent.verticalCenter
        text: root.label
        font.pixelSize: Theme.fontSizeMedium
        color: Theme.surfaceText
        elide: Text.ElideRight
    }

    Rectangle {
        id: swatch
        width: 64
        height: parent.height
        radius: Theme.cornerRadius
        color: root.shown
        border.color: Theme.outlineStrong
        border.width: 2

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                const picker = PopoutService?.colorPickerModal;
                if (!picker)
                    return;
                picker.selectedColor = root.shown;
                picker.pickerTitle = root.label;
                picker.onColorSelectedCallback = function (selected) {
                    root.save(selected.toString());
                };
                picker.show();
            }
        }
    }

    StyledText {
        id: hex
        width: 72
        anchors.verticalCenter: parent.verticalCenter
        text: root.value !== "" ? root.value : "Theme"
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
    }

    DActionButton {
        id: reset
        anchors.verticalCenter: parent.verticalCenter
        iconName: "format_color_reset"
        tooltipText: "Theme-Farbe"
        enabled: root.value !== ""
        opacity: enabled ? 1 : 0.35
        onClicked: root.save("")
    }
}
