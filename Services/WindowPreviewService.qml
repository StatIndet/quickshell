pragma Singleton
import Quickshell
import qs.Services

Singleton {
    property bool suspended: false
    readonly property bool supported: HyprlandService.connected
    readonly property bool connected: supported && !suspended
    function sourceFor(id) {
        return connected ? HyprlandService.windowById(id)?.wayland ?? null : null;
    }
}
