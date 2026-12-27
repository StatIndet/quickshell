pragma ComponentBehavior: Bound

import QtQuick

Row {
    id: root

    required property var segments
    required property real position
    required property string family
    property bool topDown: false
    property bool finalRun: true
    readonly property font lyricFont: Qt.font({
                                                  family: root.family,
                                                  pixelSize: 15,
                                                  weight: Font.Bold
                                              })

    // Follow the current word when a line is wider than the island.
    function sungWidth() {
        for (let i = words.count - 1; i >= 0; --i) {
            const word = words.itemAt(i) as LyricWord;
            if (word && word.progress > 0)
                return word.x + word.width * word.progress;
        }
        return 0;
    }

    Repeater {
        id: words
        model: root.segments
        delegate: LyricWord {
            required property var modelData
            required property int index
            segment: modelData
            font: root.lyricFont
            finalWord: root.finalRun && index === words.count - 1
            position: root.position
            topDown: root.topDown
        }
    }
}
