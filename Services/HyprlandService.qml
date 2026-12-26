pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland

Singleton {
    id: root
    readonly property string minimizedWorkspace: "special:clavis-minimized"
    // Restore in reverse minimize order. Dwindle determines geometry at restore time.
    property var _minimizedIds: new Set()
    readonly property var outputs: Hyprland.monitors.values
    readonly property bool connected: outputs.length > 0
    readonly property string currentOutput: Hyprland.focusedMonitor?.name ?? ""
    readonly property var windows: Hyprland.toplevels.values.map(client => {
        const info = client.lastIpcObject ?? {};
        const workspace = client.workspace?.name ?? info.workspace?.name ?? "";
        const minimized = workspace === root.minimizedWorkspace;
        const appId = String(client.wayland?.appId || info["class"] || info.initialClass || "");
        const entry = appId ? DesktopEntries.heuristicLookup(appId) : null;
        return {
            id: client.address,
            title: client.title,
            appId: appId,
            appName: entry?.name || appId,
            iconPath: entry?.icon || appId,
            isFocused: !minimized && client === Hyprland.activeToplevel,
            isFloating: !!info.floating,
            isMinimized: minimized,
            canMinimize: !!client.wayland && !info.pinned && !(info.grouped?.length > 1) && workspace
                         !== "special" && !workspace.startsWith("special:"),
            workspaceId: client.workspace?.id,
            output: client.monitor?.name ?? "",
            wayland: client.wayland
        };
    })
    readonly property var focusedWindow: windows.find(w => w.isFocused) || ({})
    // Never expose the whole minimized stack as a clickable Bar workspace.
    readonly property var workspaces: Hyprland.workspaces.values.filter(ws => ws.name
                                                                              !== root.minimizedWorkspace).map(
                                          ws => {
                                              const special = ws.name === "special" || ws.name.startsWith(
                                                        "special:");
                                              const active = special ? ws.monitor?.lastIpcObject
                                                                       ?.specialWorkspace?.id === ws.id :
                                                                       ws.active;
                                              return {
                                                  id: ws.id,
                                                  name: ws.name,
                                                  output: ws.monitor?.name ?? "",
                                                  isActive: active,
                                                  special: special,
                                                  windowCount: ws.toplevels.values.length,
                                                  activeWindowId: ws.lastIpcObject?.lastwindow
                                              };
                                          }).sort((a, b) => Number(a.special) - Number(b.special) || a.id
                                                            - b.id)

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
        const ws = Hyprland.workspaces.values.find(item => item.id === id && item.name
                                                           !== minimizedWorkspace);
        if (!ws) {
            // Hyprland creates an absent numbered workspace when it gains focus.
            if (Number.isSafeInteger(id) && id > 0)
                Hyprland.dispatch("hl.dsp.focus({workspace=" + id + "})");
            return;
        }
        if (ws.name === "special" || ws.name.startsWith("special:")) {
            Hyprland.dispatch("hl.dsp.workspace.toggle_special(" + JSON.stringify(ws.name.slice(8)) + ")");
        } else {
            ws.activate();
        }
    }
    function lastMinimized() {
        const hidden = windows.filter(w => w.isMinimized);
        for (const id of Array.from(_minimizedIds.keys()).reverse()) {
            const window = hidden.find(w => w.id === id);
            if (window)
                return window;
        }
        return hidden[0];
    }
    function refreshWindows() {
        Hyprland.refreshToplevels();
    }
    function windowBounds(id) {
        const client = Hyprland.toplevels.values.find(w => w.address === id);
        const info = client?.lastIpcObject;
        if (!client?.monitor || !info?.at || !info.size)
            return null;
        return Qt.rect(info.at[0] - client.monitor.x, info.at[1] - client.monitor.y, info.size[0],
                       info.size[1]);
    }
    signal restoreLayout(string id, rect bounds)

    function dockDispatch(action, restoreSelector = "nil") {
        // Standalone configurations may not load scripts/hypr/session.lua.
        Hyprland.dispatch("function() local action=" + action
                          + "; if clavis_dock_dispatch then clavis_dock_dispatch(action," + restoreSelector
                          + ") else hl.dispatch(action) end end");
    }
    function finishRestore(id) {
        Hyprland.dispatch("function() if clavis_finish_restore then clavis_finish_restore(" + JSON.stringify(
                              "address:0x" + id) + ") end end");
    }
    function moveMinimized(id, restore, output, animateRestore = false) {
        const window = windowById(id);
        if (!window || (restore ? !window.isMinimized : !window.canMinimize))
            return false;
        let destination = minimizedWorkspace;
        if (restore) {
            const monitor = outputs.find(m => m.name === output) ?? Hyprland.focusedMonitor;
            const workspace = monitor?.activeWorkspace;
            if (!workspace)
                return false;
            destination = workspace.id > 0 ? String(workspace.id) : "name:" + workspace.name;
            _minimizedIds.delete(id);
        } else {
            _minimizedIds.add(id);
        }
        const selector = JSON.stringify("address:0x" + id);
        const action = "hl.dsp.window.move({window=" + selector + ",workspace=" + JSON.stringify(destination)
              + ",follow=" + restore + "})";
        if (restore)
            dockDispatch(action, animateRestore ? selector : "nil");
        else
            Hyprland.dispatch(action);
        return true;
    }
    function focusWindow(id) {
        const client = windowById(id);
        if (!client)
            return false;
        if (client.isMinimized)
            return moveMinimized(id, true, currentOutput);
        dockDispatch("hl.dsp.focus({window=" + JSON.stringify("address:0x" + client.id) + "})");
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
            if (event.name === "custom" && event.data.startsWith("clavis-restore,0x")) {
                const fields = event.data.split(",");
                const rect = fields.slice(2).map(Number);
                if (rect.length === 4 && rect.every(Number.isFinite) && rect[2] > 0 && rect[3] > 0)
                    root.restoreLayout(fields[1].slice(2), Qt.rect(rect[0], rect[1], rect[2], rect[3]));
            }
            if (event.name === "closewindow")
                root._minimizedIds.delete(event.data);
            if (["monitoradded", "monitorremoved", "configreloaded", "activespecial"].includes(event.name)) {
                Hyprland.refreshMonitors();
                root.monitorsChanged();
            }
        }
    }
}
