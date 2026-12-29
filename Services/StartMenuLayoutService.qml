pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import "../Common/functions/StartMenuLayout.js" as Grid

Singleton {
    id: root
    property var groups: []
    property bool ready: false
    property bool writable: false
    property string error: ""
    property bool missing: false
    readonly property bool canSeed: DockService.ready && ApplicationService.applications.length > 0

    function defaults() {
        return Grid.initial(DockService.pinnedEntries, id => ApplicationService.findById(id));
    }

    function save(next) {
        if (!ready)
            return;
        groups = next;
        if (writable)
            layoutFile.setText(JSON.stringify({
                                                  schemaVersion: 1,
                                                  groups: next
                                              }, null, 2));
    }

    function seed() {
        if (!missing || !canSeed)
            return;
        missing = false;
        ready = true;
        save(defaults());
    }

    onCanSeedChanged: seed()

    // DockService prepares the shared config directory before becoming ready.
    FileView {
        id: layoutFile
        path: DockService.ready ? Paths.configHome + "/start-menu.json" : ""
        atomicWrites: true
        blockWrites: true
        onLoaded: {
            const result = Grid.decode(layoutFile.text());
            root.writable = result !== null;
            if (!root.writable)
                root.error = qsTr(
                            "Invalid tile layout. The existing file is preserved. Changes apply to this session only.");
            root.groups = result ?? [];
            root.ready = true;
        }
        onLoadFailed: reason => {
            if (!path)
                return;
            root.writable = reason === FileViewError.FileNotFound;
            if (!root.writable)
                root.error = qsTr("Could not open the tile layout. Changes apply to this session only.");
            root.missing = true;
            root.seed();
        }
        onSaveFailed: reason => {
            root.writable = false;
            root.error = qsTr("Could not save the tile layout. Changes apply to this session only.");
            console.warn("Start menu layout:", reason);
        }
    }
}
