pragma ComponentBehavior: Bound
import QtQuick
import Clavis.Runtime
import Quickshell.Wayland
import qs.Services

Item {
    id: root

    required property string dockEdge
    property var request: null
    property rect bounds
    property rect icon
    property point surfaceOffset
    property bool restoringClient: false
    property int pendingFrames: 0
    property bool genie: false
    property real progress: 0
    property real coverage: 1

    anchors.fill: parent
    visible: pendingFrames > 0 || motion.running || handoff.running

    // Freeze the actual magnified artwork, including its transforms. Hidden
    // docks use a small target at the corresponding edge, like niri-edge.
    function targetRect(rect) {
        const left = Math.max(0, rect.x);
        const top = Math.max(0, rect.y);
        const right = Math.min(width, rect.x + rect.width);
        const bottom = Math.min(height, rect.y + rect.height);
        if (right > left && bottom > top)
            return Qt.rect(left, top, right - left, bottom - top);
        const x = Math.max(0, Math.min(width - 32, rect.x));
        const y = Math.max(0, Math.min(height - 32, rect.y));
        if (dockEdge === "bottom")
            return Qt.rect(x, height - 32, 32, 32);
        return Qt.rect(dockEdge === "left" ? 0 : width - 32, y, 32, 32);
    }

    ScreencopyView {
        id: capture
        // Dwindle can change the aspect ratio after the first capture. Follow
        // client repaints through the handoff, then release the stream.
        live: !!root.request?.restore
        paintCursor: false
        captureSource: root.request ? WindowPreviewService.sourceFor(root.request.id) : null
        visible: false
        width: sourceSize.width / Screen.devicePixelRatio
        height: sourceSize.height / Screen.devicePixelRatio
        onHasContentChanged: if (hasContent)
                                 Qt.callLater(root.animate)
        onCaptureSourceChanged: {
            if (captureSource || !root.request)
                return;
            root.reveal();
            root.pendingFrames = 0;
            timeout.stop();
            motion.stop();
            handoff.stop();
            root.request = null;
        }
    }

    // Keep the provider stable between successive captures. Recreating an
    // item layer leaves ShaderEffect bound to the previous texture provider.
    ShaderEffectSource {
        id: snapshot
        sourceItem: root.visible ? capture : null
        visible: false
        smooth: true
    }

    ShaderEffect {
        // Bound fragment work to the union of the window and the icon.
        x: Math.floor(Math.min(root.bounds.x, root.icon.x))
        y: Math.floor(Math.min(root.bounds.y, root.icon.y))
        width: Math.ceil(Math.max(root.bounds.right, root.icon.right)) - x
        height: Math.ceil(Math.max(root.bounds.bottom, root.icon.bottom)) - y
        opacity: root.coverage

        readonly property var source: snapshot
        readonly property vector4d area: Qt.vector4d(x, y, width, height)
        readonly property rect window_rect: root.bounds
        readonly property rect target_rect: root.icon
        readonly property real pixelScale: Screen.devicePixelRatio
        readonly property real edge: !root.genie ? -1 : root.dockEdge === "bottom" ? 0 : root.dockEdge
                                                                                     === "left" ? 1 : 2
        readonly property real morph: root.progress
        readonly property real restoring: root.request?.restore ? 1 : 0
        fragmentShader: "qrc:/clavis/shaders/dock-minimize.frag.qsb"
    }

    function start(action, artwork, offset) {
        if (request)
            return;
        action.handled = true;
        genie = DockService.minimizeAnimation === "genie";
        coverage = 1;
        icon = targetRect(artwork);
        surfaceOffset = offset;
        HyprlandService.refreshWindows();
        timeout.start();
        request = action;
    }

    function move(animated = false) {
        return !WindowPreviewService.suspended && HyprlandService.moveMinimized(request.id, request.restore,
                                                                                request.output, animated);
    }

    function reveal() {
        if (restoringClient) {
            restoringClient = false;
            HyprlandService.finishRestore(request.id);
        }
    }
    Component.onDestruction: reveal()

    function animate() {
        if (!request || !capture.hasContent || !timeout.running || restoringClient)
            return;
        // Seed the animation while the window is still on its special workspace.
        if (request.restore) {
            restoringClient = move(true);
            if (!restoringClient) {
                timeout.stop();
                request = null;
            }
            return;
        }
        const rect = HyprlandService.windowBounds(request.id);
        if (!rect || rect.width <= 0 || rect.height <= 0) {
            timeout.stop();
            move();
            request = null;
            return;
        }
        beginMotion(rect);
    }

    Connections {
        target: HyprlandService
        function onRestoreLayout(id, rect) {
            if (root.restoringClient && root.request.id === id)
                root.beginMotion(rect);
        }
    }

    function beginMotion(rect) {
        bounds = Qt.rect(rect.x - surfaceOffset.x, rect.y - surfaceOffset.y, rect.width, rect.height);
        progress = request.restore ? 1 : 0;
        motion.from = progress;
        motion.to = 1 - progress;
        if (request.restore) {
            timeout.stop();
            motion.start();
        } else {
            // The first swap may already be in flight when screencopy completes.
            // Submit one more frame with the snapshot before hiding the client.
            pendingFrames = 2;
        }
    }

    Connections {
        target: root.pendingFrames > 0 ? root.Window.window : null
        function onFrameSwapped() {
            if (!root.pendingFrames)
                return;
            if (root.pendingFrames === 2) {
                root.pendingFrames = 1;
                root.Window.window.update();
                return;
            }
            timeout.stop();
            if (root.move())
                motion.start();
            else
                root.request = null;
            root.pendingFrames = 0;
        }
    }

    // Keep the live surface over the client while Hyprland commits its reveal.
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
            root.pendingFrames = 0;
            if (root.restoringClient)
                root.reveal();
            else
                root.move();
            root.request = null;
        }
    }
    NumberAnimation {
        id: motion
        target: root
        property: "progress"
        duration: root.genie ? 550 : 280
        easing.type: root.genie ? Easing.Linear : Easing.OutCubic
        onFinished: {
            if (root.restoringClient) {
                root.reveal();
                handoff.start();
            } else
                root.request = null;
        }
    }
}
