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

    Component.onCompleted: {
        HyprlandConfigService.refresh();
        NativeBlur.read();
    }
    Component.onDestruction: NativeBlur.commit()

    ColumnLayout {
        id: contentColumn

        width: Math.min(640, Math.max(0, root.width - Metrics.pageMargin * 2))
        x: Math.max(Metrics.pageMargin, (root.width - width) / 2)
        y: Metrics.pageMargin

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

            Repeater {
                model: ["keystone", "dock", "startMenu", "spotlight"]
                delegate: ColumnLayout {
                    id: componentRow
                    required property string modelData
                    required property int index
                    readonly property bool inheritGlobal: PersonalizationConfig.componentOpacities[modelData]
                                                          === undefined
                    readonly property string label: [qsTr("Dynamic Island"), qsTr("Dock"), qsTr("Start menu"),
                        qsTr("Spotlight")][index]
                    Layout.fillWidth: true
                    SettingsRow {
                        Layout.fillWidth: true
                        title: componentRow.label
                        trailing: RowLayout {
                            Text {
                                text: qsTr("Follow global")
                                color: Appearance.colors.colOnSurfaceVariant
                                font.family: Fonts.ui
                                font.pixelSize: Typography.bodyMedium.pixelSize
                            }
                            StyledSwitch {
                                checked: componentRow.inheritGlobal
                                Accessible.name: qsTr("%1 · Follow global").arg(componentRow.label)
                                onToggled: PersonalizationConfig.setComponentOpacity(componentRow.modelData,
                                                                                     checked ? null :
                                                                                               PersonalizationConfig.shellBackgroundOpacity)
                            }
                        }
                    }
                    GeneralSliderSetting {
                        visible: !componentRow.inheritGlobal
                        title: qsTr("%1 opacity").arg(componentRow.label)
                        from: 0
                        to: 100
                        stepSize: 1
                        suffix: "%"
                        value: PersonalizationConfig.backgroundOpacity(componentRow.modelData) * 100
                        onMoved: value => PersonalizationConfig.setComponentOpacity(componentRow.modelData,
                                                                                    value / 100)
                    }
                }
            }

            SettingsRow {
                Layout.fillWidth: true
                visible: !NativeBlur.managed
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
        }

        NativeBlurSection {
            Layout.fillWidth: true
        }
    }
}
