pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services

Singleton {
    id: root

    // One subscription for the whole bar, independent of output count and row order.
    readonly property var components: PersonalizationConfig.barEnabled
                                      ? PersonalizationConfig.barLeadingComponents.concat(
                                            PersonalizationConfig.barTrailingComponents) : []
    readonly property bool cpuEnabled: components.includes("cpu")
    readonly property bool gpuEnabled: components.includes("gpu")
    readonly property string modules: cpuEnabled ? (gpuEnabled ? "cpu,gpu" : "cpu") : gpuEnabled ? "gpu" : ""
    property bool useSensors: false
    property var snapshot: null
    readonly property int cpu: {
        if (useSensors)
            return cpuSensor.percent;
        return snapshot?.cpu?.available === false ? -1 : percent(snapshot?.cpu?.usagePercent);
    }
    readonly property int gpu: {
        if (useSensors)
            return gpuSensor.percent;

        // On hybrid systems show the busiest device, never sum unrelated percentages.
        let busiest = -1;
        if (Array.isArray(snapshot?.gpus)) {
            for (const device of snapshot.gpus) {
                if (device && device.supported !== false)
                    busiest = Math.max(busiest, percent(device.utilizationPercent));
            }
        }
        return busiest;
    }

    function percent(value) {
        return typeof value === "number" && value >= 0 && value <= 100 ? Math.round(value) : -1;
    }

    onModulesChanged: snapshot = null

    // Changing the set of requested modules replaces the stream. The Hyprland
    // build of key may omit sysmon, in which case load the optional sensors.
    Variants {
        model: !root.useSensors && root.modules ? [root.modules] : []

        Scope {
            id: subscription
            required property string modelData

            function fallback() {
                if (modelData === root.modules)
                    root.useSensors = true;
            }

            Timer {
                id: timeout
                interval: 5000
                running: true
                onTriggered: subscription.fallback()
            }

            Process {
                command: [Paths.stableKey, "sysmon", "stream", "--format", "jsonl", "--interval", "1000",
                    "--modules", subscription.modelData]
                running: true
                onExited: subscription.fallback()
                stdout: SplitParser {
                    onRead: line => {
                        if (subscription.modelData !== root.modules)
                            return;

                        let data;
                        try {
                            data = JSON.parse(line);
                        } catch (_) {
                            subscription.fallback();
                            return;
                        }
                        if (data?.schemaVersion !== 1 || data.ok === false || data.error || !Array.isArray(
                                    data.errors)) {
                            subscription.fallback();
                            return;
                        }
                        root.snapshot = data;
                        timeout.restart();
                    }
                }
            }
        }
    }

    component SensorLoader: Loader {
        required property string metric
        source: Qt.resolvedUrl("sensors/UsageSensor.qml")
        onLoaded: item.sensorId = metric + "/all/usage"
        readonly property int percent: root.percent(item?.reading)
    }

    SensorLoader {
        id: cpuSensor
        metric: "cpu"
        active: root.useSensors && root.cpuEnabled
    }

    SensorLoader {
        id: gpuSensor
        metric: "gpu"
        active: root.useSensors && root.gpuEnabled
    }
}
