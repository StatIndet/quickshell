pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services

Singleton {
    id: root

    readonly property var stored: HyprlandConfigService.snapshot.fragments?.effects?.native ?? null
    readonly property bool managed: stored !== null && HyprlandConfigService.ready("effects")
    readonly property bool enabled: values.enabled ?? stored?.enabled ?? true
    readonly property bool busy: writer.running || reader.running
    readonly property bool ready: managed && Object.keys(options).length > 0 && !blocked
    property var options: ({})
    property var values: ({})
    property var previous: null
    property var baseline: null
    onStoredChanged: {
        if (!dirty && !busy && stored && !baseline)
            baseline = stored;
    }
    property string error: ""
    property bool blocked: false
    property bool dirty: false
    property bool commitPending: false
    property string editRevision: ""
    property string pendingCode: ""

    function read() {
        if (!HyprlandConfigService.supported || busy || dirty)
            return;
        reader.running = true;
    }

    function setup() {
        if (busy || !HyprlandConfigService.revision)
            return;
        editRevision = HyprlandConfigService.revision;
        write(true);
    }

    function write(setup) {
        const request = {
            operation: setup ? "setup" : "update",
            feature: "effects",
            manageBlur: true,
            revision: editRevision,
            base: baseline,
            values: values
        };
        writer.command = ["python3", Paths.systemScriptsDir + "/hypr_config.py", JSON.stringify(request)];
        writer.running = true;
    }

    function fail(message) {
        root.error = message || qsTr("Unable to apply blur settings");
        blocked = true;
        dirty = false;
        commitPending = false;
        pendingCode = "";
        previous = null;
        HyprlandConfigService.refresh();
    }

    function change(key, value) {
        if (!ready || busy || values[key] === value || !options[key])
            return;
        if (!/^[a-z][a-z0-9_]*(:[a-z][a-z0-9_]*)*$/.test(key))
            return;
        let literal = JSON.stringify(value);
        if (typeof value === "string") {
            if (!/^[a-f0-9]{8}$/.test(value))
                return;
            literal = JSON.stringify("0x" + value);
        } else if (typeof value !== "boolean" && !Number.isFinite(value)) {
            return;
        }
        if (!dirty) {
            previous = values;
            editRevision = HyprlandConfigService.revision;
        }
        dirty = true;
        values = Object.assign({}, values, {
                                   [key]: value
                               });
        for (const part of key.split(":").reverse())
            literal = "{" + part + "=" + literal + "}";
        pendingCode = "hl.config({decoration={blur=" + literal + "}})";
        if (!throttle.running)
            throttle.start();
    }

    function commit() {
        if (!dirty || writer.running)
            return;
        commitPending = true;
        throttle.stop();
        flush();
    }

    function flush() {
        if (preview.running || writer.running)
            return;
        if (pendingCode) {
            preview.command = ["hyprctl", "eval", pendingCode];
            pendingCode = "";
            preview.running = true;
        } else if (commitPending) {
            commitPending = false;
            write(false);
        }
    }

    function replaceAll(next) {
        if (!ready || busy || dirty || !next)
            return;
        previous = values;
        values = next;
        dirty = true;
        editRevision = HyprlandConfigService.revision;
        commit();
    }

    function reset() {
        const defaults = {};
        for (const key of Object.keys(options))
            defaults[key] = options[key].initial;
        replaceAll(defaults);
    }

    Timer {
        id: throttle
        interval: 45
        onTriggered: root.flush()
    }

    Process {
        id: preview
        stdout: StdioCollector {
            id: reply
        }
        stderr: StdioCollector {
            id: failure
        }
        onExited: code => {
            if (code !== 0 || reply.text.trim() !== "ok") {
                root.fail(failure.text.trim() || reply.text.trim());
                root.read();
            } else if (root.commitPending || root.pendingCode && !throttle.running)
                Qt.callLater(root.flush);
        }
    }

    Process {
        id: reader
        command: ["python3", Paths.systemScriptsDir + "/hypr_config.py", '{"operation":"blur-options"}']
        stdout: StdioCollector {
            id: descriptors
        }
        onExited: code => {
            try {
                const data = JSON.parse(descriptors.text);
                if (code || data.schemaVersion !== 1 || !data.options)
                    throw new Error(data.error || qsTr("Cannot read blur settings"));
                const live = {};
                for (const key of Object.keys(data.options))
                    live[key] = data.options[key].current;
                root.baseline = root.stored;
                root.values = live;
                root.options = data.options;
                root.blocked = false;
            } catch (e) {
                root.fail(String(e));
            }
        }
    }

    Process {
        id: writer
        stdout: StdioCollector {
            id: result
        }
        onExited: code => {
            try {
                const data = JSON.parse(result.text);
                if (code || data.schemaVersion !== 1 || !data.fragments?.effects?.native)
                    throw new Error(data.error || qsTr("Unable to apply blur settings"));
                HyprlandConfigService.snapshot = data;
                root.dirty = false;
                root.error = "";
                root.blocked = false;
                root.baseline = data.fragments.effects.native;
                root.values = root.baseline;
                if (!Object.keys(root.options).length)
                    Qt.callLater(root.read);
            } catch (e) {
                root.fail(String(e));
                Qt.callLater(root.read);
            }
        }
    }
}
