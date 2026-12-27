pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import Quickshell
import qs.Services

Item {
    id: root

    required property FloatingWindow host
    required property color buttonColor
    required property color iconColor
    readonly property real reservedWidth: Math.max(leftButtons.width, rightButtons.width)
    readonly property alias searchSlot: slot
    property string hoveredButton: ""
    property string pressedButton: ""
    property string focusedButton: ""
    implicitHeight: Math.max(36, leftButtons.height, rightButtons.height)

    WindowButtonLayout {
        id: layout
        active: root.host.visible
    }

    GtkWindowControls {
        id: theme
        active: root.host.visible
        request: ({
                      layout: layout.left.join(",") + ":" + layout.right.join(","),
                      active: root.Window.active,
                      maximized: root.host.maximized,
                      hovered: root.hoveredButton,
                      pressed: root.pressedButton,
                      focused: root.focusedButton,
                      scale: root.Screen.devicePixelRatio
                  })
    }

    Item {
        id: slot
        anchors.centerIn: parent
        width: Math.max(0, Math.min(360, parent.width - 2 * root.reservedWidth))
        height: 36
    }

    MouseArea {
        anchors.left: leftButtons.right
        anchors.right: rightButtons.left
        height: parent.height
        onDoubleClicked: root.host.maximized = !root.host.maximized
        DragHandler {
            target: null
            onActiveChanged: {
                if (active)
                    root.host.startSystemMove();
            }
        }
    }

    component ButtonRow: Item {
        id: row

        required property var buttons
        required property var frame
        width: frame?.width ?? buttons.length * 36
        height: frame?.height ?? (buttons.length ? 36 : 0)
        anchors.verticalCenter: parent.verticalCenter

        Image {
            x: row.frame?.imageX ?? 0
            y: row.frame?.imageY ?? 0
            width: row.frame?.imageWidth ?? 0
            height: row.frame?.imageHeight ?? 0
            source: row.frame?.image ?? ""
            cache: false
        }

        Repeater {
            model: row.buttons
            RoundButton {
                id: button

                required property int index
                required property string modelData
                readonly property var geometry: row.frame?.buttons?.[modelData]
                readonly property bool restore: modelData === "maximize" && root.host.maximized
                x: geometry?.x ?? index * 36
                y: geometry?.y ?? 0
                width: geometry?.width ?? 36
                height: geometry?.height ?? 36
                hoverEnabled: true

                Binding {
                    button.background.visible: !button.geometry
                    button.contentItem.visible: !button.geometry
                }
                onHoveredChanged: {
                    if (hovered || root.hoveredButton === modelData)
                        root.hoveredButton = hovered ? modelData : "";
                }
                onPressedChanged: {
                    if (pressed || root.pressedButton === modelData)
                        root.pressedButton = pressed ? modelData : "";
                }
                onVisualFocusChanged: {
                    if (visualFocus || root.focusedButton === modelData)
                        root.focusedButton = visualFocus ? modelData : "";
                }
                Component.onDestruction: {
                    if (root.hoveredButton === modelData)
                        root.hoveredButton = "";
                    if (root.pressedButton === modelData)
                        root.pressedButton = "";
                    if (root.focusedButton === modelData)
                        root.focusedButton = "";
                }
                padding: 0
                topInset: 4
                bottomInset: 4
                leftInset: 4
                rightInset: 4
                Material.elevation: 0
                Material.background: root.buttonColor
                display: AbstractButton.IconOnly
                icon.name: "window-" + (restore ? "restore" : modelData) + "-symbolic"
                icon.width: 14
                icon.height: 14
                icon.color: root.iconColor
                text: modelData === "close" ? qsTr("Close") : modelData === "minimize" ? qsTr("Minimize") :
                                                                                         restore ? qsTr(
                                                                                                       "Restore") :
                                                                                                   qsTr("Maximize")
                ToolTip.text: text
                ToolTip.visible: hovered || visualFocus
                ToolTip.delay: 500
                onClicked: {
                    if (modelData === "close")
                        root.host.visible = false;
                    else if (modelData === "minimize")
                        root.host.minimized = true;
                    else
                        root.host.maximized = !root.host.maximized;
                }
            }
        }
    }

    ButtonRow {
        id: leftButtons
        anchors.left: parent.left
        buttons: layout.left
        frame: theme.frame?.left?.image ? theme.frame.left : null
    }

    ButtonRow {
        id: rightButtons
        anchors.right: parent.right
        buttons: layout.right
        frame: theme.frame?.right?.image ? theme.frame.right : null
    }
}
