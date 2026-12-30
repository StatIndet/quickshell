pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.Common
import qs.Services
import qs.Widgets.common
import "../../Common/functions/SpotlightLocalSearch.js" as LocalSearch

Item {
    id: root
    required property var tileBoard
    property bool expanded: UiPreferences.startMenu.list === "remember" ? UiPreferences.startMenu.expanded :
                                                                          UiPreferences.startMenu.list
                                                                          === "expanded"
    readonly property bool searching: search.text !== "" || search.preeditText !== ""
    readonly property bool shown: expanded || searching
    readonly property var entries: LocalSearch.appResults(ApplicationService.launcherApplications.filter(a =>
    !a.dragOnly), search.text, "name", {}, Date.now()).map(row => row.appObject)
    signal launch(var app, Item source)
    function focusSearch() {
        search.forceActiveFocus();
    }
    function clearSearch() {
        search.clear();
    }

    Component.onCompleted: focusSearch()

    IconButton {
        id: toggle
        iconName: "menu"
        accessibleName: root.shown ? qsTr("Hide application list") : qsTr("Show application list")
        controlSize: 46
        onClicked: {
            root.expanded = !root.shown;
            if (UiPreferences.startMenu.list === "remember")
                UiPreferences.setStartOption("expanded", root.expanded);
            search.clear();
            root.focusSearch();
        }
    }

    Rectangle {
        anchors {
            left: toggle.right
            right: parent.right
            leftMargin: 8
        }
        height: toggle.height
        radius: 12
        color: Appearance.applyAlpha(Appearance.colors.colOnSurface, 0.08)
        opacity: root.shown ? 1 : 0
        TextInput {
            id: search
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 38
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            font.family: Fonts.ui
            font.pixelSize: 16
            color: Appearance.colors.colOnSurface
            selectByMouse: true
            focus: true
            Keys.onDownPressed: apps.incrementCurrentIndex()
            Keys.onUpPressed: apps.decrementCurrentIndex()
            onAccepted: {
                if (root.shown && apps.currentItem)
                    root.launch(root.entries[apps.currentIndex], apps.currentItem);
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: !root.searching
                text: qsTr("Search applications")
                color: Appearance.colors.colOnSurfaceVariant
                font.family: Fonts.ui
                font.pixelSize: 16
            }
        }
        IconButton {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: root.searching
            iconName: "close"
            accessibleName: qsTr("Clear search")
            onClicked: {
                search.clear();
                root.focusSearch();
            }
        }
    }

    ListView {
        id: apps
        anchors {
            top: toggle.bottom
            left: parent.left
            right: parent.right
            bottom: parent.bottom
            topMargin: 14
        }
        visible: root.shown
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: root.entries
        onModelChanged: {
            currentIndex = count ? 0 : -1;
            positionViewAtBeginning();
        }
        ScrollBar.vertical: ScrollBar {}
        section.property: root.searching ? "" : "name"
        section.criteria: ViewSection.FirstCharacter
        section.delegate: Text {
            required property string section
            height: 36
            leftPadding: 14
            verticalAlignment: Text.AlignVCenter
            text: section.toLocaleUpperCase()
            font.family: Fonts.ui
            font.pixelSize: 15
            font.bold: true
            color: Appearance.colors.colPrimary
        }
        Text {
            anchors.centerIn: parent
            visible: !apps.count
            text: qsTr("No matching applications")
            font.family: Fonts.ui
            color: Appearance.colors.colOnSurfaceVariant
        }
        delegate: Rectangle {
            id: row
            required property var modelData
            width: apps.width - 10
            height: 48
            radius: 8
            color: hover.hovered || ListView.isCurrentItem ? Appearance.applyAlpha(
                                                                 Appearance.colors.colOnSurface, 0.1) :
                                                             "transparent"
            StartIcon {
                id: icon
                app: row.modelData
                anchors.verticalCenter: parent.verticalCenter
                x: 9
                width: 32
                height: width
            }
            Text {
                anchors {
                    left: icon.right
                    leftMargin: 12
                    right: parent.right
                    rightMargin: 8
                    verticalCenter: parent.verticalCenter
                }
                text: row.modelData.name || row.modelData.id
                elide: Text.ElideRight
                color: Appearance.colors.colOnSurface
                font.family: Fonts.ui
                font.pixelSize: 15
            }
            HoverHandler {
                id: hover
            }
            DragSource {
                board: root.tileBoard
                payload: ({
                              tile: {
                                  kind: "app",
                                  desktopId: row.modelData.id,
                                  size: "medium"
                              },
                              label: row.modelData.name
                          })
                onActivate: root.launch(row.modelData, row)
            }
        }
    }
}
