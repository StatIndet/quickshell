import Quickshell
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets.common

TopBarPill {
    id: root

    property string screenName: ""
    property bool vertical: false
    readonly property bool hasMultipleOutputs: HyprlandService.outputs.length > 1

    implicitHeight: vertical ? layout.implicitHeight + 2 * root.pillPadding : root.pillThickness
    implicitWidth: vertical ? root.pillThickness : layout.implicitWidth + 2 * root.pillPadding

    animateResize: {
        for (let index = 0; index < workspaceRepeater.count; ++index) {
            const workspace = workspaceRepeater.itemAt(index);
            if (workspace && workspace.resizing)
                return false;
        }
        return true;
    }

    function acceptsOutput(outputName) {
        if (root.screenName === "")
            return true;
        if (!root.hasMultipleOutputs && outputName === "")
            return true;
        return outputName === root.screenName;
    }

    GridLayout {
        id: layout
        anchors.centerIn: parent
        rowSpacing: Sizes.barItemSpacing
        columnSpacing: Sizes.barItemSpacing
        columns: root.vertical ? 1 : Math.max(1, HyprlandService.workspaces.length)

        Repeater {
            id: workspaceRepeater
            model: HyprlandService.workspaces

            delegate: Item {
                id: delegateRoot
                required property var modelData

                readonly property bool resizing: widthAnimation.running || heightAnimation.running

                property bool belongsToScreen: root.acceptsOutput(modelData.output)
                property bool active: modelData.isActive
                property bool hasWindows: modelData.windowCount > 0
                property bool isHovered: mouseArea.containsMouse

                visible: belongsToScreen
                implicitWidth: !belongsToScreen ? 0 : root.vertical ? 12 : ((active || isHovered) ? 32 : 12)
                implicitHeight: !belongsToScreen ? 0 : root.vertical ? ((active || isHovered) ? 32 : 12) : 12

                Behavior on implicitWidth {
                    NumberAnimation {
                        id: widthAnimation
                        duration: 300
                        easing.type: Easing.OutCubic
                    }
                }
                Behavior on implicitHeight {
                    NumberAnimation {
                        id: heightAnimation
                        duration: 300
                        easing.type: Easing.OutCubic
                    }
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: parent.implicitWidth
                    height: parent.implicitHeight
                    radius: height / 2

                    color: delegateRoot.active || delegateRoot.isHovered ? BarColors.selected :
                                                                           delegateRoot.hasWindows
                                                                           ? BarColors.inactiveWorkspace :
                                                                             BarColors.emptyWorkspace

                    Behavior on color {
                        ColorAnimation {
                            duration: 200
                        }
                    }
                }

                MouseArea {
                    id: mouseArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: HyprlandService.focusWorkspaceById(delegateRoot.modelData.id)
                }

                PopupToolTip {
                    extraVisibleCondition: mouseArea.containsMouse
                    text: delegateRoot.hasWindows ? qsTr("Workspace %1\nWindows: %2").arg(
                                                        delegateRoot.modelData.name).arg(
                                                        delegateRoot.modelData.windowCount) : qsTr(
                                                        "Workspace %1").arg(delegateRoot.modelData.name)
                }
            }
        }
    }
}
