pragma Singleton
import QtQuick
import Quickshell
import qs.Common
import qs.Services

Singleton {
    id: root

    property bool locked: false
    property string output: ""
    readonly property var targetScreen: output ? Quickshell.screens.find(s => s.name === root.output) ?? null :
                                                 null
    readonly property bool active: !!targetScreen

    onTargetScreenChanged: {
        if (!targetScreen)
            close();
    }
    onLockedChanged: {
        if (locked)
            close();
    }

    function open(screen) {
        if (locked || PowerMenuService.active)
            return;
        const target = screen || Quickshell.screens.find(s => s.name === HyprlandService.currentOutput)
              || Quickshell.screens[0];
        if (!target || output === target.name)
            return;
        WidgetState.closeAllPopups();
        ShortcutMapService.close();
        output = target.name;
    }

    function toggle(screen) {
        if (active && (!screen || screen.name === output))
            close();
        else
            open(screen);
    }

    function close() {
        output = "";
    }

    Connections {
        target: WidgetState
        function onTransientSurfacesDismissRequested() {
            root.close();
        }
    }
}
