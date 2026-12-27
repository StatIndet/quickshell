import Quickshell
import Quickshell.Io

Scope {
    id: root

    required property bool active
    property string layout: ":minimize,maximize,close"
    readonly property string schema: "org.gnome.desktop.wm.preferences"
    readonly property var left: buttons(layout.split(":")[0])
    readonly property var right: buttons(layout.split(":")[1]).filter(name => !left.includes(name))

    function buttons(side) {
        return (side || "").split(",").filter((name, index, names) => ["close", "minimize", "maximize"].includes(
            name) && names.indexOf(name) === index);
    }

    // Monitor only while Settings is open. Read again on every open to catch changes made while hidden.
    Process {
        running: root.active
        command: ["gsettings", "monitor", root.schema, "button-layout"]
        stdout: SplitParser {
            onRead: line => {
                if (line.startsWith("button-layout: "))
                    root.layout = line.slice("button-layout: ".length).trim().slice(1, -1);
            }
        }
    }

    Process {
        running: root.active
        command: ["gsettings", "get", root.schema, "button-layout"]
        stdout: SplitParser {
            onRead: line => root.layout = line.trim().slice(1, -1)
        }
    }
}
