import QtQuick

MouseArea {
    id: source
    required property var board
    required property var payload
    signal activate
    signal context(point pos)
    property point start
    property bool moved: false

    anchors.fill: parent
    preventStealing: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    cursorShape: moved && pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor
    onPressed: mouse => {
        start = mapToItem(board, mouse.x, mouse.y);
        moved = false;
    }
    onPositionChanged: mouse => {
        if (!(pressedButtons & Qt.LeftButton))
            return;
        const pos = mapToItem(board, mouse.x, mouse.y);
        if (!moved && Math.hypot(pos.x - start.x, pos.y - start.y) >= Qt.styleHints.startDragDistance) {
            moved = true;
            board.begin(payload);
        }
        if (moved)
            board.updateDrag(pos);
    }
    onReleased: mouse => {
        const pos = mapToItem(board, mouse.x, mouse.y);
        if (moved) {
            board.updateDrag(pos);
            board.drop();
        } else if (containsMouse || contains(Qt.point(mouse.x, mouse.y))) {
            if (mouse.button === Qt.RightButton)
                context(pos);
            else
                activate();
        }
    }
    onCanceled: board.cancelDrag()
}
