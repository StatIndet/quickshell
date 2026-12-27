import QtQuick
import qs.Widgets.common

StyledListView {
    required property int lineIndex
    required property real position
    property int previousIndex: -1

    interactive: false
    animateAppearance: false
    showVerticalScrollBar: false
    currentIndex: count ? Math.max(0, lineIndex) : -1
    highlightRangeMode: ListView.StrictlyEnforceRange
    preferredHighlightBegin: 0
    preferredHighlightEnd: 0
    highlightMoveDuration: 260
    highlightMoveVelocity: -1

    // Allow one shared position tick of latency for line-only lyrics.
    // Roll forward at the start of a line, snap on a seek or a repeat.
    onCurrentIndexChanged: {
        const atStart = position - (model?.[currentIndex]?.time ?? 0) <= 0.3;
        if (currentIndex >= 0 && (currentIndex !== previousIndex + 1 || !atStart))
            positionViewAtIndex(currentIndex, ListView.Beginning);
        previousIndex = currentIndex;
    }

    component Line: Item {
        id: verse

        required property var modelData
        required property int index
        readonly property LyricLineView view: ListView.view as LyricLineView
        readonly property bool current: index === view.currentIndex
        readonly property real distance: (y - view.contentY) / height
        readonly property real position: current ? view.position : index < view.currentIndex ? Infinity : 0

        width: view.width
        height: Math.max(1, view.height)
        opacity: Math.max(0, 1 - Math.abs(distance) * (current ? 1.18 : 2.4))
        scale: 0.97 + 0.03 * opacity
        transform: Translate {
            // Travel by one text row even when the panel also holds a translation.
            y: -Math.max(0, verse.height - 23) * verse.distance
        }
    }
}
