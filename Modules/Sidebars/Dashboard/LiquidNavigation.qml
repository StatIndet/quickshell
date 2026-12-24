pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.Common
import qs.Components

Item {
    id: root
    objectName: "pageNavigation"
    required property int currentIndex
    required property var tabs
    signal selected(int index)
    implicitWidth: 274
    implicitHeight: 62
    readonly property int lastIndex: Math.max(0, tabs.length - 1)
    readonly property real pitch: (width - 16) / Math.max(1, tabs.length)
    readonly property real baseLensWidth: pitch + 8
    property real lens: currentIndex
    property real lensTarget: currentIndex
    property real lensVelocity: 0
    property real lift: 0
    property real liftTarget: 0
    property real liftVelocity: 0
    property real jelly: 0
    property real jellyVelocity: 0
    property real swell: 0
    property real swellVelocity: 0
    property real overpull: 0
    property real pullTarget: 0
    property real pullVelocity: 0
    property real hoverPosition: currentIndex
    property real hoverTarget: currentIndex
    property real hoverVelocity: 0
    property real hoverShow: 0
    property real hoverShowVelocity: 0
    property bool keyboardFocus: false
    property bool dropping: false
    property bool dragging: false
    property real pressX: 0
    property real lastX: 0
    property real lastTime: 0
    property real pointerVelocity: 0
    property real pointerTarget: currentIndex
    property bool animating: true
    property int hoverIndex: -1
    property real cursorPosition: currentIndex
    // Masked content is magnified twice: by the lens and by the whole-bar press.
    readonly property size contentTextureSize: Qt.size(Math.ceil(width * Math.max(1, Screen.devicePixelRatio)
                                                                 * 2), Math.ceil(height * Math.max(1,
                                                                                                   Screen.devicePixelRatio)
                                                                                 * 2))
    readonly property real pressScale: 1 + swell * Math.min(0.25, 16 / width)
    readonly property real lensWidth: (baseLensWidth + 16 * lift) * (1 + jelly)
    readonly property real lensHeight: (height - 8 + 16 * lift) * (1 - 1.4 * jelly)
    readonly property real lensLeft: 8 + (lens + 0.5) * pitch - lensWidth / 2
    readonly property real lensTop: (height - lensHeight) / 2
    function clamp(value, low, high) {
        return Math.max(low, Math.min(high, value));
    }
    function rubberBand(value, limit) {
        return Math.sign(value) * limit * (1 - 1 / (Math.abs(value) * 0.55 / limit + 1));
    }
    // Wallpaper LiquidNavigation uses the closed-form damped spring for each frame.
    function spring(x, velocity, target, stiffness, ratio, dt) {
        const omega = Math.sqrt(stiffness);
        const displacement = x - target;
        if (Math.abs(ratio - 1) < 0.00001) {
            const c = velocity + omega * displacement;
            const decay = Math.exp(-omega * dt);
            return [target + (displacement + c * dt) * decay, (velocity - omega * c * dt) * decay];
        }
        if (ratio < 1) {
            const frequency = omega * Math.sqrt(1 - ratio * ratio);
            const decayRate = -ratio * omega;
            const sineCoefficient = (velocity - decayRate * displacement) / frequency;
            const decay = Math.exp(decayRate * dt);
            const cosine = Math.cos(frequency * dt), sine = Math.sin(frequency * dt);
            const offset = displacement * cosine + sineCoefficient * sine;
            return [target + decay * offset, decay * (decayRate * offset + frequency * (sineCoefficient
                                                                                        * cosine
                                                                                        - displacement
                                                                                        * sine))];
        }
        const delta = omega * Math.sqrt(ratio * ratio - 1);
        const r1 = -ratio * omega - delta, r2 = -ratio * omega + delta;
        const c2 = (velocity - r1 * displacement) / (r2 - r1), c1 = displacement - c2;
        return [target + c1 * Math.exp(r1 * dt) + c2 * Math.exp(r2 * dt), c1 * r1 * Math.exp(r1 * dt) + c2
                * r2 * Math.exp(r2 * dt)];
    }
    function position(x) {
        const value = (x - 8) / pitch - 0.5;
        return value < 0 ? rubberBand(value, 0.35) : value > lastIndex ? lastIndex + rubberBand(value - lastIndex,
                                                                                                0.35) : value;
    }
    function settle(index) {
        lensTarget = index;
        animating = true;
    }
    function lean() {
        if (!pointer.pressed)
            settle(hoverIndex === currentIndex ? currentIndex + (cursorPosition - currentIndex) * 0.2 :
                                                 currentIndex);
    }
    function hoverAt(x) {
        cursorPosition = position(x);
        hoverIndex = clamp(Math.round(cursorPosition), 0, lastIndex);
        hoverTarget = hoverIndex + (cursorPosition - hoverIndex) * 0.2;
        animating = true;
        lean();
    }
    onCurrentIndexChanged: lean()
    function advance(dt) {
        dt = Math.min(0.032, dt);
        const following = pointer.pressed && dragging;
        const k = following ? 1024 : 4 * Math.PI * Math.PI / (0.4 * 0.4);
        const damping = following ? 0.9 : 0.85;
        const acceleration = k * (lensTarget - lens) - 2 * damping * Math.sqrt(k) * lensVelocity;
        const brake = Math.max(0, -acceleration * Math.sign(lensVelocity));
        const jellyTarget = 0.2 * Math.tanh(Math.abs(lensVelocity) / 3) - 0.15 * Math.tanh(brake / 25);
        let s = spring(lens, lensVelocity, lensTarget, k, damping, dt);
        lens = s[0];
        lensVelocity = s[1];
        s = spring(jelly, jellyVelocity, jellyTarget, 100, 0.4, dt);
        jelly = s[0];
        jellyVelocity = s[1];
        s = spring(lift, liftVelocity, liftTarget, 4 * Math.PI * Math.PI / (0.25 * 0.25), 1, dt);
        lift = s[0];
        liftVelocity = s[1];
        const swellTarget = pointer.pressed ? 1 : hoverIndex >= 0 ? 0.4 : 0;
        const swellK = pointer.pressed || hoverIndex < 0 ? 311 : 4 * Math.PI * Math.PI / 0.25;
        s = spring(swell, swellVelocity, swellTarget, swellK, pointer.pressed || hoverIndex < 0 ? 0.593 : 0.68,
                   dt);
        swell = s[0];
        swellVelocity = s[1];
        s = spring(overpull, pullVelocity, pullTarget, pointer.pressed ? 4 * Math.PI * Math.PI / (0.12 * 0.12) : 311,
                   pointer.pressed ? 1 : 0.593, dt);
        overpull = s[0];
        pullVelocity = s[1];
        s = spring(hoverPosition, hoverVelocity, hoverTarget, 4 * Math.PI * Math.PI / (0.26 * 0.26), 0.82,
                   dt);
        hoverPosition = s[0];
        hoverVelocity = s[1];
        const showTarget = hoverIndex >= 0 && !pointer.pressed ? 1 : 0;
        s = spring(hoverShow, hoverShowVelocity, showTarget, 4 * Math.PI * Math.PI / 0.04, 1, dt);
        hoverShow = s[0];
        hoverShowVelocity = s[1];
        if (dropping && lift >= 0.975 && Math.abs(lensTarget - lens) <= 0.04) {
            dropping = false;
            liftTarget = 0;
        }
        if (!pointer.pressed && !dropping && Math.abs(lensTarget - lens) < 0.0004 && Math.abs(lensVelocity) < 0.002
                && Math.abs(lift) < 0.001 && Math.abs(jelly) < 0.001 && Math.abs(swell - swellTarget) < 0.001
                && Math.abs(swellVelocity) < 0.002 && Math.abs(overpull) < 0.001 && Math.abs(pullVelocity)
                < 0.002 && Math.abs(hoverShow - showTarget) < 0.001 && Math.abs(hoverShowVelocity) < 0.002
                && Math.abs(hoverPosition - hoverTarget) < 0.001 && Math.abs(hoverVelocity) < 0.002) {
            lens = lensTarget;
            lift = 0;
            jelly = 0;
            swell = swellTarget;
            overpull = 0;
            hoverShow = showTarget;
            hoverPosition = hoverTarget;
            animating = false;
        }
    }
    FrameAnimation {
        running: root.animating
        onTriggered: root.advance(frameTime)
    }

    component Destinations: Item {
        id: destinations
        property bool magnified: false
        property color ink: Appearance.colors.colOnSurfaceVariant
        layer.textureSize: root.contentTextureSize
        Repeater {
            model: root.tabs
            Item {
                id: destination
                required property int index
                required property var modelData
                x: 8 + index * root.pitch
                width: root.pitch
                height: root.height
                readonly property real parallaxTarget: root.hoverIndex === index && !pointer.pressed ? (
                                                                                                           root.cursorPosition
                                                                                                           - index)
                                                                                                       * 0.1 : 0
                property real parallax: 0
                property real parallaxVelocity: 0
                FrameAnimation {
                    running: root.animating
                    onTriggered: {
                        const state = root.spring(destination.parallax, destination.parallaxVelocity,
                                                  destination.parallaxTarget, 4 * Math.PI * Math.PI / (0.26
                                                                                                       * 0.26), 0.82,
                                                  Math.min(frameTime, 0.032));
                        destination.parallax = state[0];
                        destination.parallaxVelocity = state[1];
                    }
                }
                Column {
                    anchors.centerIn: parent
                    spacing: 2
                    transform: Translate {
                        x: destination.parallax * root.pitch
                    }
                    scale: destinations.magnified ? 1 + root.lift * 0.16 : 1
                    MaterialSymbol {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 28
                        height: 28
                        text: destination.modelData.icon
                        iconSize: 24
                        fill: 1
                        renderType: Text.CurveRendering
                        color: destinations.ink
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: destination.modelData.label
                        color: destinations.ink
                        font.family: Fonts.ui
                        renderType: Text.CurveRendering
                        font.pixelSize: 10
                        font.weight: Font.Medium
                    }
                }
            }
        }
    }
    Item {
        id: visual
        objectName: "navigationVisual"
        anchors.fill: parent
        transform: [
            Scale {
                origin.x: root.width / 2
                origin.y: root.height / 2
                xScale: root.pressScale * (1 + Math.abs(root.overpull) / root.width * 0.5)
                yScale: root.pressScale
            },
            Translate {
                x: root.overpull
            }
        ]
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Appearance.m3colors.m3surfaceContainer
        }
        Rectangle {
            x: root.clamp(8 + (root.hoverPosition + 0.5) * root.pitch - root.baseLensWidth / 2, 4, root.width
                          - 4 - root.baseLensWidth)
            y: 4
            width: root.baseLensWidth
            height: root.height - 8
            radius: height / 2
            color: Appearance.applyAlpha(Appearance.colors.colOnSurface, 0.08 * root.hoverShow)
        }
        Rectangle {
            id: lensShape
            objectName: "navigationLens"
            x: root.lensLeft
            y: root.lensTop
            width: root.lensWidth
            height: root.lensHeight
            radius: height / 2
            color: Qt.tint(Appearance.m3colors.m3surfaceContainerHigh, Appearance.applyAlpha(
                               Appearance.colors.colOnSurface, 0.08 * root.clamp(root.lift, 0, 1)))
            border.width: root.clamp(root.lift, 0, 1)
            border.color: Appearance.applyAlpha(Appearance.colors.colOnSurface, 0.08)
        }
        Item {
            id: lensMask
            layer.textureSize: root.contentTextureSize
            anchors.fill: parent
            visible: false
            layer.enabled: true
            Rectangle {
                x: root.lensLeft
                y: root.lensTop
                width: root.lensWidth
                height: root.lensHeight
                radius: height / 2
                color: "white"
            }
        }
        Destinations {
            anchors.fill: parent
            layer.enabled: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskInverted: true
                maskSource: lensMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1
            }
        }
        Destinations {
            anchors.fill: parent
            magnified: true
            ink: Appearance.colors.colPrimary
            layer.enabled: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: lensMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: "transparent"
            border.width: root.activeFocus && root.keyboardFocus ? 2 : 0
            border.color: Appearance.colors.colPrimary
        }
    }
    Repeater {
        model: root.tabs
        Item {
            required property int index
            required property var modelData
            x: 8 + index * root.pitch
            width: root.pitch
            height: root.height
            Accessible.role: Accessible.PageTab
            Accessible.name: modelData.label
            Accessible.selected: root.currentIndex === index
            Accessible.onPressAction: root.selected(index)
        }
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        hoverEnabled: true
        preventStealing: true
        cursorShape: Qt.PointingHandCursor
        onEntered: root.hoverAt(mouseX)
        onExited: {
            root.hoverIndex = -1;
            root.animating = true;
            root.lean();
        }
        onPressed: mouse => {
            root.keyboardFocus = false;
            root.forceActiveFocus(Qt.MouseFocusReason);
            root.pressX = mouse.x;
            root.lastX = mouse.x;
            root.lastTime = Date.now();
            root.pointerVelocity = 0;
            root.dragging = false;
            root.dropping = false;
            root.liftTarget = 1;
            root.pullTarget = 0;
            root.pointerTarget = root.clamp(Math.round(root.position(mouse.x)), 0, root.lastIndex);
            root.settle(root.pointerTarget);
        }
        onPositionChanged: mouse => {
            if (!pressed) {
                root.hoverAt(mouse.x);
                return;
            }
            const now = Date.now(), dt = Math.max(1, now - root.lastTime);
            root.pointerVelocity = root.pointerVelocity * 0.35 + (mouse.x - root.lastX) * 1000 / dt * 0.65;
            root.lastX = mouse.x;
            root.lastTime = now;
            if (!root.dragging && Math.abs(mouse.x - root.pressX) < 6)
                return;
            root.dragging = true;
            root.pointerTarget = root.position(mouse.x);
            root.settle(root.pointerTarget);
            const extra = mouse.x - root.clamp(mouse.x, 0, width);
            root.pullTarget = root.rubberBand(extra, height * 7 / 32);
        }
        onReleased: mouse => {
            let index = root.clamp(Math.round(root.pointerTarget), 0, root.lastIndex);
            if (root.dragging) {
                const projected = Math.round(root.pointerTarget + root.pointerVelocity / root.pitch * 0.1);
                index = root.clamp(projected, Math.max(0, index - 1), Math.min(root.lastIndex, index + 1));
            }
            root.dragging = false;
            root.dropping = true;
            root.pullTarget = 0;
            root.settle(index);
            if (index !== root.currentIndex)
                root.selected(index);
            if (containsMouse)
                root.hoverAt(mouse.x);
            else
                root.hoverIndex = -1;
        }
        onCanceled: {
            root.dragging = false;
            root.dropping = true;
            root.pullTarget = 0;
            root.settle(root.currentIndex);
        }
    }
    Keys.onLeftPressed: {
        root.keyboardFocus = true;
        root.selected(Math.max(0, currentIndex - 1));
    }
    Keys.onRightPressed: {
        root.keyboardFocus = true;
        root.selected(Math.min(lastIndex, currentIndex + 1));
    }
    activeFocusOnTab: true
}
