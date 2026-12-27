import QtQuick

Canvas {
    id: root

    property bool after: false
    property real along: 8
    property real depth: 14
    property color fillColor: "black"
    property real sideControl: 0.58
    property real edgeControl: 0.42

    width: along
    height: depth

    onPaint: {
        const context = getContext("2d");
        context.reset();
        context.clearRect(0, 0, width, height);
        context.fillStyle = fillColor;
        context.beginPath();
        if (!after) {
            context.moveTo(0, 0);
            context.lineTo(along, 0);
            context.lineTo(along, depth);
            context.bezierCurveTo(along, depth * sideControl, along * edgeControl, 0, 0, 0);
        } else {
            context.moveTo(along, 0);
            context.lineTo(0, 0);
            context.lineTo(0, depth);
            context.bezierCurveTo(0, depth * sideControl, along * (1 - edgeControl), 0, along, 0);
        }
        context.fill();
    }

    onAfterChanged: requestPaint()
    onAlongChanged: requestPaint()
    onDepthChanged: requestPaint()
    onFillColorChanged: requestPaint()
}
