pragma ComponentBehavior: Bound
import QtQuick
import Clavis.Files
import qs.Services

Item {
    id: root
    required property string entryKey
    readonly property DockFolderModel folderModel: stack.item as DockFolderModel
    readonly property var currentEntry: {
        const revision = DockService.revision;
        const value = DockService.entryFor(entryKey);
        return value ? {
                           url: value.url,
                           kind: value.kind,
                           icon: value.icon,
                           sort: value.sort,
                           display: value.display
                       } : null;
    }
    property var retainedEntry: null
    onCurrentEntryChanged: {
        if (currentEntry)
            retainedEntry = currentEntry;
    }
    Component.onCompleted: retainedEntry = currentEntry
    readonly property var entry: currentEntry || retainedEntry
    readonly property var info: entry && entry.url ? Object.assign({}, DesktopFiles.info(entry.url), {
                                                                       isDirectory: entry.kind === "folder",
                                                                       icon: entry.icon
                                                                   }) : ({})
    DockFileIcon {
        anchors.fill: parent
        info: root.info
        visible: !root.folderModel || root.folderModel.count === 0
    }
    Loader {
        id: stack
        active: root.visible && !!root.entry && root.entry.kind === "folder" && root.entry.display === "stack"
                && !!root.info.available
        sourceComponent: DockFolderModel {
            folder: root.entry.url
            sort: root.entry.sort
        }
    }
    Repeater {
        model: root.folderModel ? Math.min(3, root.folderModel.count) : 0
        DockFileIcon {
            required property int index
            info: root.folderModel?.get(index) ?? ({})
            transformed: true
            width: parent.width * 0.85
            height: width
            x: (parent.width - width) / 2 + index * 2
            y: (parent.height - height) / 2 - index * 3
            rotation: (index - 1) * 9
            z: 3 - index
        }
    }
}
