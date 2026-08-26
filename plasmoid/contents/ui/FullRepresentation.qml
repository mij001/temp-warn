/*
 * Expanded view: overall status, progress toward the next plateau alert,
 * and a per-sensor breakdown.
 */

import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami
import "utils.js" as Utils

Item {
    id: full

    property string chip: ""
    property real critTemp: 0
    property var sensors: []
    property var tiers: []
    property var episode: null
    property string activeTier: ""
    property string instantTier: ""
    property bool daemonRunning: false
    property bool dataValid: false
    property string statusText: ""
    property int severity: 0
    property int maxSeverity: 0
    property real hottest: 0
    property string hottestLabel: ""

    Layout.minimumWidth: Kirigami.Units.gridUnit * 16
    Layout.minimumHeight: Kirigami.Units.gridUnit * 12
    Layout.preferredWidth: Kirigami.Units.gridUnit * 20
    // Grow with the core count, but cap it so a 16-core chip scrolls rather
    // than producing a popup taller than the screen.
    Layout.preferredHeight: Kirigami.Units.gridUnit * (9 + Math.min(sensors.length, 9) * 1.2)

    function severityColor(level) {
        if (level <= 0) {
            return Kirigami.Theme.positiveTextColor;
        }
        return level >= full.maxSeverity ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.neutralTextColor;
    }

    function tempColor(temp) {
        const level = Utils.severityOfTemp(full.tiers, temp);
        return level > 0 ? severityColor(level) : Kirigami.Theme.textColor;
    }

    // Bars read as a gauge, so a calm accent below the thresholds beats the
    // plain text colour used for the numbers.
    function barColor(temp) {
        const level = Utils.severityOfTemp(full.tiers, temp);
        return level > 0 ? severityColor(level) : Kirigami.Theme.highlightColor;
    }

    function statusIcon(level) {
        return Utils.statusIcon(level, full.maxSeverity);
    }

    // The tier closest to firing: the highest one currently accumulating time.
    readonly property var pendingTier: {
        let best = null;
        for (let i = 0; i < tiers.length; ++i) {
            const tier = tiers[i];
            if (tier.above && !tier.plateaued) {
                if (best === null || tier.threshold > best.threshold) {
                    best = tier;
                }
            }
        }
        return best;
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Kirigami.Units.smallSpacing
        spacing: Kirigami.Units.smallSpacing

        // ---- headline ---------------------------------------------------

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.largeSpacing

            Kirigami.Icon {
                source: full.statusIcon(full.severity)
                implicitWidth: Kirigami.Units.iconSizes.large
                implicitHeight: Kirigami.Units.iconSizes.large
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                Kirigami.Heading {
                    Layout.fillWidth: true
                    level: 1
                    text: full.dataValid ? i18nc("temperature in degrees", "%1°C", Math.round(full.hottest)) : "—"
                    color: full.tempColor(full.hottest)
                    elide: Text.ElideRight
                }

                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    text: full.dataValid ? full.hottestLabel : ""
                    opacity: 0.7
                    font: Kirigami.Theme.smallFont
                    elide: Text.ElideRight
                }
            }
        }

        PlasmaComponents.Label {
            Layout.fillWidth: true
            text: full.statusText
            color: full.severity > 0 ? full.severityColor(full.severity) : Kirigami.Theme.textColor
            wrapMode: Text.WordWrap
        }

        // ---- progress toward the next alert -----------------------------

        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.smallSpacing
            spacing: 2
            visible: full.pendingTier !== null && full.daemonRunning

            PlasmaComponents.Label {
                Layout.fillWidth: true
                font: Kirigami.Theme.smallFont
                opacity: 0.8
                elide: Text.ElideRight
                text: full.pendingTier ? i18n("%1 in %2", full.pendingTier.name, Utils.formatDuration(Math.max(0, full.pendingTier.sustain - full.pendingTier.elapsed))) : ""
            }

            PlasmaComponents.ProgressBar {
                Layout.fillWidth: true
                from: 0
                to: 1
                value: full.pendingTier ? full.pendingTier.progress : 0
            }
        }

        Kirigami.Separator {
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.smallSpacing
        }

        // ---- per-sensor breakdown ---------------------------------------

        PlasmaComponents.ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: availableWidth

            ListView {
                model: full.sensors
                spacing: Kirigami.Units.smallSpacing
                clip: true

                delegate: RowLayout {
                    required property var modelData

                    width: ListView.view ? ListView.view.width : 0
                    spacing: Kirigami.Units.smallSpacing

                    PlasmaComponents.Label {
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 5
                        text: modelData.label
                        font: Kirigami.Theme.smallFont
                        elide: Text.ElideRight
                    }

                    // Bar scaled against the critical temperature, so the fill
                    // reads as "how close to the hardware limit".
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Kirigami.Units.gridUnit * 0.5
                        radius: height / 2
                        // Alpha rather than `opacity`, which would multiply
                        // into the fill rectangle drawn on top of it.
                        color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.15)

                        Rectangle {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            height: parent.height
                            radius: parent.radius
                            width: {
                                const ceiling = full.critTemp > 0 ? full.critTemp : 100;
                                const floor = 30;
                                const span = Math.max(1, ceiling - floor);
                                const ratio = (modelData.temp - floor) / span;
                                return parent.width * Math.max(0, Math.min(1, ratio));
                            }
                            color: full.barColor(modelData.temp)
                        }
                    }

                    PlasmaComponents.Label {
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 2.5
                        horizontalAlignment: Text.AlignRight
                        text: i18nc("temperature in degrees", "%1°", Math.round(modelData.temp))
                        color: full.tempColor(modelData.temp)
                        font: Kirigami.Theme.smallFont
                    }
                }
            }
        }

        // ---- footer -----------------------------------------------------

        Kirigami.Separator {
            Layout.fillWidth: true
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            PlasmaComponents.Label {
                Layout.fillWidth: true
                font: Kirigami.Theme.smallFont
                opacity: 0.7
                elide: Text.ElideRight
                text: {
                    const parts = [];
                    if (full.chip !== "") {
                        parts.push(full.chip);
                    }
                    if (full.critTemp > 0) {
                        parts.push(i18n("crit %1°C", Math.round(full.critTemp)));
                    }
                    return parts.join(" · ");
                }
            }

            PlasmaComponents.Label {
                font: Kirigami.Theme.smallFont
                color: full.daemonRunning ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.neutralTextColor
                text: full.daemonRunning ? i18n("daemon active") : i18n("daemon stopped")
            }
        }
    }

    // ---- empty state ----------------------------------------------------

    PlasmaExtras.PlaceholderMessage {
        anchors.centerIn: parent
        width: parent.width - Kirigami.Units.gridUnit * 4
        visible: !full.dataValid
        iconName: "dialog-error"
        text: i18n("No temperature data")
        explanation: full.statusText
    }
}
