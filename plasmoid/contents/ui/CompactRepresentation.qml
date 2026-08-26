/*
 * Panel view: an icon and the hottest current temperature, tinted by severity.
 */

import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami
import "utils.js" as Utils

MouseArea {
    id: compact

    property real temperature: 0
    property bool valid: false
    property int severity: 0
    property int instantSeverity: 0
    property int maxSeverity: 0
    property color accentColor: Kirigami.Theme.textColor
    property bool showIcon: true
    property bool showTemperature: true

    signal toggleExpanded

    readonly property bool vertical: Plasmoid.formFactor === PlasmaCore.Types.Vertical
    // Scale text off the panel's fixed dimension so the binding cannot loop.
    readonly property real thickness: vertical ? compact.width : compact.height

    Layout.minimumWidth: vertical ? 0 : layout.implicitWidth + Kirigami.Units.smallSpacing * 2
    Layout.minimumHeight: vertical ? layout.implicitHeight + Kirigami.Units.smallSpacing * 2 : 0
    Layout.preferredWidth: Layout.minimumWidth
    Layout.preferredHeight: Layout.minimumHeight

    hoverEnabled: true
    acceptedButtons: Qt.LeftButton
    onClicked: compact.toggleExpanded()

    GridLayout {
        id: layout

        anchors.centerIn: parent
        flow: compact.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
        rowSpacing: 0
        columnSpacing: Kirigami.Units.smallSpacing

        Kirigami.Icon {
            visible: compact.showIcon
            source: Utils.statusIcon(Math.max(compact.severity, compact.instantSeverity), compact.maxSeverity)
            Layout.alignment: Qt.AlignCenter
            implicitWidth: Math.max(Kirigami.Units.iconSizes.small, Math.round(compact.thickness * 0.6))
            implicitHeight: implicitWidth
        }

        PlasmaComponents.Label {
            visible: compact.showTemperature
            text: compact.valid ? i18nc("temperature in degrees", "%1°", Math.round(compact.temperature)) : "—"
            color: compact.accentColor
            Layout.alignment: Qt.AlignCenter
            horizontalAlignment: Text.AlignHCenter
            font.pixelSize: Math.max(Kirigami.Units.gridUnit * 0.65, Math.min(Math.round(compact.thickness * 0.5), Kirigami.Units.gridUnit * 1.4))
            font.bold: compact.severity > 0
        }
    }

    // A confirmed plateau at the most severe tier pulses, so it reads as an
    // alarm rather than just another number in the panel.
    SequentialAnimation {
        running: compact.severity > 0 && compact.severity >= compact.maxSeverity
        loops: Animation.Infinite
        alwaysRunToEnd: true

        NumberAnimation {
            target: layout
            property: "opacity"
            to: 0.35
            duration: Kirigami.Units.longDuration * 2
            easing.type: Easing.InOutQuad
        }
        NumberAnimation {
            target: layout
            property: "opacity"
            to: 1.0
            duration: Kirigami.Units.longDuration * 2
            easing.type: Easing.InOutQuad
        }
        onRunningChanged: {
            if (!running) {
                layout.opacity = 1.0;
            }
        }
    }
}
