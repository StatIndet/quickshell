pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Qt5Compat.GraphicalEffects
import qs.Common

Item {
    id: root

    required property var segment
    required property real position
    required property font font
    required property bool finalWord

    property bool topDown: false
    readonly property bool timed: segment.start !== undefined && segment.end !== undefined
    readonly property real duration: timed ? segment.end - segment.start : 0
    readonly property real progress: {
        if (!timed || position >= segment.end)
            return 1;
        if (position <= segment.start)
            return 0;
        return (position - segment.start) / duration;
    }
    // Keep the sweep exact, but let quick syllables finish rising together.
    readonly property real lift: timed ? Appearance.clamp01((position - segment.start) / Math.max(0.45,
                                                                                                  duration)) :
                                         0
    readonly property string spelling: segment.text.trim()
    readonly property bool sustained: duration >= 1 && spelling.length > 0 && spelling.length <= 7
    readonly property real strength: sustained ? Math.min(1, (duration - 0.6) * (finalWord ? 0.85 : 0.65)) : 0
    readonly property real pulse: strength * Math.sin(Math.PI * progress)
    readonly property bool sweeping: progress > 0 && progress < 1 && width > 0 && !!spelling
    readonly property bool effects: visible && GraphicsInfo.api !== GraphicsInfo.Software
    readonly property color ink: Appearance.colors.colOnSurface
    readonly property real dim: 0.4

    // Only split short, simple runs. Keep combining marks, emoji and joined
    // scripts shaped together, and leave spaces in the original advance.
    readonly property var pieces: {
        if (!sustained || !/^[a-zA-Z'’\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]+$/.test(spelling))
            return [segment.text];
        const letters = Array.from(spelling);
        const offset = segment.text.indexOf(spelling);
        letters[0] = segment.text.slice(0, offset) + letters[0];
        letters[letters.length - 1] += segment.text.slice(offset + spelling.length);
        return letters;
    }

    implicitWidth: glyphs.implicitWidth
    implicitHeight: Math.ceil(font.pixelSize * 1.4)

    // Neither the sweep nor the lift changes the layout geometry.
    // Allocate effect layers only while singing this word.
    Item {
        id: note
        readonly property int padding: 5
        anchors.fill: parent
        anchors.margins: -padding
        opacity: root.effects && root.sweeping ? 1 : root.dim + (1 - root.dim) * root.progress

        layer.enabled: root.effects && root.sweeping && root.sustained
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowHorizontalOffset: 0
            shadowVerticalOffset: 0
            shadowColor: root.ink
            shadowOpacity: root.pulse * (Appearance.m3colors.darkmode ? 0.72 : 0.4)
            shadowBlur: 0.9
            blurMax: 12
        }

        Item {
            anchors.fill: parent
            layer.enabled: root.effects && root.sweeping
            layer.effect: OpacityMask {
                maskSource: Rectangle {
                    id: sweep

                    width: note.width
                    height: note.height
                    readonly property real extent: root.topDown ? root.height : root.width
                    readonly property real span: root.topDown ? height : width
                    readonly property real feather: Math.min(root.font.pixelSize * 0.55, extent)
                    readonly property real edge: note.padding + (extent + feather) * root.progress
                    gradient: Gradient {
                        orientation: root.topDown ? Gradient.Vertical : Gradient.Horizontal
                        GradientStop {
                            position: Math.max(0, (sweep.edge - sweep.feather) / sweep.span)
                            color: "white"
                        }
                        GradientStop {
                            position: Math.min(1, sweep.edge / sweep.span)
                            color: Qt.rgba(1, 1, 1, root.dim)
                        }
                    }
                }
            }

            Row {
                id: glyphs
                x: note.padding
                y: note.padding

                Repeater {
                    model: root.pieces
                    delegate: Text {
                        id: glyph

                        required property int index
                        required property string modelData

                        // A sustained note opens from left to right. Derive the
                        // whole envelope from playback time, including on seek.
                        readonly property real stagger: 0.32 * index / root.pieces.length
                        readonly property real phase: Math.max(0, (root.lift - stagger) / (1 - stagger))
                        readonly property real wave: Math.sin(Math.PI * phase)
                        readonly property real emphasis: wave * root.strength

                        text: modelData
                        textFormat: Text.PlainText
                        font: root.font
                        color: root.ink
                        width: advance.width
                        height: root.height
                        verticalAlignment: Text.AlignVCenter
                        scale: 1 + emphasis * 0.085
                        transform: Translate {
                            x: (glyph.index - (root.pieces.length - 1) / 2) * glyph.emphasis * 0.75
                            y: -root.font.pixelSize * (0.05 * glyph.phase + 0.052 * glyph.wave + 0.055
                                                       * glyph.emphasis)
                        }
                    }
                }
            }
        }
    }
}
