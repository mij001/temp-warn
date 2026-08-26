/*
 * CPU Temperature Warning — Plasma 6 applet.
 *
 * Reads `cputemp-warn --json`, which reports live core temperatures and, when
 * the daemon is running, how far each tier is through its plateau window.
 */

import QtQuick
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import "utils.js" as Utils

PlasmoidItem {
    id: root

    // ---- parsed state ---------------------------------------------------

    property bool dataValid: false
    property bool daemonRunning: false
    property string chip: ""
    property real critTemp: 0
    property real hottest: 0
    property string hottestLabel: ""
    property string activeTier: ""   // plateau confirmed by the daemon
    property string instantTier: ""  // threshold exceeded right this second
    property var sensors: []
    property var tiers: []
    property var episode: null
    property string errorText: ""

    // ---- severity -------------------------------------------------------
    // tiers arrive sorted hottest-threshold-first, so index 0 is the worst.

    readonly property int maxSeverity: tiers.length
    readonly property int severity: severityOf(activeTier)
    readonly property int instantSeverity: severityOf(instantTier)

    function severityOf(name) {
        return Utils.severityOf(tiers, name);
    }

    function severityColor(level) {
        if (level <= 0) {
            return Kirigami.Theme.textColor;
        }
        return level >= maxSeverity ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.neutralTextColor;
    }

    readonly property string statusText: {
        if (!dataValid) {
            return errorText !== "" ? errorText : i18n("No data");
        }
        if (activeTier !== "" && episode) {
            return i18n("%1 — sustained for %2", activeTier, Utils.formatDuration(episode.duration));
        }
        if (instantTier !== "") {
            return i18n("Above %1 threshold, not yet sustained", instantTier);
        }
        return i18n("Normal");
    }

    // ---- plasmoid wiring ------------------------------------------------

    preferredRepresentation: compactRepresentation

    toolTipMainText: dataValid ? i18n("%1: %2°C", hottestLabel, Math.round(hottest)) : i18n("CPU temperature")
    toolTipSubText: {
        let text = statusText;
        if (dataValid && !daemonRunning) {
            text += "\n" + i18n("Daemon not running — plateau tracking unavailable");
        }
        return text;
    }

    // In the system tray this promotes the widget out of the popup when
    // things get hot, and tucks it away again when they settle.
    Plasmoid.status: {
        if (!Plasmoid.configuration.autoHide) {
            return PlasmaCore.Types.ActiveStatus;
        }
        if (severity > 0) {
            return PlasmaCore.Types.NeedsAttentionStatus;
        }
        if (instantSeverity > 0) {
            return PlasmaCore.Types.ActiveStatus;
        }
        return PlasmaCore.Types.PassiveStatus;
    }

    // Bindings are evaluated in this file's scope, which is how the separate
    // view files get at the state above without reaching for a global id.
    compactRepresentation: CompactRepresentation {
        temperature: root.hottest
        valid: root.dataValid
        severity: root.severity
        instantSeverity: root.instantSeverity
        maxSeverity: root.maxSeverity
        accentColor: root.severityColor(Math.max(root.severity, root.instantSeverity))
        showIcon: Plasmoid.configuration.showIcon
        showTemperature: Plasmoid.configuration.showTemperature
        onToggleExpanded: root.expanded = !root.expanded
    }

    fullRepresentation: FullRepresentation {
        chip: root.chip
        critTemp: root.critTemp
        sensors: root.sensors
        tiers: root.tiers
        episode: root.episode
        activeTier: root.activeTier
        instantTier: root.instantTier
        daemonRunning: root.daemonRunning
        dataValid: root.dataValid
        statusText: root.statusText
        severity: root.severity
        maxSeverity: root.maxSeverity
        hottest: root.hottest
        hottestLabel: root.hottestLabel
    }

    // ---- data acquisition -----------------------------------------------

    P5Support.DataSource {
        id: executable
        engine: "executable"
        connectedSources: []

        onNewData: (sourceName, data) => {
            disconnectSource(sourceName);

            const exitCode = data["exit code"];
            const stdout = data["stdout"];

            if (exitCode !== 0) {
                const stderr = (data["stderr"] || "").trim();
                root.dataValid = false;
                root.errorText = stderr !== "" ? stderr.split("\n").pop() : i18n("Command failed (exit %1)", exitCode);
                return;
            }
            root.applyPayload(stdout);
        }

        function poll(command) {
            // A stale source name would be ignored, so make sure the previous
            // run is disconnected before starting another.
            disconnectSource(command);
            connectSource(command);
        }
    }

    function applyPayload(text) {
        let payload;
        try {
            payload = JSON.parse(text);
        } catch (e) {
            dataValid = false;
            errorText = i18n("Could not parse monitor output");
            return;
        }

        chip = payload.chip || "";
        critTemp = payload.crit || 0;
        daemonRunning = payload.daemon === true;
        sensors = payload.sensors || [];
        tiers = payload.tiers || [];
        episode = payload.episode || null;
        activeTier = payload.active_tier || "";
        instantTier = payload.instant_tier || "";

        if (payload.hottest) {
            hottest = payload.hottest.temp;
            hottestLabel = payload.hottest.label;
        }

        errorText = "";
        dataValid = true;
    }

    function refresh() {
        const command = Plasmoid.configuration.command;
        if (command && command.length > 0) {
            executable.poll(command + " --json");
        }
    }

    Timer {
        interval: Math.max(1, Plasmoid.configuration.updateInterval) * 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
}
