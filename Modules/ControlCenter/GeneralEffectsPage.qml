import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets.common

StyledFlickable {
    id: root

    clip: true
    contentWidth: width
    contentHeight: contentColumn.implicitHeight + Metrics.pageMargin * 2

    Component.onCompleted: HyprlandConfigService.refresh()

    ColumnLayout {
        id: contentColumn

        width: Math.min(640, Math.max(0, root.width - Metrics.pageMargin * 2))
        x: Math.max(Metrics.pageMargin, (root.width - width) / 2)
        y: Metrics.pageMargin

        HyprlandSetupPrompt {
            Layout.fillWidth: true
            title: qsTr("Background effects")
            description: qsTr("Create or connect the Clavis X-Ray rules.")
            integrationState: HyprlandConfigService.state("effects")
            busy: HyprlandConfigService.busy && HyprlandConfigService.activeFeature === "effects"
            blocked: HyprlandConfigService.busy
            error: HyprlandConfigService.error
            onSetupRequested: HyprlandConfigService.setup("effects")
        }

        SettingsSection {
            id: searchSection0
            Layout.fillWidth: true
            flat: true
            title: searchAnchor0.title
            SettingsSearchAnchor {
                id: searchAnchor0
                target: searchSection0
                declaration:
                    '{"id":"general.effects.section.background","route":"general.effects","title":"Background","context":"GeneralEffectsPage","icon":"blur_on","aliases":[]}'
            }
            iconName: "wallpaper"

            GeneralSliderSetting {
                title: qsTr("Background opacity")
                from: 0
                to: 100
                stepSize: 1
                suffix: "%"
                value: PersonalizationConfig.shellBackgroundOpacity * 100
                onMoved: value => PersonalizationConfig.setShellBackgroundOpacity(value / 100)
            }

            SettingsRow {
                Layout.fillWidth: true
                title: qsTr("Background blur")

                trailing: StyledSwitch {
                    enabled: BlurService.available
                    checked: PersonalizationConfig.shellBlurEnabled
                    Accessible.name: qsTr("Background blur")
                    onToggled: PersonalizationConfig.setShellBlurEnabled(checked)
                }
            }

            SettingsRow {
                Layout.fillWidth: true
                title: qsTr("Blur wallpaper only")
                supportingText: BlurService.hyprlandIntegrationReady ? qsTr(
                                                                           "Turning this off also blurs windows and uses more resources") :
                                                                       qsTr("Configure Hyprland blur integration first")

                trailing: StyledSwitch {
                    enabled: BlurService.available && BlurService.hyprlandIntegrationReady
                    checked: PersonalizationConfig.shellBlurXray
                    Accessible.name: qsTr("Blur wallpaper only")
                    onToggled: PersonalizationConfig.setShellBlurXray(checked)
                }
            }

            SettingsRow {
                Layout.fillWidth: true
                title: qsTr("Gradient bar blur")
                supportingText: qsTr(
                                    "Blurs windows behind the bar. Blur strength follows opacity across the desktop.")

                trailing: StyledSwitch {
                    enabled: BlurService.hyprlandIntegrationReady && !HyprlandConfigService.busy
                    checked: HyprlandConfigService.barBlur
                    Accessible.name: qsTr("Gradient bar blur")
                    onToggled: {
                        HyprlandConfigService.setBarBlur(checked);
                        checked = Qt.binding(() => HyprlandConfigService.barBlur);
                    }
                }
            }

            InlineStatusBanner {
                Layout.fillWidth: true
                visible: BlurService.lastError !== ""
                tone: "error"
                message: BlurService.lastError
            }
        }
    }
}
