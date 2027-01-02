pragma Singleton
import QtQuick
import qs.Services

QtObject {
    readonly property string mode: UiPreferences.startMenu.appearance
    readonly property bool dark: mode === "auto" ? UiPreferences.darkMode : mode === "dark"

    // A neutral tint lets the compositor supply the blurred backdrop. Increase
    // coverage when blur is off so windows underneath cannot obscure labels.
    readonly property real coverage: BlurService.enabled ? 0.68 + 0.14
                                                           * PersonalizationConfig.shellBackgroundOpacity :
                                                           0.96
    readonly property color tint: dark ? "#202020" : "#e8e8e8"
    readonly property color tile: dark ? "#18ffffff" : "#a6ffffff"
    readonly property color hover: dark ? "#26ffffff" : "#d9ffffff"
    readonly property color popup: dark ? "#f92c2c2c" : "#f9fafafa"
    readonly property color stroke: dark ? "#1cffffff" : "#14000000"
    readonly property color text: dark ? "#fafafa" : "#191919"
    readonly property color muted: dark ? "#dedede" : "#393939"
    readonly property color accent: dark ? "#8ad4ff" : "#005697"
    readonly property color error: dark ? "#ffb5ae" : "#9c1c15"
}
