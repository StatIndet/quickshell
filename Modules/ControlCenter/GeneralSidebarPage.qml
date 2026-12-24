import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets.common

StyledFlickable {
    id: root

    property bool presentationActive: false
    clip: true
    contentWidth: width
    contentHeight: contentColumn.implicitHeight + Metrics.pageMargin * 2

    ColumnLayout {
        id: contentColumn

        width: Math.min(640, Math.max(0, root.width - Metrics.pageMargin * 2))
        x: Math.max(Metrics.pageMargin, (root.width - width) / 2)
        y: Metrics.pageMargin
        spacing: Metrics.spacingXL

        SettingsSection {
            id: searchSection0
            Layout.fillWidth: true
            flat: true
            title: searchAnchor0.title
            SettingsSearchAnchor {
                id: searchAnchor0
                target: searchSection0
                declaration:
                    '{"id":"general.sidebar.section.sidebars","route":"general.sidebar","title":"Sidebar","context":"GeneralSidebarPage","icon":"side_navigation","aliases":[]}'
            }
            iconName: "side_navigation"

            SettingsRow {
                Layout.fillWidth: true
                title: qsTr("Sidebar position")
                trailing: StyledButtonGroup {
                    model: [
                        {
                            value: "left",
                            label: qsTr("Left")
                        },
                        {
                            value: "right",
                            label: qsTr("Right")
                        }
                    ]
                    currentValue: PersonalizationConfig.dashboardSidebarSide
                    onValueSelected: value => PersonalizationConfig.setDashboardSidebarSide(value)
                }
            }

            SettingsRow {
                Layout.fillWidth: true
                title: qsTr("Keep sidebar loaded")
                supportingText: qsTr("Opens faster next time, but uses more memory")

                trailing: StyledSwitch {
                    checked: PersonalizationConfig.keepSidebarsLoaded
                    Accessible.name: qsTr("Keep sidebar loaded")
                    onToggled: PersonalizationConfig.setKeepSidebarsLoaded(checked)
                }
            }
        }
    }
}
