import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Common
import "../../Common/SidebarPolicy.js" as SidebarPolicy
import qs.Modules.Sidebars.Dashboard
import qs.Services
import qs.Widgets.common

PanelWindow {
    id: root

    function toggleSidebar(target) {
        const current = SidebarPolicy.targetOpen(target, WidgetState.dashboardSidebarOpen,
                                                 WidgetState.dashboardSidebarView);
        return current === null ? "INVALID_SIDE" : setSidebarOpen(target, !current);
    }

    function setSidebarOpen(target, open) {
        const view = SidebarPolicy.targetView(target);
        if (!view)
            return "INVALID_SIDE";
        if (open)
            WidgetState.showSidebar(view);
        else if (WidgetState.dashboardSidebarView === view)
            WidgetState.dashboardSidebarOpen = false;
        const name = String(target).trim().toLowerCase();
        return (name === "weather" ? "DASHBOARD" : name.toUpperCase()) + (open ? "_OPEN" : "_CLOSED");
    }

    function openOnScreen(role, view, screenName) {
        const views = role === "dashboard" ? ["info", "weather"] : role === "quicksettings" ? ["settings", "network",
                                                                                               "bluetooth",
                                                                                               "audio", "microphone",
                                                                                               "idle", "night"] :
                                                                                              [];
        if (views.indexOf(view) < 0)
            return "INVALID_VIEW";
        const requestedScreen = Brightness.getScreenByName(screenName);
        if (!requestedScreen)
            return "SCREEN_UNAVAILABLE";

        if (role === "dashboard")
            WidgetState.showSidebar(view);
        else
            WidgetState.showSidebar("settings", view);
        retainedScreenName = requestedScreen.name;
        return role.toUpperCase() + "_OPEN";
    }

    readonly property bool anySidebarOpen: WidgetState.dashboardSidebarOpen
    readonly property var fallbackScreen: Brightness.activeScreen || (Quickshell.screens.length > 0
                                                                      ? Quickshell.screens[0] : null)
    // DPMS cycles can replace the Screen instance while preserving its name.
    property string retainedScreenName: ""
    readonly property var retainedScreen: Brightness.getScreenByName(retainedScreenName)

    screen: retainedScreen || fallbackScreen
    onScreenChanged: WidgetState.sidebarScreenName = screen ? screen.name : ""
    visible: retainedScreen !== null || fallbackScreen !== null
    color: "transparent"

    anchors {
        left: true
        top: true
        right: true
        bottom: true
    }

    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "clavis-shell-sidebars"
    // Reveal from physical screen edges, including the bar/dock reserved area.
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.keyboardFocus: root.anySidebarOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Binding {
        target: WidgetState
        property: "sidebarPresentationActive"
        value: root.anySidebarOpen || dashboardSidebar.panelPresented
    }

    IpcHandler {
        target: "sidebar"

        function open(target: string): string {
            return root.setSidebarOpen(target, true);
        }

        function close(target: string): string {
            return root.setSidebarOpen(target, false);
        }

        function toggle(target: string): string {
            return root.toggleSidebar(target);
        }
    }

    mask: Region {
        item: root.anySidebarOpen ? interactionRegion : null

        HotCornerExclusionRegion {
            surfaceWidth: root.width
            surfaceHeight: root.height
        }
    }

    Component.onCompleted: {
        if (root.fallbackScreen)
            root.retainedScreenName = root.fallbackScreen.name;
        WidgetState.sidebarScreenName = root.screen ? root.screen.name : "";
    }

    Connections {
        target: WidgetState

        function onQuickSettingsScreenNameChanged() {
            const requestedScreen = Brightness.getScreenByName(WidgetState.quickSettingsScreenName);
            if (requestedScreen)
                root.retainedScreenName = requestedScreen.name;
        }

        function onDashboardSidebarOpenChanged() {
            if (WidgetState.dashboardSidebarOpen) {
                const requested = Brightness.getScreenByName(WidgetState.quickSettingsScreenName)
                      || Brightness.activeScreen;
                if (requested)
                    root.retainedScreenName = requested.name;
            }
        }
    }

    Item {
        id: interactionRegion

        anchors.fill: parent
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.anySidebarOpen
        acceptedButtons: Qt.LeftButton

        onClicked: mouse => {
            if (WidgetState.dashboardSidebarOpen && !dashboardSidebar.containsPoint(mouse.x, mouse.y))
                WidgetState.dashboardSidebarOpen = false;
        }
    }

    DashboardSidebar {
        id: dashboardSidebar

        anchors.fill: parent
        panelScreen: root.screen
    }

    CompositorBlurRegion {
        targetWindow: root
        backgroundItem: dashboardSidebar.blurBackgroundItem
    }

    Shortcut {
        sequence: "Esc"
        context: Qt.WindowShortcut
        enabled: root.anySidebarOpen
        onActivated: WidgetState.closeAllPopups()
    }
}
