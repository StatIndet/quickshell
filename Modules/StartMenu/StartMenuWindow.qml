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
        anchors.fill: parent
        color: BlurService.backgroundColor(Appearance.colors.colSurfaceContainer)
        focus: true
        Keys.onEscapePressed: StartMenuService.close()
        ListView {
            anchors.fill: parent
            anchors.margins: 32
            model: ApplicationService.applications
            delegate: Text {
                required property var modelData
                text: modelData.name
                color: Appearance.colors.colOnSurface
                height: 44
                TapHandler {
                    onTapped: {
                        if (SpotlightAppUsage.launch(parent.modelData.id))
                            StartMenuService.close();
                    }
                }
            }
        }
    }
}
