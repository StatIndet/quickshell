pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets.common

TopBarPill {
    id: root

    property string screenName: ""
    property bool vertical: false
    readonly property real diameter: 12
    readonly property real activeLength: 32
    readonly property var workspaceState: {
        const byId = {};
        let last = 0;
        for (const ws of HyprlandService.workspaces) {
            if (ws.id <= 0 || ws.special)
                continue;
            byId[ws.id] = ws;
            if (ws.windowCount > 0 || ws.isActive)
                last = Math.max(last, ws.id);
        }
        return {
            byId,
            last
        };
    }
    readonly property int lastWorkspace: workspaceState.last

    implicitHeight: vertical ? layout.implicitHeight + 2 * root.pillPadding : root.pillThickness
    implicitWidth: vertical ? root.pillThickness : layout.implicitWidth + 2 * root.pillPadding

    // Only change the tail. Existing indicators keep their animation state when
    // Hyprland creates or destroys an empty workspace during a switch.
    function syncIndicators() {
        if (indicators.count > lastWorkspace)
            indicators.remove(lastWorkspace, indicators.count - lastWorkspace);
        while (indicators.count < lastWorkspace)
            indicators.append({
                                  workspaceId: indicators.count + 1
                              });
    }

    onLastWorkspaceChanged: syncIndicators()
    Component.onCompleted: syncIndicators()

    ListModel {
        id: indicators
    }

    GridLayout {
        id: layout
        anchors.centerIn: parent
        rowSpacing: Sizes.barItemSpacing
        columnSpacing: Sizes.barItemSpacing
        columns: root.vertical ? 1 : Math.max(1, indicators.count)

        Repeater {
            model: indicators

            delegate: Rectangle {
                id: indicator
                required property int workspaceId
                readonly property var workspace: root.workspaceState.byId[workspaceId]
                readonly property int windowCount: workspace?.windowCount ?? 0
                readonly property bool active: !!workspace?.isActive && (!root.screenName || workspace.output
                                                                         === root.screenName ||
                                                                         !workspace.output)
                readonly property string label: String(workspaceId)
                property bool ready: false
                property real expansion: ready && (active || mouseArea.containsMouse) ? 1 : 0
                Component.onCompleted: ready = true

                implicitWidth: root.diameter + (root.vertical ? 0 : (root.activeLength - root.diameter)
                                                                * expansion)
                implicitHeight: root.diameter + (root.vertical ? (root.activeLength - root.diameter) * expansion :
                                                                 0)
                radius: root.diameter / 2
                color: {
                    if (mouseArea.containsMouse)
                        return BarColors.selected;
                    if (windowCount === 0)
                        return BarColors.emptyWorkspace;
                    return active ? BarColors.selected : BarColors.inactiveWorkspace;
                }

                Behavior on expansion {
                    NumberAnimation {
                        duration: 280
                        easing.type: Easing.InOutCubic
                    }
                }

                Behavior on color {
                    ColorAnimation {
                        duration: 200
                    }
                }

                MouseArea {
                    id: mouseArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: HyprlandService.focusWorkspaceById(indicator.workspaceId)
                }

                PopupToolTip {
                    extraVisibleCondition: mouseArea.containsMouse
                    text: indicator.windowCount > 0 ? qsTr("Workspace %1\nWindows: %2").arg(
                                                          indicator.label).arg(indicator.windowCount) : qsTr(
                                                          "Workspace %1").arg(indicator.label)
                }
            }
        }
    }
}
