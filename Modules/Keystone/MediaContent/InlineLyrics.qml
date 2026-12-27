pragma ComponentBehavior: Bound

import QtQuick
import Clavis.Lyrics
import qs.Common
import qs.Services
import qs.Modules.Keystone.LyricsContent

LyricPlayback {
    id: root

    player: MediaManager.active

    LyricLineView {
        anchors.fill: parent
        model: root.lines
        lineIndex: root.lineIndex
        position: root.position

        delegate: InlineLyricLine {
            waiting: root.hasTiming && root.lineIndex < 0
            transformOrigin: Item.Left
        }
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        visible: !root.line
        font.family: Fonts.ui
        font.pixelSize: 15
        color: Appearance.colors.colOnSurfaceVariant
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        text: Lyrics.status === "loading" ? qsTranslate("HorizontalLyricsLayout", "Loading lyrics…") :
                                            Lyrics.status === "error" ? Lyrics.error || qsTranslate(
                                                                            "HorizontalLyricsLayout",
                                                                            "Failed to load lyrics") :
                                                                        qsTranslate("HorizontalLyricsLayout",
                                                                                    "No lyrics available")
    }
}
