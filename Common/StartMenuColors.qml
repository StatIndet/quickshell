pragma Singleton
import QtQuick
import qs.Services

QtObject {
    readonly property string mode: UiPreferences.startMenu.appearance
    readonly property bool dark: mode === "auto" ? UiPreferences.darkMode : mode === "dark"

    readonly property color tint: dark ? "#202020" : "#e8e8e8"
    readonly property color background: BlurService.backgroundColor(tint)
    // Keep the tile contrast in each mode while fading the material with the shell.
    readonly property color tile: Qt.rgba(1, 1, 1, background.a * (dark ? 0.094 : 0.65))
    readonly property color hover: Qt.rgba(1, 1, 1, background.a * (dark ? 0.15 : 0.85))
    readonly property color popup: BlurService.backgroundColor(dark ? "#2c2c2c" : "#fafafa")
    readonly property color stroke: dark ? "#1cffffff" : "#14000000"
    readonly property color text: dark ? "#fafafa" : "#191919"
    readonly property color muted: dark ? "#dedede" : "#393939"
    readonly property color accent: dark ? "#8ad4ff" : "#005697"
    readonly property color error: dark ? "#ffb5ae" : "#9c1c15"
}
