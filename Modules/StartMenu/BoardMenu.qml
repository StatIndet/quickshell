pragma ComponentBehavior: Bound
import QtQuick
import qs.Common
import qs.Components

Item {
    id: root
    property var actions: []
    property point position
    visible: actions.length > 0
    signal dismissed

    function open(pos, items) {
        position = pos;
        actions = items;
        root.forceActiveFocus();
    }

    function close() {
        actions = [];
        dismissed();
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: root.close()
        onWheel: event => event.accepted = true
    }
    Rectangle {
        x: Math.max(0, Math.min(root.width - width, root.position.x))
        y: Math.max(0, Math.min(root.height - height, root.position.y))
        width: 244
        height: items.height + 12
        radius: 14
        color: Appearance.applyAlpha(Appearance.colors.colSurfaceContainer, 1)
        border.color: Appearance.colors.colOutlineVariant
        Column {
            id: items
            x: 6
            y: 6
            Repeater {
                model: root.actions
                delegate: Rectangle {
                    id: option
                    required property var modelData
                    width: 232
                    height: 42
                    radius: 9
                    color: hover.hovered ? Appearance.applyAlpha(Appearance.colors.colOnSurface, 0.1) :
                                           "transparent"
                    MaterialSymbol {
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !!option.modelData.symbol
                        text: option.modelData.symbol || ""
                        color: Appearance.colors.colOnSurface
                    }
                    Rectangle {
                        visible: !!option.modelData.size
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        width: 22
                        height: 22
                        color: "transparent"
                        border.color: Appearance.colors.colOnSurface
                        Rectangle {
                            anchors {
                                left: parent.left
                                bottom: parent.bottom
                            }
                            width: option.modelData.size === "small" ? 6 : option.modelData.size === "medium"
                                                                       ? 12 : 22
                            height: option.modelData.size === "large" ? 22 : option.modelData.size === "small" ? 6 :
                                                                                                                 12
                            color: Appearance.colors.colOnSurface
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        x: 48
                        text: option.modelData.label
                        font.family: Fonts.ui
                        font.pixelSize: 15
                        color: Appearance.colors.colOnSurface
                    }
                    MaterialSymbol {
                        anchors {
                            right: parent.right
                            rightMargin: 10
                            verticalCenter: parent.verticalCenter
                        }
                        visible: !!option.modelData.checked
                        text: "check"
                        color: Appearance.colors.colPrimary
                    }
                    HoverHandler {
                        id: hover
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            const run = option.modelData.run;
                            root.close();
                            run();
                        }
                    }
                }
            }
        }
    }
}
