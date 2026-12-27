import Quickshell
import Quickshell.Io
import Clavis.Runtime

Scope {
    id: root

    required property bool active
    required property var request
    readonly property var frame: _frame?.layout === request.layout ? _frame : null
    property var _frame: null
    readonly property string executable: ClavisBuildInfo.gtkWindowControlsRenderer ?? ""

    function sendRequest() {
        if (renderer.processId > 0 && renderer.running)
            renderer.write(JSON.stringify(root.request) + "\n");
    }

    onRequestChanged: root.sendRequest()

    Process {
        id: renderer
        stdinEnabled: true
        running: root.active && root.request.layout !== ":" && root.executable !== ""
        command: [root.executable]
        onStarted: root.sendRequest()
        onExited: root._frame = null
        stdout: SplitParser {
            onRead: line => {
                try {
                    root._frame = JSON.parse(line);
                } catch (error) {
                    console.warn("Invalid GTK window controls frame:", error);
                }
            }
        }
    }
}
