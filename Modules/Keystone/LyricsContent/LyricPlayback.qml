pragma ComponentBehavior: Bound

import QtQuick
import Clavis.Lyrics
import qs.Services

Item {
    id: root

    required property var player
    readonly property var lines: Lyrics.lyrics
    readonly property bool hasTiming: Lyrics.hasSynchronizedLyrics
    readonly property int lineIndex: player && lines.length && hasTiming ? Lyrics.indexForTime(position) : -1
    readonly property var line: lines[Math.max(0, lineIndex)]
    readonly property var words: line?.words ?? []
    property real position: 0

    function sample() {
        position = Math.max(0, Number(player?.position) || 0);
    }

    Component.onCompleted: sample()
    onPlayerChanged: sample()
    onVisibleChanged: if (visible)
                          sample()

    // The shared tick handles seeks and pauses. Only interpolate between ticks
    // for a visible line that has word timing.
    Connections {
        target: MediaManager
        function onCurrentPositionChanged() {
            if (root.player === MediaManager.active)
                root.position = MediaManager.currentPosition;
        }
    }

    FrameAnimation {
        running: root.visible && root.words.length > 0 && !!root.player?.isPlaying
        onTriggered: root.sample()
    }
}
