import QtQuick
import qs.Common
import qs.Widgets.common

BarCircularButton {
    id: root

    property string viewName: "info"
    property string sidebarIconName: "notifications"
    readonly property bool isActive: WidgetState.dashboardSidebarOpen && WidgetState.dashboardSidebarView
                                     === root.viewName

    function toggleView() {
        if (root.isActive) {
            WidgetState.dashboardSidebarOpen = false;
            return;
        }
        WidgetState.showSidebar(root.viewName);
    }

    selected: root.isActive
    iconName: root.sidebarIconName
    containerColor: "transparent"
    rippleColor: BarColors.foreground
    iconColor: BarColors.foreground
    tooltipText: root.viewName === "settings" ? qsTr("Settings") : qsTr("Notification center")
    onClicked: root.toggleView()
}
