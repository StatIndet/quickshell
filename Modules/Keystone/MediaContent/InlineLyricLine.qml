pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Modules.Keystone.LyricsContent

LyricLineView.Line {
    id: root

    readonly property var line: modelData
    required property bool waiting
    readonly property var words: line.words ?? []
    readonly property int rowHeight: 29

    Column {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        spacing: 2

        Text {
            id: sentence

            width: parent.width
            visible: !root.words.length
            text: root.line.text
            color: Appearance.colors.colOnSurface
            font.family: Fonts.lyricFamily(text)
            font.pixelSize: 20
            font.weight: Font.Bold
            textFormat: Text.PlainText
            opacity: root.waiting ? 0.52 : 1
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }

        Item {
            width: parent.width
            visible: !!root.words.length
            height: Math.min(2 * root.rowHeight, flow.implicitHeight)
            clip: flow.implicitHeight > height

            Flow {
                id: flow

                // For a two-row line choose the break with the closest row
                // widths. Keep the full viewport for longer scrolling lines.
                width: {
                    const limit = parent.width;
                    const breaks = [];
                    let total = 0;
                    for (let i = 0; i < segments.count; ++i) {
                        const word = segments.itemAt(i) as LyricWord;
                        if (!word)
                            return limit;
                        total += word.implicitWidth;
                        if (total > 2 * limit)
                            return limit;
                        breaks.push(total);
                    }
                    if (total <= limit)
                        return limit;
                    let best = limit;
                    for (const left of breaks)
                        best = Math.min(best, Math.max(left, total - left));
                    return Math.min(limit, Math.ceil(best));
                }
                y: -Math.max(0, activeRow - root.rowHeight)
                readonly property real activeRow: {
                    if (implicitHeight <= 2 * root.rowHeight)
                        return 0;
                    for (let i = segments.count - 1; i >= 0; --i) {
                        const word = segments.itemAt(i) as LyricWord;
                        if (word && word.segment.start <= root.position)
                            return word.y;
                    }
                    return 0;
                }
                Behavior on y {
                    enabled: targetValue < flow.y && flow.y - targetValue <= root.rowHeight
                    NumberAnimation {
                        duration: 180
                        easing.type: Easing.OutCubic
                    }
                }

                Repeater {
                    id: segments
                    model: root.words
                    delegate: LyricWord {
                        required property var modelData
                        required property int index
                        segment: modelData
                        position: root.position
                        finalWord: index === root.words.length - 1
                        width: Math.min(flow.width, implicitWidth)
                        height: root.rowHeight
                        font: sentence.font
                    }
                }
            }
        }

        Text {
            width: parent.width
            visible: text.length > 0
            text: root.line.translation ?? ""
            textFormat: Text.PlainText
            font.family: Fonts.lyricFamily(text)
            font.pixelSize: 14
            font.weight: Font.Medium
            color: Appearance.colors.colOnSurfaceVariant
            // Let the translation clear the baseline before the next line rises.
            opacity: 0.85 * root.opacity
            elide: Text.ElideRight
        }
    }
}
