pragma ComponentBehavior: Bound

import QtQuick
import Clavis.Lyrics

LyricPlayback {
    id: root

    property bool vertical: false
    property string edge: "top"
    readonly property string artUrl: player ? player.trackArtUrl || "" : ""

    implicitWidth: (presenter.item as Item)?.implicitWidth ?? 0
    implicitHeight: (presenter.item as Item)?.implicitHeight ?? 0

    Loader {
        id: presenter

        anchors.fill: parent
        sourceComponent: root.vertical ? verticalComponent : horizontalComponent
    }

    Component {
        id: horizontalComponent

        HorizontalLyricsLayout {
            lyricsModel: root.lines
            currentLineIndex: root.lineIndex
            position: root.position
            artUrl: root.artUrl
            player: root.player
            status: Lyrics.status
            errorText: Lyrics.error
        }
    }

    Component {
        id: verticalComponent

        VerticalLyricsLayout {
            lyric: root.line
            position: root.position
            artUrl: root.artUrl
            player: root.player
            edge: root.edge
            status: Lyrics.status
            errorText: Lyrics.error
        }
    }
}
