pragma Singleton

import QtQuick
import Quickshell
import qs.Common
import qs.Services

Singleton {
    id: root

    readonly property bool runningOnHyprland: ThemeService.isHyprlandSession
    readonly property bool available: root.runningOnHyprland
    readonly property bool enabled: root.available && PersonalizationConfig.shellBlurEnabled
    readonly property bool xray: PersonalizationConfig.shellBlurXray
    readonly property bool integrationBusy: HyprlandConfigService.busy && HyprlandConfigService.activeFeature
                                            === "effects"

    readonly property bool hyprlandIntegrationReady: HyprlandConfigService.ready("effects")
    readonly property string lastError: HyprlandConfigService.error

    signal integrationConfigured
    signal integrationFailed(string message)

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

    function refreshIntegrationState() {
        HyprlandConfigService.refresh();
    }
    function writeEffectsConfig() {
        if (root.available)
            HyprlandConfigService.update("effects");
    }
    function configureHyprlandIntegration() {
        HyprlandConfigService.setup("effects");
    }

    Connections {
        target: PersonalizationConfig

        function onShellBlurXrayChanged() {
            root.writeEffectsConfig();
        }

        function onShellBlurEnabledChanged() {
            root.writeEffectsConfig();
        }
    }
}
