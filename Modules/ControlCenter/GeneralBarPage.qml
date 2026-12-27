import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets.common

StyledFlickable {
    id: root

    readonly property bool horizontalBar: PersonalizationConfig.barPosition === "top"
                                          || PersonalizationConfig.barPosition === "bottom"

    clip: true
    contentWidth: width
    contentHeight: contentColumn.implicitHeight + Metrics.pageMargin * 2

    ColumnLayout {
        id: contentColumn

        width: Math.min(640, Math.max(0, root.width - Metrics.pageMargin * 2))
        x: Math.max(Metrics.pageMargin, (root.width - width) / 2)
        y: Metrics.pageMargin
        spacing: Metrics.spacingL

        SettingsSection {
            id: searchSection0
            Layout.fillWidth: true
            flat: true
            title: searchAnchor0.title
            SettingsSearchAnchor {
                id: searchAnchor0
                target: searchSection0
                declaration:
                    '{"id":"general.bar.section.position","route":"general.bar","title":"Position","context":"GeneralBarPage","icon":"dock_to_bottom","aliases":[]}'
            }
            iconName: "dock_to_bottom"

            SettingsRow {
                Layout.fillWidth: true
                title: qsTr("Show bar")
                trailing: StyledSwitch {
                    checked: PersonalizationConfig.barEnabled
                    Accessible.name: qsTr("Show bar")
                    onToggled: PersonalizationConfig.setValue("barEnabled", checked)
                }
            }

            SettingsRow {
                Layout.fillWidth: true
                title: qsTr("Floating")
                trailing: StyledSwitch {
                    checked: PersonalizationConfig.barOverlay
                    Accessible.name: qsTr("Floating")
                    onToggled: PersonalizationConfig.setValue("barOverlay", checked)
                }
            }

            SettingsRow {
                Layout.fillWidth: true
                title: qsTr("Screen edge")

                trailing: EdgePositionSelector {
                    position: PersonalizationConfig.barPosition
                    onPositionSelected: position => {
                        return PersonalizationConfig.setBarPosition(position);
                    }
                }
            }
        }

        SettingsSection {
            id: dimensionsSection
            Layout.fillWidth: true
            flat: true
            title: dimensionsSearchAnchor.title
            iconName: "space_bar"
            SettingsSearchAnchor {
                id: dimensionsSearchAnchor
                target: dimensionsSection
                declaration:
                    '{"id":"general.bar.section.size-spacing","route":"general.bar","title":"Size and spacing","context":"GeneralBarPage","icon":"space_bar","aliases":[]}'
            }

            GeneralSliderSetting {
                title: qsTr("Edge spacing")
                value: PersonalizationConfig.barEdgeSpacing
                from: PersonalizationConfig.barDimensionLimits.edgeSpacing[1]
                to: PersonalizationConfig.barDimensionLimits.edgeSpacing[2]
                suffix: qsTr(" px")
                onMoved: value => PersonalizationConfig.setPanelDimension("bar", "edgeSpacing", value)
            }

            GeneralSliderSetting {
                title: qsTr("Exclusive zone offset")
                value: PersonalizationConfig.barExclusiveZoneOffset
                from: PersonalizationConfig.barDimensionLimits.exclusiveZoneOffset[1]
                to: PersonalizationConfig.barDimensionLimits.exclusiveZoneOffset[2]
                suffix: qsTr(" px")
                enabled: !PersonalizationConfig.barOverlay
                onMoved: value => PersonalizationConfig.setPanelDimension("bar", "exclusiveZoneOffset", value)
            }

            GeneralSliderSetting {
                title: qsTr("Size")
                value: PersonalizationConfig.barThickness
                from: PersonalizationConfig.barDimensionLimits.thickness[1]
                to: PersonalizationConfig.barDimensionLimits.thickness[2]
                suffix: qsTr(" px")
                onMoved: value => PersonalizationConfig.setPanelDimension("bar", "thickness", value)
            }

            GeneralSliderSetting {
                title: qsTr("Inner padding")
                value: PersonalizationConfig.barInnerPadding
                from: PersonalizationConfig.barDimensionLimits.innerPadding[1]
                to: PersonalizationConfig.barDimensionLimits.innerPadding[2]
                suffix: qsTr(" px")
                onMoved: value => PersonalizationConfig.setPanelDimension("bar", "innerPadding", value)
            }

            GeneralSliderSetting {
                title: qsTr("Inset padding")
                value: PersonalizationConfig.barInsetPadding
                from: PersonalizationConfig.barDimensionLimits.insetPadding[1]
                to: PersonalizationConfig.barDimensionLimits.insetPadding[2]
                suffix: qsTr(" px")
                onMoved: value => PersonalizationConfig.setPanelDimension("bar", "insetPadding", value)
            }

            GeneralSliderSetting {
                title: qsTr("Bar length padding")
                description: qsTr("Limited by the space required by visible modules.")
                value: PersonalizationConfig.barLengthPadding
                from: PersonalizationConfig.barDimensionLimits.lengthPadding[1]
                to: PersonalizationConfig.barDimensionLimits.lengthPadding[2]
                suffix: qsTr(" px")
                onMoved: value => PersonalizationConfig.setPanelDimension("bar", "lengthPadding", value)
            }
        }

        SettingsSection {
            id: searchSection1
            Layout.fillWidth: true
            flat: true
            title: searchAnchor1.title
            SettingsSearchAnchor {
                id: searchAnchor1
                target: searchSection1
                declaration:
                    '{"id":"general.bar.section.components","route":"general.bar","title":"Components","context":"GeneralBarPage","icon":"dock_to_bottom","aliases":[]}'
            }
            iconName: "view_agenda"

            SettingsRow {
                Layout.fillWidth: true
                title: qsTr("Show device names")
                trailing: StyledSwitch {
                    checked: PersonalizationConfig.barShowNames
                    Accessible.name: qsTr("Show device names")
                    onToggled: PersonalizationConfig.setBarShowNames(checked)
                }
            }
            SettingsRow {
                Layout.fillWidth: true
                title: qsTr("Show numeric values")
                trailing: StyledSwitch {
                    checked: PersonalizationConfig.barShowValues
                    Accessible.name: qsTr("Show numeric values")
                    onToggled: PersonalizationConfig.setBarShowValues(checked)
                }
            }
            supportingText: qsTr("Drag components to reorder them or move them to the other side.")

            BarComponentList {
                Layout.fillWidth: true
                viewport: root
                title: root.horizontalBar ? qsTr("Left") : qsTr("Top")
                dividerTitle: root.horizontalBar ? qsTr("Right") : qsTr("Bottom")
                options: PersonalizationConfig.barComponentOptions
                order: PersonalizationConfig.barComponentOrder
                enabledIds: PersonalizationConfig.barLeadingComponents.concat(
                                PersonalizationConfig.barTrailingComponents)
                onEdited: (newOrder, activeIds) => PersonalizationConfig.setBarLayout(newOrder, activeIds)
            }

            BarComponentList {
                Layout.fillWidth: true
                viewport: root
                title: qsTr("Settings widgets")
                options: PersonalizationConfig.quickSettingsComponentOptions
                order: PersonalizationConfig.quickSettingsComponentOrder
                enabledIds: PersonalizationConfig.quickSettingsComponents
                onEdited: (newOrder, activeIds) => PersonalizationConfig.setQuickSettingsLayout(newOrder,
                                                                                                activeIds)
            }
        }
    }
}
