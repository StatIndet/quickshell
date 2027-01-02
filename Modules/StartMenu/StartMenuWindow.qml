pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services
import qs.Widgets.common

PanelWindow {
    id: root
    screen: StartMenuService.targetScreen
    visible: StartMenuService.active
    color: "transparent"
    exclusiveZone: 0
    WlrLayershell.namespace: "clavis-shell-start-menu"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors {
        left: true
        right: true
        top: true
        bottom: true
    }

    Rectangle {
        id: backdrop
        anchors.fill: parent
        color: Appearance.applyAlpha(StartMenuColors.tint, StartMenuColors.coverage * transition.opacity)
        Image {
            anchors.fill: parent
            source: Qt.resolvedUrl("../../assets/images/acrylic-grain.png")
            fillMode: Image.Tile
            opacity: 0.032 * transition.opacity
        }
        focus: true
        Keys.onEscapePressed: {
            if (contextMenu.visible)
                contextMenu.close();
            else if (board.editingDrag)
                board.cancelDrag();
            else if (!transition.busy && apps.searching)
                apps.clearSearch();
            else
                StartMenuService.close();
        }

        Item {
            id: desktop
            anchors.fill: parent
            anchors.margins: Math.min(52, root.height * 0.05)
            opacity: 1 - transition.progress
            scale: 1 - transition.progress * 0.08
            enabled: !transition.busy && !contextMenu.visible

            ApplicationList {
                id: apps
                tileBoard: board
                width: shown ? Math.min(340, parent.width * 0.32) : 48
                height: parent.height
                onLaunch: (app, source) => transition.launch(app, source)
            }
            TileBoard {
                id: board
                anchors {
                    left: apps.right
                    leftMargin: 46
                    right: parent.right
                    top: parent.top
                    bottom: parent.bottom
                }
                menu: contextMenu
                onMediaUnavailable: {
                    failure.message = qsTr("The media panel is unavailable while Keystone is disabled.");
                    notice.restart();
                }
                onFinishedEditing: apps.focusSearch()
                onLaunch: (app, source) => transition.launch(app, source)
            }
            Rectangle {
                anchors.left: apps.right
                anchors.leftMargin: 12
                width: 1
                height: parent.height
                color: StartMenuColors.stroke
            }
        }

        Text {
            id: failure
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            bottomPadding: 12
            visible: notice.running || !!StartMenuLayoutService.error
            property string message: ""
            text: notice.running ? message : StartMenuLayoutService.error
            color: StartMenuColors.error
            Timer {
                id: notice
                interval: 3000
            }
        }
        Rectangle {
            visible: board.editingDrag
            x: desktop.x + board.x + board.pointer.x + 12
            y: desktop.y + board.pointer.y + 12
            width: ghostText.implicitWidth + 26
            height: 40
            radius: 8
            color: StartMenuColors.popup
            Text {
                id: ghostText
                anchors.centerIn: parent
                text: board.drag?.label ?? ""
                font.family: Fonts.ui
                color: StartMenuColors.text
            }
        }

        BoardMenu {
            id: contextMenu
            onDismissed: apps.focusSearch()
            anchors.fill: parent
        }

        LaunchTransition {
            id: transition
            anchors.fill: parent
            onFailed: {
                failure.message = qsTr("Could not launch the application.");
                notice.restart();
            }
        }
    }

    CompositorBlurRegion {
        targetWindow: root
        backgroundItem: backdrop
    }
}
