pragma ComponentBehavior: Bound
import QtQuick
import qs.Common
import qs.Services
import "../../Common/functions/DockModel.js" as DockModel

Item {
    id: root

    property var app: null
    property rect origin
    property real progress: 0
    readonly property bool busy: !!app
    readonly property bool internal: busy && app.id === ApplicationService.settingsApplication.id
    readonly property bool ready: busy && (internal || HyprlandService.windows.some(w => w.isFocused
                                                                                         && DockModel.applicationForWindow(
                                                                                             w, ApplicationService.launcherApplications)
                                                                                         ?.id === root.app.id))
    signal failed

    function launch(entry, source) {
        if (busy || !entry || !source)
            return;
        if (!UiPreferences.startMenu.flip) {
            if (SpotlightAppUsage.launch(entry.id))
                StartMenuService.close();
            else
                failed();
            return;
        }
        origin = source.mapToItem(root, 0, 0, source.width, source.height);
        app = entry;
        // Opening Settings dismisses transient windows synchronously. Hand off
        // at the end of the flip so it cannot destroy the transition midway.
        if (!internal && !SpotlightAppUsage.launch(entry.id)) {
            app = null;
            failed();
            return;
        }
        flip.start();
    }

    visible: busy
    onReadyChanged: {
        if (ready && progress === 1 && !fade.running)
            fade.start();
    }

    Rectangle {
        id: face
        readonly property real t: root.progress
        readonly property bool front: t < 0.5
        width: root.origin.width + (root.width - root.origin.width) * t
        height: root.origin.height + (root.height - root.origin.height) * t
        x: root.origin.x * (1 - t)
        y: root.origin.y * (1 - t)
        scale: 1 + 0.08 * Math.sin(t * Math.PI)
        color: Appearance.applyAlpha(StartMenuColors.tint, 0.96)
        transform: Rotation {
            origin.x: face.width / 2
            origin.y: face.height / 2
            axis {
                x: 0
                y: 1
                z: 0
            }
            // Switch faces edge-on. Never mirror the reverse side's icon.
            angle: 180 * (face.front ? face.t : face.t - 1)
        }
        StartIcon {
            app: root.app
            anchors.centerIn: parent
            width: Math.min(parent.width, parent.height, face.front ? 76 : 164) * (face.front ? 0.7 : 0.88)
            height: width
        }
    }

    NumberAnimation on progress {
        id: flip
        running: false
        from: 0
        to: 1
        duration: 52000 / UiPreferences.startMenu.speed
        easing.type: Easing.InOutCubic
        onFinished: {
            if (root.ready)
                fade.start();
            else
                deadline.start();
        }
    }
    Timer {
        id: deadline
        interval: 950
        onTriggered: fade.start()
    }
    NumberAnimation on opacity {
        id: fade
        running: false
        to: 0
        duration: 15500 / UiPreferences.startMenu.speed
        onStarted: deadline.stop()
        onFinished: {
            const internalId = root.internal ? root.app.id : "";
            StartMenuService.close();
            if (internalId)
                SpotlightAppUsage.launch(internalId);
        }
    }
}
