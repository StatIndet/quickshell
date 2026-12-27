pragma ComponentBehavior: Bound

import QtQuick
import qs.Common

Item {
    id: root

    required property var lyric
    required property real position
    required property string artUrl
    required property var player
    required property string edge
    required property string status
    required property string errorText
    readonly property int padding: 15
    readonly property int contentSpacing: 12
    readonly property int tokenSpacing: 3
    readonly property int lyricWidth: 42
    readonly property real lyricExtent: Math.max(20, currentTokens.implicitHeight)

    // The column changes height with the line. Slide only the text in from
    // the screen edge so the cover and spectrum keep their anchors.
    property real reveal: 1

    onLyricChanged: {
        const elapsed = position - (lyric?.time ?? -1);
        if (visible && player?.isPlaying && elapsed >= 0 && elapsed <= 0.3)
            enter.restart();
        else
            enter.complete();
    }

    NumberAnimation on reveal {
        id: enter
        running: false
        from: 0.35
        to: 1
        duration: 240
        easing.type: Easing.OutCubic
    }

    // Keep Latin words rotated as a unit even if the timeline splits them into
    // syllables. Upright characters share their parent segment's time interval.
    function tokenize(line) {
        if (!line)
            return [];
        // Array.from in QML splits surrogate pairs. Keep common accents, flags
        // and joined emoji together when assigning upright glyphs their timing.
        const cluster =
              /[\u{1f1e6}-\u{1f1ff}]{2}|.(?:[\u0300-\u036f\ufe00-\ufe0f\u{1f3fb}-\u{1f3ff}]|\u200d.)*/gu;
        const letter = /[A-Za-z0-9\u00c0-\u00d6\u00d8-\u00f6\u00f8-\u024f]/;
        const punctuation = /['’\-….,!?]/;
        const result = [];
        let latinRun = null;
        for (const part of (line.words?.length ? line.words : [line])) {
            // Boundary spaces separate words without consuming note time.
            if (/^\s/.test(part.text))
                latinRun = null;
            const chars = part.text.trim().match(cluster) ?? [];
            for (let i = 0; i < chars.length; ) {
                const first = i;
                const character = chars[i++];
                if (/\s/.test(character)) {
                    latinRun = null;
                    continue;
                }
                const latin = letter.test(character) || (latinRun && punctuation.test(character));
                if (latin) {
                    while (i < chars.length && (letter.test(chars[i]) || punctuation.test(chars[i])))
                        ++i;
                }
                const segment = {
                    text: chars.slice(first, i).join("")
                };
                if (part.start !== undefined) {
                    const duration = part.end - part.start;
                    segment.start = part.start + duration * first / chars.length;
                    segment.end = part.start + duration * i / chars.length;
                }
                if (latin && latinRun) {
                    latinRun.parts.push(segment);
                } else {
                    const token = {
                        latin: !!latin,
                        parts: [segment]
                    };
                    result.push(token);
                    latinRun = latin ? token : null;
                }
            }
            if (/\s$/.test(part.text))
                latinRun = null;
        }
        return result;
    }

    implicitWidth: lyricWidth
    implicitHeight: padding + 26 + contentSpacing + lyricExtent + contentSpacing + 21 + padding

    LyricsAlbumArt {
        id: albumArt

        anchors.top: parent.top
        anchors.topMargin: root.padding
        anchors.horizontalCenter: parent.horizontalCenter
        sourceUrl: root.artUrl
    }

    Item {
        id: lyricSlot

        anchors.top: albumArt.bottom
        anchors.topMargin: root.contentSpacing
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.lyricWidth
        height: root.lyricExtent

        Column {
            id: currentTokens

            anchors.top: parent.top
            anchors.horizontalCenter: parent.horizontalCenter
            width: root.lyricWidth
            spacing: root.tokenSpacing
            opacity: root.reveal * (!root.lyric?.words?.length && root.position < root.lyric?.time ? 0.52 : 1)
            transform: Translate {
                x: (root.edge === "left" ? -5 : 5) * (1 - root.reveal)
            }

            Repeater {
                id: tokens
                model: root.tokenize(root.lyric)

                delegate: Item {
                    id: token
                    required property var modelData
                    required property int index
                    readonly property bool latin: modelData.latin

                    width: root.lyricWidth
                    height: latin ? run.implicitWidth : Math.max(18, run.implicitHeight)

                    LyricRun {
                        id: run

                        anchors.centerIn: parent
                        segments: token.modelData.parts
                        family: token.latin ? Fonts.lyricLatin : Fonts.lyricCjk
                        finalRun: token.index === tokens.count - 1
                        position: root.position
                        topDown: !token.latin
                        rotation: token.latin ? (root.edge === "left" ? -90 : 90) : 0
                    }
                }
            }
        }

        Text {
            anchors.centerIn: parent
            width: root.lyricWidth
            visible: root.status !== "ready"
            text: root.status === "loading" ? qsTr("Loading") : root.status === "error" ? qsTr("Failed") :
                                                                                          qsTr("Unavailable")
            color: Appearance.applyAlpha(Appearance.colors.colOnLayer0, 0.65)
            font.family: Fonts.ui
            font.pixelSize: 13
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WrapAnywhere
        }
    }

    LyricsSpectrum {
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.padding
        anchors.horizontalCenter: parent.horizontalCenter
        width: 21
        height: 21
        player: root.player
    }
}
