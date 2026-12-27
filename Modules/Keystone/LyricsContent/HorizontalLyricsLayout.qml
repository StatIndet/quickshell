pragma ComponentBehavior: Bound

import QtQuick
import qs.Common

Item {
    id: root

    required property var lyricsModel
    required property int currentLineIndex
    required property real position
    required property string artUrl
    required property var player
    required property string status
    required property string errorText
    readonly property int currentTextWidth: Math.max(350, Math.min(lyricsView.currentItem?.implicitWidth ?? 0,
                                                                   800))

    implicitWidth: 102 + currentTextWidth
    implicitHeight: 42

    LyricsAlbumArt {
        id: albumArt

        anchors.left: parent.left
        anchors.leftMargin: 15
        anchors.verticalCenter: parent.verticalCenter
        sourceUrl: root.artUrl
    }

    LyricLineView {
        id: lyricsView

        anchors.left: albumArt.right
        anchors.leftMargin: 12
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: root.currentTextWidth
        model: root.lyricsModel
        lineIndex: root.currentLineIndex
        position: root.position

        delegate: LyricLineView.Line {
            id: lineItem

            readonly property bool timed: !!modelData.words?.length
            implicitWidth: Math.ceil(run.implicitWidth)

            LyricRun {
                id: run

                anchors.verticalCenter: parent.verticalCenter
                segments: lineItem.timed ? lineItem.modelData.words : [lineItem.modelData]
                family: Fonts.lyricFamily(lineItem.modelData.text)
                position: lineItem.position
                opacity: !lineItem.timed && lineItem.modelData.time >= 0 && root.currentLineIndex < 0 ? 0.52 :
                                                                                                        1
                x: {
                    const available = lineItem.width;
                    if (width <= available)
                        return (available - width) / 2;
                    if (!lineItem.timed)
                        return 0;
                    return Math.max(available - width, Math.min(0, available / 2 - sungWidth()));
                }
            }
        }
    }

    Text {
        anchors.centerIn: lyricsView
        width: lyricsView.width - 12
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        color: Appearance.applyAlpha(Appearance.colors.colOnLayer0, 0.65)
        font.family: Fonts.ui
        font.pixelSize: 13
        visible: root.status !== "ready"
        text: root.status === "loading" ? qsTr("Loading lyrics…") : root.status === "error" ? root.errorText
                                                                                              || qsTr("Failed to load lyrics") :
                                                                                              qsTr("No lyrics available")
    }

    LyricsSpectrum {
        anchors.right: parent.right
        anchors.rightMargin: 15
        anchors.verticalCenter: parent.verticalCenter
        width: 21
        height: 21
        player: root.player
    }
}
