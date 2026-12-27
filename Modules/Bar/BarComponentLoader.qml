pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import QtQuick.Layouts
import qs.Modules.Bar.Workspaces
import qs.Modules.Bar.ActiveWindow
import qs.Modules.Bar.Tray
import qs.Modules.Bar.Media
import qs.Modules.Bar.QuickSettings

Loader {
    id: root

    required property string componentId
    required property var screen
    required property var axis
    required property Item barVisualItem
    property bool vertical: false

    sourceComponent: {
        switch (root.componentId) {
        case "workspaces":
            return workspacesComponent;
        case "information":
            return informationComponent;
        case "activeWindow":
            return activeWindowComponent;
        case "media":
            return mediaComponent;
        case "tray":
            return trayComponent;
        case "quickSettings":
            return quickSettingsComponent;
        case "cpu":
        case "gpu":
            return usageComponent;
        case "date":
        case "time":
            return clockComponent;
        default:
            return null;
        }
    }

    Component {
        id: workspacesComponent

        Workspaces {
            screenName: root.screen.name
            vertical: root.vertical
        }
    }

    Component {
        id: informationComponent

        SidebarButton {
            vertical: root.vertical
        }
    }

    Component {
        id: activeWindowComponent

        ActiveWindow {
            maximumTitleWidth: root.vertical ? 250 : Math.max(48, Math.min(250, root.screen.width * 0.18))
            vertical: root.vertical
        }
    }

    Component {
        id: mediaComponent

        MediaBar {
            maximumTitleWidth: Math.max(48, Math.min(180, (root.vertical ? root.screen.height :
                                                                           root.screen.width) * 0.12))
            vertical: root.vertical
        }
    }

    Component {
        id: trayComponent

        Tray {
            screen: root.screen
            edge: root.axis.edge
            vertical: root.vertical
            barVisualItem: root.barVisualItem
        }
    }

    Component {
        id: quickSettingsComponent

        QuickSettings {
            screen: root.screen
            vertical: root.vertical
        }
    }

    Component {
        id: usageComponent

        BarUsageIndicator {
            vertical: root.vertical
            label: root.componentId === "cpu" ? PersonalizationConfig.cpuLabel :
                                                PersonalizationConfig.gpuLabel
            percent: root.componentId === "cpu" ? BarUsage.cpu : BarUsage.gpu
        }
    }

    Component {
        id: clockComponent

        Item {
            implicitWidth: root.vertical ? label.implicitHeight : label.implicitWidth
            implicitHeight: root.vertical ? label.implicitWidth : label.implicitHeight

            Text {
                id: label

                anchors.centerIn: parent
                text: root.componentId === "date" ? Time.minuteDate.toLocaleDateString(Qt.locale("en_US"),
                                                                                       "ddd d MMM") :
                                                    UiPreferences.shortTime(Time.minuteDate)
                color: BarColors.foreground
                font.family: Fonts.ui
                font.pixelSize: Typography.bodyLarge.pixelSize
                font.weight: Font.Medium
                rotation: !root.vertical ? 0 : root.axis.edge === "left" ? -90 : 90
            }
        }
    }
}
