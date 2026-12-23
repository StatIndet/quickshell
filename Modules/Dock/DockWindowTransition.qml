import QtQuick
import Quickshell.Wayland
import qs.Services
import "../../Common/functions/DockMotion.js" as DockMotion

ScreencopyView {
    id: root

    property var request: null
    property rect bounds
    property point icon
    property real iconSize
    property real progress: 0
    property real coverage: 1
    property point surfaceOffset
    readonly property real endScale: Math.min(1, iconSize / Math.max(1, bounds.width, bounds.height))

    live: false
    paintCursor: false
    captureSource: request ? WindowPreviewService.sourceFor(request.id) : null
    visible: motion.running || handoff.running
    width: bounds.width
    height: bounds.height
    scale: 1 + (endScale - 1) * progress
    x: bounds.x + (icon.x - width / 2 - bounds.x) * progress
    y: bounds.y + (icon.y - height / 2 - bounds.y) * progress
    opacity: coverage * Math.min(1, (1 - progress) * 4)

    function start(action, center, size, offset) {
        if (request)
            return;
        action.handled = true;
        coverage = 1;
        icon = center;
        iconSize = size;
        surfaceOffset = offset;
        HyprlandService.refreshWindows();
        timeout.start();
        request = action;
    }

    function move() {
        return !WindowPreviewService.suspended && HyprlandService.moveMinimized(request.id, request.restore,
                                                                                request.output);
    }

    function animate() {
        if (!request || !hasContent || !timeout.running)
            return;
        timeout.stop();
        const rect = HyprlandService.transitionBounds(request.id, request.restore);
        if (!rect || rect.width <= 0 || rect.height <= 0) {
            move();
            request = null;
            return;
        }
        bounds = Qt.rect(rect.x - surfaceOffset.x, rect.y - surfaceOffset.y, rect.width, rect.height);
        // Hide the real window after the first frame. On restore hand off at full size.
        if (!request.restore && !move()) {
            request = null;
            return;
        }
        motion.from = request.restore ? 1 : 0;
        motion.to = request.restore ? 0 : 1;
        motion.start();
    }

    onHasContentChanged: if (hasContent)
                             Qt.callLater(animate)
    onCaptureSourceChanged: if (!captureSource && request) {
                                timeout.stop();
                                motion.stop();
                                handoff.stop();
                                request = null;
                            }

    // Hyprland fades a window back in when it leaves a hidden workspace.
    // Keep the snapshot over that first dim frame, then release it.
    NumberAnimation {
        id: handoff
        target: root
        property: "coverage"
        to: 0
        duration: 150
        easing.type: Easing.InCubic
        onFinished: root.request = null
    }

    Timer {
        id: timeout
        interval: 150
        onTriggered: {
            root.move();
            root.request = null;
        }
    }
    NumberAnimation {
        id: motion
        target: root
        property: "progress"
        duration: DockMotion.enterDuration
        easing.type: Easing.InOutCubic
        onFinished: {
            if (root.request.restore && root.move())
                handoff.start();
            else
                root.request = null;
        }
    }
}
