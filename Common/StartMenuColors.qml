pragma Singleton
import QtQuick
import qs.Services

QtObject {
    readonly property string mode: UiPreferences.startMenu.appearance
    readonly property bool dark: mode === "auto" ? UiPreferences.darkMode : mode === "dark"

    readonly property color tint: dark ? "#202020" : "#f2f2f2"
    readonly property color background: BlurService.componentColor("startMenu", tint)
    // The tiles add a fixed white overlay to the shell-controlled backdrop.
    readonly property color tile: Qt.rgba(1, 1, 1, dark ? 0.10 : 0.40)
    readonly property color hover: Qt.rgba(1, 1, 1, dark ? 0.18 : 0.55)
    readonly property color searchField: Qt.rgba(1, 1, 1, background.a * (dark ? 0.094 : 0.65))
    readonly property color popup: BlurService.componentColor("startMenu", dark ? "#2c2c2c" : "#fafafa")
    readonly property color stroke: dark ? "#1cffffff" : "#14000000"
    readonly property color text: dark ? "#fafafa" : "#191919"
    readonly property color muted: dark ? "#dedede" : "#393939"
    readonly property color accent: dark ? "#8ad4ff" : "#005697"
    readonly property color error: dark ? "#ffb5ae" : "#9c1c15"
}
