pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.Common
import qs.Services
import "../../Common/functions/StartMenuLayout.js" as Grid

Flickable {
    id: board
    required property var tileColor
    signal launch(var app, Item source, color tint)
    readonly property var groups: StartMenuLayoutService.groups
    readonly property int step: Math.floor(Math.min(96, (height - header - 20) / Grid.rows))
    readonly property int gap: 5
    readonly property int header: 60
    readonly property int gutter: 54

    function title(group) {
        return group.name || (group.id === "favorites" ? qsTr("Favorites") : group.id === "live" ? qsTr(
                                                                                                       "Live") : qsTr(
                                                                                                       "New group"));
    }
    function liveName(kind) {
        return kind === "weather" ? qsTr("Weather") : kind === "calendar" ? qsTr("Calendar") : qsTr(
                                                                                "Now playing");
    }
    function liveIcon(kind) {
        return kind === "weather" ? "partly_cloudy_day" : kind === "calendar" ? "calendar_today" :
                                                                                "music_note";
    }
    function scroll(delta) {
        contentX = Math.max(0, Math.min(contentWidth - width, contentX + delta));
    }

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    flickableDirection: Flickable.HorizontalFlick
    contentWidth: Math.max(width, strip.width + gutter)
    contentHeight: height
    ScrollBar.horizontal: ScrollBar {}
    WheelHandler {
        onWheel: event => {
            board.scroll(-(event.pixelDelta.y || event.pixelDelta.x || event.angleDelta.y
                           || event.angleDelta.x));
            event.accepted = true;
        }
    }

    Row {
        id: strip
        spacing: board.gutter
        Repeater {
            id: sections
            model: board.groups
            delegate: Item {
                id: group
                required property var modelData
                required property int index
                width: Grid.width(modelData) * board.step
                height: board.height
                Text {
                    width: parent.width
                    height: board.header
                    verticalAlignment: Text.AlignVCenter
                    text: board.title(group.modelData)
                    font.family: Fonts.ui
                    font.pixelSize: 22
                    color: Appearance.colors.colOnSurface
                    elide: Text.ElideRight
                }
                Repeater {
                    model: group.modelData.tiles
                    delegate: Rectangle {
                        id: tile
                        required property var modelData
                        readonly property bool dynamicTile: modelData.kind !== "app"
                        readonly property var entry: dynamicTile ? {
                                                                       symbol: board.liveIcon(modelData.kind),
                                                                       name: board.liveName(modelData.kind)
                                                                   } : ApplicationService.findById(
                        modelData.desktopId) || {
                            symbol: "broken_image",
                            name: modelData.desktopId
                        }
                        readonly property string label: entry.name || entry.id
                        x: modelData.x * board.step
                        y: board.header + modelData.y * board.step
                        width: Grid.columns(modelData) * board.step - board.gap
                        height: Grid.height(modelData) * board.step - board.gap
                        color: board.tileColor(Grid.key(modelData))
                        border.width: hover.hovered ? 3 : 0
                        border.color: "#b0ffffff"
                        scale: click.pressed ? 0.97 : 1
                        Accessible.role: Accessible.Button
                        Accessible.name: label
                        StartIcon {
                            anchors.centerIn: parent
                            app: tile.entry
                            width: Math.min(parent.width, parent.height) * 0.48
                            height: width
                        }
                        Text {
                            anchors {
                                left: parent.left
                                right: parent.right
                                bottom: parent.bottom
                                margins: 9
                            }
                            visible: tile.modelData.size !== "small"
                            color: "white"
                            text: tile.label
                            elide: Text.ElideRight
                            font.family: Fonts.ui
                            font.pixelSize: Math.min(15, board.step * 0.2)
                        }
                        HoverHandler {
                            id: hover
                        }
                        TapHandler {
                            id: click
                            onTapped: {
                                if (!tile.dynamicTile)
                                    board.launch(tile.entry, tile, tile.color);
                            }
                        }
                    }
                }
            }
        }
    }
}
