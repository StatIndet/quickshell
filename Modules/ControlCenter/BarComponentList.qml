pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Components
import qs.Widgets.common

Item {
    id: root

    required property Flickable viewport
    required property string title
    required property var options
    required property var order
    required property var enabledIds
    property string dividerTitle: ""

    signal edited(var newOrder, var activeIds)

    readonly property real pitch: Metrics.controlHeightXL
    property string draggedId: ""
    property real pointerY: 0
    property real grabOffset: 0
    readonly property real dragY: {
        if (!draggedId)
            return 0;

        const point = viewport.contentItem.mapToItem(rows, 0, pointerY + viewport.contentY);
        return Math.max(0, Math.min(rows.height - pitch, point.y - grabOffset));
    }
    readonly property int targetIndex: Math.round(dragY / pitch)
    readonly property var preview: {
        if (!draggedId || !order.includes(draggedId))
            return order;

        const result = order.slice();
        result.splice(order.indexOf(draggedId), 1);
        result.splice(targetIndex, 0, draggedId);
        return result;
    }

    implicitHeight: heading.height + rows.height

    component ShiftAnimation: NumberAnimation {
        duration: Appearance.animation.standardSmall.duration
        easing.type: Appearance.animation.standardSmall.type
        easing.bezierCurve: Appearance.animation.standardSmall.bezierCurve
    }

    component Heading: Text {
        leftPadding: Metrics.spacingS
        height: root.pitch
        verticalAlignment: Text.AlignVCenter
        color: Appearance.colors.colOnSurface
        font.family: Fonts.ui
        font.pixelSize: Typography.bodyLarge.pixelSize
        font.weight: Font.Medium
        elide: Text.ElideRight
    }

    Heading {
        id: heading
        width: parent.width
        text: root.title
    }

    Item {
        id: rows
        y: heading.height
        width: parent.width
        height: root.order.length * root.pitch

        Heading {
            visible: root.dividerTitle.length > 0
            width: parent.width
            text: root.dividerTitle
            y: root.preview.indexOf("divider") * root.pitch

            Behavior on y {
                ShiftAnimation {}
            }
        }

        // Stable delegates keep the pointer grab while the preview changes.
        Repeater {
            model: root.options

            delegate: Rectangle {
                id: row

                required property var modelData
                readonly property string key: modelData.value
                readonly property bool dragging: root.draggedId === key
                readonly property int slot: root.preview.indexOf(key)
                readonly property int divider: root.preview.indexOf("divider")

                width: rows.width
                height: root.pitch - Metrics.spacingXXS
                y: dragging ? root.dragY : slot * root.pitch
                z: dragging ? 1 : 0
                radius: Metrics.cornerXS
                topLeftRadius: dragging || slot === 0 || slot === divider + 1 ? Metrics.cornerM : radius
                topRightRadius: topLeftRadius
                bottomLeftRadius: dragging || slot === root.order.length - 1 || slot === divider - 1 ? Metrics.cornerM :
                                                                                                       radius
                bottomRightRadius: bottomLeftRadius
                color: dragging ? Appearance.colors.colSecondaryContainer : dragArea.containsMouse
                                  ? Appearance.colors.colSurfaceContainerHigh :
                                    Appearance.colors.colSurfaceContainer

                Behavior on y {
                    enabled: !row.dragging
                    ShiftAnimation {}
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Metrics.spacingM
                    anchors.rightMargin: Metrics.spacingL
                    spacing: Metrics.spacingM

                    MaterialSymbol {
                        text: "menu"
                        iconSize: Metrics.iconM
                        color: Appearance.colors.colOnSurfaceVariant
                    }

                    MaterialSymbol {
                        text: row.modelData.icon
                        iconSize: Metrics.iconM
                        color: Appearance.colors.colOnSurfaceVariant
                    }

                    Text {
                        Layout.fillWidth: true
                        text: row.modelData.label
                        color: Appearance.colors.colOnSurface
                        font.family: Fonts.ui
                        font.pixelSize: Typography.bodyLarge.pixelSize
                        elide: Text.ElideRight
                    }

                    StyledSwitch {
                        id: toggle
                        Accessible.name: row.modelData.label
                        checked: root.enabledIds.includes(row.key)
                        onToggled: {
                            const active = root.enabledIds.filter(id => id !== row.key);
                            if (checked)
                                active.push(row.key);
                            root.edited(root.order, active);
                        }
                    }
                }

                MouseArea {
                    id: dragArea
                    width: parent.width - toggle.width - Metrics.spacingL * 2
                    height: parent.height
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                    onPressed: mouse => {
                        root.viewport.cancelFlick();
                        root.grabOffset = mouse.y;
                        root.pointerY = mapToItem(root.viewport, mouse.x, mouse.y).y;
                    }
                    onPositionChanged: mouse => {
                        if (!pressed)
                            return;
                        root.pointerY = mapToItem(root.viewport, mouse.x, mouse.y).y;
                        if (!row.dragging && Math.abs(mouse.y - root.grabOffset)
                                >= Qt.styleHints.startDragDistance)
                            root.draggedId = row.key;
                    }
                    onReleased: {
                        if (!row.dragging)
                            return;
                        if (row.slot !== root.order.indexOf(row.key))
                            root.edited(root.preview, root.enabledIds);
                        root.draggedId = "";
                    }
                    onCanceled: root.draggedId = ""
                }
            }
        }
    }

    FrameAnimation {
        running: root.draggedId !== ""
        onTriggered: {
            const view = root.viewport;
            const edge = root.pitch;
            const distance = Math.min(0, root.pointerY - edge) + Math.max(0, root.pointerY - view.height
                                                                          + edge);
            if (distance === 0 || (distance < 0 && root.dragY <= 0) || (distance > 0 && root.dragY
                                                                        >= rows.height - edge))
                return;

            const speed = Math.max(-edge, Math.min(edge, distance)) * 10;
            view.contentY = Math.max(0, Math.min(view.contentHeight - view.height, view.contentY + speed
                                                 * frameTime));
        }
    }
}
