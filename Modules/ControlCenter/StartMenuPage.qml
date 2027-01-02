pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import qs.Common
import qs.Services
import qs.Widgets.common

StyledFlickable {
    id: root
    readonly property var prefs: UiPreferences.startMenu
    readonly property bool bound: HyprlandConfigService.bindings.filter(b => b.startMenu).length === 2
    readonly property bool conflict: HyprlandConfigService.bindings.some(b => ["Super_L", "Super_R"].includes(
        b.key) && (!b.startMenu || b.collision))

    clip: true
    contentWidth: width
    contentHeight: column.implicitHeight + Metrics.pageMargin * 2
    Component.onCompleted: HyprlandConfigService.refresh()

    ColumnLayout {
        id: column
        width: Math.min(640, Math.max(0, root.width - Metrics.pageMargin * 2))
        x: Math.max(Metrics.pageMargin, (root.width - width) / 2)
        y: Metrics.pageMargin
        spacing: Metrics.spacingL

        SettingsSection {
            id: entrySection
            Layout.fillWidth: true
            flat: true
            title: entryAnchor.title
            iconName: "apps"
            SettingsSearchAnchor {
                id: entryAnchor
                target: entrySection
                declaration:
                    '{"id":"general.start-menu.section.entry","route":"general.start-menu","title":"Entry points","context":"StartMenuPage","icon":"apps","aliases":["Super","keyboard","Dock"]}'
            }
            SettingsRow {
                Layout.fillWidth: true
                title: qsTr("Show Start button in Dock")
                trailing: StyledSwitch {
                    Accessible.name: qsTr("Show Start button in Dock")
                    checked: root.prefs.showButton
                    onToggled: UiPreferences.setStartOption("showButton", checked)
                }
            }
            HyprlandSetupPrompt {
                Layout.fillWidth: true
                title: qsTr("Keyboard shortcuts")
                description: qsTr("Connect the Hyprland shortcuts file to manage the Super key.")
                integrationState: HyprlandConfigService.state("binds")
                busy: HyprlandConfigService.busy
                error: HyprlandConfigService.error
                onSetupRequested: HyprlandConfigService.setup("binds")
            }
            SettingsRow {
                Layout.fillWidth: true
                title: qsTr("Open with Super")
                supportingText: qsTr("Press and release either Super key on its own.")
                trailing: StyledSwitch {
                    Accessible.name: qsTr("Open with Super")
                    enabled: HyprlandConfigService.ready("binds") && !HyprlandConfigService.busy && (
                                 !root.conflict || root.bound)
                    checked: root.bound
                    onToggled: {
                        HyprlandConfigService.save({
                                                       operation: "update",
                                                       startMenu: checked
                                                   });
                        checked = Qt.binding(() => root.bound);
                    }
                }
            }
            InlineStatusBanner {
                Layout.fillWidth: true
                visible: message.length > 0
                tone: "error"
                message: root.conflict ? qsTr("Super is already assigned. The existing shortcut was kept.") :
                                         HyprlandConfigService.configurationMessage || (
                                             HyprlandConfigService.errorFeature === "binds"
                                             ? HyprlandConfigService.error : "")
            }
        }

        SettingsSection {
            id: apps
            Layout.fillWidth: true
            flat: true
            title: appsAnchor.title
            iconName: "list"
            SettingsSearchAnchor {
                id: appsAnchor
                target: apps
                declaration:
                    '{"id":"general.start-menu.section.apps","route":"general.start-menu","title":"Application list","context":"StartMenuPage","icon":"list","aliases":["collapse","expand","search"]}'
            }
            SettingsRow {
                Layout.fillWidth: true
                title: qsTr("When opened")
                trailing: StyledButtonGroup {
                    horizontalPadding: Metrics.spacingM
                    currentValue: root.prefs.list
                    model: [
                        {
                            value: "expanded",
                            label: qsTr("Expand")
                        },
                        {
                            value: "collapsed",
                            label: qsTr("Collapse")
                        },
                        {
                            value: "remember",
                            label: qsTr("Remember")
                        }
                    ]
                    onValueSelected: value => UiPreferences.setStartOption("list", value)
                }
            }
        }

        SettingsSection {
            id: tiles
            Layout.fillWidth: true
            flat: true
            title: tilesAnchor.title
            iconName: "dashboard"
            SettingsSearchAnchor {
                id: tilesAnchor
                target: tiles
                declaration:
                    '{"id":"general.start-menu.section.tiles","route":"general.start-menu","title":"Tiles","context":"StartMenuPage","icon":"dashboard","aliases":["scale","gap","colors"]}'
            }
            GeneralSliderSetting {
                title: qsTr("Tile scale")
                from: 65
                to: 135
                stepSize: 5
                suffix: "%"
                value: root.prefs.scale
                onMoved: value => UiPreferences.setStartOption("scale", value)
            }
            GeneralSliderSetting {
                title: qsTr("Tile spacing")
                from: 2
                to: 14
                suffix: " px"
                value: root.prefs.gap
                onMoved: value => UiPreferences.setStartOption("gap", value)
            }
            SettingsRow {
                Layout.fillWidth: true
                title: qsTr("Acrylic appearance")
                trailing: StyledButtonGroup {
                    horizontalPadding: Metrics.spacingM
                    currentValue: root.prefs.appearance
                    model: [
                        {
                            value: "auto",
                            label: qsTr("Automatic")
                        },
                        {
                            value: "light",
                            label: qsTr("Light")
                        },
                        {
                            value: "dark",
                            label: qsTr("Dark")
                        }
                    ]
                    onValueSelected: value => UiPreferences.setStartOption("appearance", value)
                }
            }
        }

        SettingsSection {
            id: animation
            Layout.fillWidth: true
            flat: true
            title: animationAnchor.title
            iconName: "animation"
            SettingsSearchAnchor {
                id: animationAnchor
                target: animation
                declaration:
                    '{"id":"general.start-menu.section.animation","route":"general.start-menu","title":"Animation","context":"StartMenuPage","icon":"animation","aliases":["launch","flip","speed"]}'
            }
            SettingsRow {
                Layout.fillWidth: true
                title: qsTr("Flip tiles when launching apps")
                trailing: StyledSwitch {
                    Accessible.name: qsTr("Flip tiles when launching apps")
                    checked: root.prefs.flip
                    onToggled: UiPreferences.setStartOption("flip", checked)
                }
            }
            GeneralSliderSetting {
                title: qsTr("Animation speed")
                enabled: root.prefs.flip
                from: 50
                to: 200
                stepSize: 10
                suffix: "%"
                value: root.prefs.speed
                onMoved: value => UiPreferences.setStartOption("speed", value)
            }
        }

        SettingsSection {
            id: layout
            Layout.fillWidth: true
            flat: true
            title: layoutAnchor.title
            iconName: "view_quilt"
            SettingsSearchAnchor {
                id: layoutAnchor
                target: layout
                declaration:
                    '{"id":"general.start-menu.section.layout","route":"general.start-menu","title":"Layout","context":"StartMenuPage","icon":"view_quilt","aliases":["reset","restore","groups"]}'
            }
            InlineStatusBanner {
                Layout.fillWidth: true
                visible: message.length > 0
                tone: "error"
                message: StartMenuLayoutService.error
            }
            SettingsRow {
                Layout.fillWidth: true
                title: qsTr("Restore initial layout")
                supportingText: qsTr("Use up to six pinned Dock apps and the three live tiles.")
                trailing: ActionButton {
                    text: qsTr("Restore")
                    enabled: StartMenuLayoutService.ready && StartMenuLayoutService.canSeed
                    onClicked: confirmation.open()
                }
            }
        }
    }
    MaterialDialog {
        id: confirmation
        anchors.centerIn: Overlay.overlay
        dialogTitle: qsTr("Restore initial layout?")
        messageText: qsTr("This replaces all tile groups and positions. Your Dock stays unchanged.")
        actionsComponent: Component {
            RowLayout {
                Item {
                    Layout.fillWidth: true
                }
                ActionButton {
                    text: qsTr("Cancel")
                    onClicked: confirmation.close()
                }
                ActionButton {
                    text: qsTr("Restore")
                    filled: true
                    onClicked: {
                        StartMenuLayoutService.save(StartMenuLayoutService.defaults());
                        confirmation.close();
                    }
                }
            }
        }
    }
}
