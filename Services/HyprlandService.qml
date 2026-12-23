pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland

Singleton {
    id: root
    readonly property var outputs: Hyprland.monitors.values
    readonly property bool connected: outputs.length > 0
    readonly property string currentOutput: Hyprland.focusedMonitor?.name ?? ""
    readonly property var windows: Hyprland.toplevels.values.map(client => {
        const info = client.lastIpcObject ?? {};
        const appId = String(client.wayland?.appId || info["class"] || info.initialClass || "");
        const entry = appId ? DesktopEntries.heuristicLookup(appId) : null;
        return {
            id: client.address,
            title: client.title,
            appId: appId,
            appName: entry?.name || appId,
            iconPath: entry?.icon || appId,
            isFocused: client === Hyprland.activeToplevel,
            isFloating: !!info.floating,
            isMinimized: false,
            workspaceId: client.workspace?.id,
            output: client.monitor?.name ?? "",
            wayland: client.wayland
        };
    })
    readonly property var focusedWindow: windows.find(w => w.isFocused) || ({})
    readonly property var workspaces: Hyprland.workspaces.values.map(ws => {
        const special = ws.name === "special" || ws.name.startsWith("special:");
        const active = special ? ws.monitor?.lastIpcObject?.specialWorkspace?.id === ws.id : ws.active;
        return {
            id: ws.id,
            name: ws.name,
            output: ws.monitor?.name ?? "",
            isActive: active,
            special: special,
            windowCount: ws.toplevels.values.length,
            activeWindowId: ws.lastIpcObject?.lastwindow
        };
    }).sort((a, b) => Number(a.special) - Number(b.special) || a.id - b.id)

    function windowById(id) {
        return windows.find(w => w.id === String(id));
    }
    function windowsForWorkspace(id) {
        return windows.filter(w => w.workspaceId === id);
    }
    function workspacesForOutput(name) {
        return workspaces.filter(ws => ws.output === name && !ws.special);
    }
    function activeWorkspaceForOutput(name) {
        return workspacesForOutput(name).find(ws => ws.isActive) || null;
    }
    function focusWorkspaceById(id) {
        const ws = Hyprland.workspaces.values.find(item => item.id === id);
        if (!ws)
            return;
        if (ws.name === "special" || ws.name.startsWith("special:")) {
            Hyprland.dispatch("hl.dsp.workspace.toggle_special(" + JSON.stringify(ws.name.slice(8)) + ")");
        } else {
            ws.activate();
        }
    }
    function focusWindow(id) {
        const client = windowById(id);
        if (!client)
            return false;
        if (client.wayland)
            client.wayland.activate();
        else
            Hyprland.dispatch("hl.dsp.focus({window=" + JSON.stringify("address:" + client.id) + "})");
        return true;
    }
    function closeWindow(id) {
        const client = windowById(id);
        if (!client)
            return false;
        if (client.wayland)
            client.wayland.close();
        else
            Hyprland.dispatch("hl.dsp.window.close({window=" + JSON.stringify("address:" + client.id) + "})");
        return true;
    }
    function logout() {
        Hyprland.dispatch("hl.dsp.exit()");
    }
    signal monitorsChanged
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (["monitoradded", "monitorremoved", "configreloaded", "activespecial"].includes(event.name)) {
                Hyprland.refreshMonitors();
                root.monitorsChanged();
            }
        }
    }
}
