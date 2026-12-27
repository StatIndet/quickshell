pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Services
import qs.Modules.Keystone.ClockContent
import qs.Modules.Bar.Workspaces
import qs.Modules.Bar.Tray
import qs.Modules.Bar.Media

Item {
    id: root

    required property var screen
    readonly property string popupEdge: "top"
    readonly property bool clockHovered: clockHover.hovered
    readonly property bool hovered: mainHover.hovered
    readonly property alias clockItem: clock
    readonly property real clockLength: clock.restingLength
    // Reserve equal space on both sides so changing module sizes never
    // pushes the clock away from the main island's geometric centre.
    readonly property real contentLength: root.clockLength + 2 * (Math.max(leadingLane.contentExtent,
                                                                           trailingLane.contentExtent)
                                                                  + PersonalizationConfig.keystoneInsetPadding
                                                                  + 12)

    signal clockClicked(int button)
    signal mediaRequested

    HoverHandler {
        id: mainHover
    }

    ClockContent {
        id: clock
        anchors.centerIn: parent
        width: root.clockLength
        height: PersonalizationConfig.keystoneThickness
        player: MediaManager.active

        HoverHandler {
            id: clockHover
        }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            cursorShape: Qt.PointingHandCursor
            onClicked: mouse => root.clockClicked(mouse.button)
        }
    }

    StatusLane {
        id: leadingLane
        items: PersonalizationConfig.keystoneFullLeading
        x: PersonalizationConfig.keystoneInsetPadding
        width: Math.max(0, clock.x - x - 12)
        height: root.height
    }

    StatusLane {
        id: trailingLane
        items: PersonalizationConfig.keystoneFullTrailing
        x: clock.x + clock.width + 12
        width: Math.max(0, root.width - x - PersonalizationConfig.keystoneInsetPadding)
        height: root.height
        trailing: true
    }

    component StatusLane: Item {
        id: lane
        required property var items
        property bool trailing: false
        readonly property real contentExtent: itemsLayout.implicitWidth

        RowLayout {
            id: itemsLayout
            x: lane.trailing ? Math.max(0, lane.width - width) : 0
            anchors.verticalCenter: parent.verticalCenter
            spacing: PersonalizationConfig.keystoneItemSpacing

            Repeater {
                model: lane.items
                delegate: Loader {
                    id: statusLoader
                    required property string modelData
                    Layout.alignment: Qt.AlignCenter
                    sourceComponent: modelData === "tray" ? tray : modelData === "workspaces" ? workspaces : modelData
                                                                                                === "media"
                                                                                                ? media : statusComponent

                    Component {
                        id: workspaces
                        Workspaces {
                            screenName: root.screen ? root.screen.name : ""
                            useBarDimensions: false
                        }
                    }

                    Component {
                        id: tray
                        Tray {
                            screen: root.screen
                            edge: root.popupEdge
                            barVisualItem: root
                            useBarDimensions: false
                        }
                    }

                    Component {
                        id: media
                        MediaBar {
                            edge: root.popupEdge
                            maximumTitleWidth: 180
                            useBarDimensions: false
                        }
                    }

                    Component {
                        id: statusComponent
                        FullStatusItem {
                            maximumNameWidth: 160
                            itemId: statusLoader.modelData
                            screen: root.screen
                            onMediaRequested: root.mediaRequested()
                        }
                    }
                }
            }
        }
    }
}
