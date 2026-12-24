import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Modules.Sidebars.QuickSettings

Item {
    id: root

    property var panelScreen: null
    property bool foreground: false
    property bool presentationActive: false
    property var weatherSourceOverride: null
    readonly property string activeView: WidgetState.dashboardSidebarView
    readonly property var activeViewLoader: activeView === "info" ? infoLoader : activeView === "settings"
                                                                    ? settingsLoader : weatherLoader
    readonly property bool readyForPresentation: activeViewLoader.active && activeViewLoader.status
                                                 === Loader.Ready && activeViewLoader.item !== null && (
                                                     activeView !== "settings"
                                                     || activeViewLoader.item.readyForPresentation)
    readonly property int instantiatedViewCount: {
        return (infoLoader.item ? 1 : 0) + (settingsLoader.item ? 1 : 0) + (weatherLoader.item ? 1 : 0);
    }
    readonly property var weatherView: weatherLoader.item

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Appearance.spacing.panelPadding
        anchors.topMargin: 18
        spacing: Appearance.spacing.panelPadding

        LiquidNavigation {
            id: tabToolbar

            Layout.alignment: Qt.AlignHCenter | Qt.AlignTop
            Layout.maximumWidth: implicitWidth
            Layout.preferredWidth: implicitWidth
            Layout.preferredHeight: implicitHeight
            tabs: [
                {
                    id: "info",
                    icon: "info",
                    label: qsTr("Information")
                },
                {
                    id: "settings",
                    icon: "settings",
                    label: qsTr("Settings")
                },
                {
                    id: "weather",
                    icon: "cloud",
                    label: qsTr("Weather")
                }
            ]
            currentIndex: Math.max(0, tabs.findIndex(tab => tab.id === WidgetState.dashboardSidebarView))
            onSelected: index => WidgetState.showSidebar(tabs[index].id)

            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => {
                    if (!event.angleDelta.y)
                        return;
                    const step = event.angleDelta.y < 0 ? 1 : -1;
                    const count = tabToolbar.tabs.length;
                    tabToolbar.selected((tabToolbar.currentIndex + step + count) % count);
                }
            }

            Shortcut {
                sequence: "Ctrl+1"
                enabled: root.foreground && WidgetState.dashboardSidebarOpen
                onActivated: tabToolbar.selected(0)
            }
            Shortcut {
                sequence: "Ctrl+2"
                enabled: root.foreground && WidgetState.dashboardSidebarOpen
                onActivated: tabToolbar.selected(1)
            }
            Shortcut {
                sequence: "Ctrl+3"
                enabled: root.foreground && WidgetState.dashboardSidebarOpen
                onActivated: tabToolbar.selected(2)
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: "transparent"
            radius: Appearance.rounding.large

            Loader {
                id: infoLoader

                property bool loadedOnce: false

                anchors.fill: parent
                active: root.activeView === "info" || loadedOnce
                visible: active && root.activeView === "info"
                asynchronous: true
                sourceComponent: infoComponent
                onLoaded: loadedOnce = true
            }

            Loader {
                id: settingsLoader

                property bool loadedOnce: false

                anchors.fill: parent
                active: root.activeView === "settings" || loadedOnce
                visible: active && root.activeView === "settings"
                asynchronous: true
                sourceComponent: settingsComponent
                onLoaded: loadedOnce = true
            }

            Loader {
                id: weatherLoader

                property bool loadedOnce: false

                anchors.fill: parent
                active: root.activeView === "weather" || loadedOnce
                visible: active && root.activeView === "weather"
                asynchronous: true
                sourceComponent: weatherComponent
                onLoaded: loadedOnce = true
            }

            Component {
                id: infoComponent

                InfoView {
                    foreground: root.foreground && root.activeView === "info"
                }
            }

            Component {
                id: settingsComponent

                QuickSettings {
                    screen: root.panelScreen
                    foreground: root.foreground && root.activeView === "settings"
                }
            }

            Component {
                id: weatherComponent

                WeatherView {
                    weatherSourceOverride: root.weatherSourceOverride
                    foreground: root.foreground && root.activeView === "weather"
                    presentationActive: root.presentationActive && root.activeView === "weather"
                }
            }
        }
    }
}
