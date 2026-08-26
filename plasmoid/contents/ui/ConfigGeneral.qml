import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Kirigami.FormLayout {
    id: page

    property alias cfg_command: commandField.text
    property alias cfg_updateInterval: intervalBox.value
    property alias cfg_showTemperature: showTemperatureBox.checked
    property alias cfg_showIcon: showIconBox.checked
    property alias cfg_autoHide: autoHideBox.checked

    QQC2.TextField {
        id: commandField
        Kirigami.FormData.label: i18n("Monitor command:")
        Layout.minimumWidth: Kirigami.Units.gridUnit * 20
    }

    QQC2.Label {
        Layout.maximumWidth: Kirigami.Units.gridUnit * 20
        wrapMode: Text.WordWrap
        font: Kirigami.Theme.smallFont
        opacity: 0.7
        text: i18n("The cputemp-warn executable. The widget runs it with --json.")
    }

    Item {
        Kirigami.FormData.isSection: true
    }

    QQC2.SpinBox {
        id: intervalBox
        Kirigami.FormData.label: i18n("Refresh every:")
        from: 1
        to: 60
        stepSize: 1
        textFromValue: function (value) {
            return i18np("%1 second", "%1 seconds", value)
        }
        valueFromText: function (text) {
            return parseInt(text, 10)
        }
    }

    Item {
        Kirigami.FormData.isSection: true
    }

    QQC2.CheckBox {
        id: showIconBox
        Kirigami.FormData.label: i18n("Panel display:")
        text: i18n("Show icon")
    }

    QQC2.CheckBox {
        id: showTemperatureBox
        text: i18n("Show temperature")
    }

    QQC2.CheckBox {
        id: autoHideBox
        text: i18n("Hide in system tray until temperatures are elevated")
    }
}
