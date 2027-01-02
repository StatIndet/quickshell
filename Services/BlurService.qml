pragma Singleton

import QtQuick
import Quickshell
import qs.Common
import qs.Services

Singleton {
    id: root

    readonly property bool runningOnHyprland: ThemeService.isHyprlandSession
    readonly property bool available: root.runningOnHyprland
    readonly property bool enabled: available && NativeBlur.enabled
    readonly property bool hyprlandIntegrationReady: HyprlandConfigService.ready("effects")

    function componentColor(component, baseColor) {
        return Appearance.applyAlpha(baseColor, PersonalizationConfig.backgroundOpacity(component));
    }

    function backgroundColor(baseColor) {
        return Appearance.applyAlpha(baseColor, PersonalizationConfig.shellBackgroundOpacity);
    }

    // A shell-managed Material surface. It starts from an opaque base but
    // intentionally follows the shell's configurable glass opacity.
    function opaqueBackgroundColor(baseColor) {
        return backgroundColor(Appearance.applyAlpha(baseColor, 1));
    }

    // A material surface that must remain opaque independently from the
    // shell's configurable glass opacity.
    function solidBackgroundColor(baseColor) {
        return Appearance.applyAlpha(baseColor, 1);
    }
}
