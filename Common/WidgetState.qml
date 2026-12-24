pragma Singleton
import QtQuick

QtObject {
    id: root

    readonly property bool quickSettingsOpen: dashboardSidebarOpen && dashboardSidebarView === "settings"
    property string quickSettingsView: "settings"
    property string quickSettingsScreenName: ""
    property bool dashboardSidebarOpen: false
    property string dashboardSidebarView: "info"

    function showSidebar(view, settingsPage = "settings") {
        if (view === "settings")
            quickSettingsView = settingsPage;
        dashboardSidebarView = view;
        dashboardSidebarOpen = true;
    }

    property string sidebarScreenName: ""
    property bool sidebarPresentationActive: false

    function sidebarHasPriority(screenName) {
        return screenName !== "" && sidebarPresentationActive && sidebarScreenName === screenName;
    }

    signal transientSurfacesDismissRequested

    function closeAllPopups() {
        dashboardSidebarOpen = false;
        transientSurfacesDismissRequested();
    }

    onDashboardSidebarOpenChanged: {
        if (!dashboardSidebarOpen)
            quickSettingsScreenName = "";
    }
}
