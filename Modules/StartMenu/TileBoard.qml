pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.Common
import qs.Services
import "../../Common/functions/StartMenuLayout.js" as Grid

Flickable {
    id: board
    required property var tileColor
    signal mediaUnavailable
    signal launch(var app, Item source, color tint)
    readonly property var groups: StartMenuLayoutService.groups
    readonly property int step: Math.max(24, Math.floor(Math.min(96, (height - header - 20) / Grid.rows)))
    readonly property int gap: 5
    readonly property int header: 60
    readonly property int gutter: 54

    required property var menu
    signal finishedEditing
    property var drag: null
    property point pointer
    property var preview: null
    property string editing: ""
    readonly property bool editingDrag: !!drag

    function groupAt(index) {
        return sections.itemAt(index);
    }
    function newGroup() {
        return {
            id: "group-" + Date.now(),
            name: "",
            tiles: []
        };
    }
    function begin(payload) {
        if (payload.tile) {
            for (const g of groups) {
                const previous = g.tiles.find(t => Grid.key(t) === Grid.key(payload.tile));
                if (previous)
                    payload = Object.assign({}, payload, {
                                                tile: previous
                                            });
            }
        }
        drag = payload;
    }
    function updateDrag(pos) {
        if (!drag)
            return;
        pointer = pos;
        preview = null;
        if (pos.x < 0 || pos.y < 0 || pos.x > width || pos.y > height)
            return;
        const x = pos.x + contentX;
        let index = 0;
        while (index < groups.length) {
            const section = groupAt(index);
            if (x < section.x + section.width * (drag.tile ? 1 : 0.5))
                break;
            index++;
        }
        const section = groupAt(index);
        if (!drag.tile) {
            const next = groups.slice();
            const old = next.findIndex(g => g.id === drag.group.id);
            next.splice(old, 1);
            next.splice(index > old ? index - 1 : index, 0, drag.group);
            preview = {
                groups: next,
                x: section ? Math.max(0, section.x - gutter / 2) : strip.width + gutter / 2
            };
            return;
        }
        const tile = drag.tile;
        const creating = !section || x < section.x;
        const target = creating ? newGroup() : groups[index];
        const base = groups.slice();
        if (creating)
            base.splice(index, 0, target);
        const col = creating ? 0 : Math.max(0, Math.floor((x - section.x) / step - (Grid.columns(tile) - 1)
                                                          / 2));
        const row = creating ? 0 : Math.max(0, Math.min(Grid.rows - Grid.height(tile), Math.floor((pos.y
                                                                                                   - header)
                                                                                                  / step - (
                                                                                                      Grid.height(
                                                                                                          tile) - 1)
                                                                                                  / 2)));
        const next = Grid.place(base, target.id, tile, col, row);
        const left = !creating ? section.x : section ? section.x - gutter : strip.width + (groups.length
                                                                                           ? gutter : 0);
        preview = {
            groups: next,
            newId: creating ? target.id : "",
            x: left + col * step,
            y: header + row * step,
            group: next[index],
            tile: tile
        };
    }
    function cancelDrag() {
        drag = null;
        preview = null;
    }
    function drop() {
        const result = preview;
        cancelDrag();
        if (!result)
            return;
        StartMenuLayoutService.save(result.groups);
        if (result.newId)
            editTitle(result.newId);
    }
    function editTitle(id) {
        editing = id;
        Qt.callLater(function () {
            const i = groups.findIndex(g => g.id === id);
            const item = groupAt(i);
            if (!item)
                return;
            if (item.x < contentX || item.x + item.width > contentX + width)
                scroll(item.x - contentX);
            item.edit();
        });
    }
    function rename(id, name) {
        if (editing !== id)
            return;
        editing = "";
        finishedEditing();
        if (name.trim())
            StartMenuLayoutService.save(groups.map(g => g.id === id ? Object.assign({}, g, {
                                                                                        name: name.trim()
                                                                                    }) : g));
    }
    function context(pos, group, tile) {
        const actions = [];
        if (tile) {
            const labels = [qsTr("Small"), qsTr("Medium"), qsTr("Wide"), qsTr("Large")];
            Grid.sizes.forEach((size, i) => actions.push({
                                                             size: size,
                                                             label: labels[i],
                                                             checked: tile.size === size,
                                                             run: () => {
                                                                 StartMenuLayoutService.save(Grid.place(groups,
                                                                                                        group.id, Object.assign(
                                                                                                            {}, tile, {
                                                                                                                size: size
                                                                                                            }), tile.x,
                                                                                                        tile.y));
                                                             }
                                                         }));
            if (tile.kind !== "app")
                actions.push({
                                 symbol: "animation",
                                 label: qsTr("Live content"),
                                 checked: tile.live !== false,
                                 run: () => {
                                     StartMenuLayoutService.save(Grid.place(groups, group.id, Object.assign({},
                                                                                                            tile, {
                                                                                                                live: tile.live
                                                                                                                      === false
                                                                                                            }), tile.x,
                                                                            tile.y));
                                 }
                             });
            actions.push({
                             symbol: "keep_off",
                             label: qsTr("Unpin"),
                             run: () => StartMenuLayoutService.save(Grid.remove(groups, tile))
                         });
        } else {
            if (group) {
                actions.push({
                                 symbol: "edit",
                                 label: qsTr("Rename group"),
                                 run: () => editTitle(group.id)
                             });
                if (!group.tiles.length)
                    actions.push({
                                     symbol: "delete",
                                     label: qsTr("Remove empty group"),
                                     run: () => StartMenuLayoutService.save(groups.filter(g => g !== group))
                                 });
            }
            actions.push({
                             symbol: "add",
                             label: qsTr("New group"),
                             run: () => {
                                 const g = newGroup();
                                 StartMenuLayoutService.save(groups.concat([g]));
                                 editTitle(g.id);
                             }
                         });
            for (const kind of Grid.liveKinds) {
                if (!groups.some(g => g.tiles.some(t => t.kind === kind)))
                    actions.push({
                                     symbol: liveIcon(kind),
                                     label: qsTr("Pin %1").arg(liveName(kind)),
                                     run: () => {
                                         const target = group || groups[groups.length - 1] || newGroup();
                                         const base = groups.length ? groups : [target];
                                         StartMenuLayoutService.save(Grid.place(base, target.id, {
                                                                                    kind: kind,
                                                                                    size: kind === "calendar"
                                                                                          ? "medium" : "wide"
                                                                                }, 0, 0));
                                     }
                                 });
            }
        }
        menu.open(mapToItem(menu, pos.x, pos.y), actions);
    }

    Timer {
        running: board.editingDrag
        interval: 16
        repeat: true
        onTriggered: {
            const p = board.pointer;
            if (p.x < 0 || p.x > board.width)
                return;
            const delta = p.x < 44 ? -14 : p.x > board.width - 44 ? 14 : 0;
            if (delta) {
                board.scroll(delta);
                board.updateDrag(p);
            }
        }
    }
    MouseArea {
        width: board.contentWidth
        height: board.height
        acceptedButtons: Qt.RightButton
        onClicked: mouse => {
            const group = board.groups.find((g, i) => {
                const item = board.groupAt(i);
                return mouse.x >= item.x && mouse.x < item.x + item.width;
            });
            board.context(Qt.point(mouse.x - board.contentX, mouse.y), group, null);
        }
    }
    Rectangle {
        z: 3
        visible: !!board.preview
        x: board.preview?.x ?? 0
        y: board.preview?.y ?? 0
        width: board.preview?.tile ? Grid.columns(board.preview.tile) * board.step - board.gap : 4
        height: board.preview?.tile ? Grid.height(board.preview.tile) * board.step - board.gap : board.height
        border.color: Appearance.colors.colPrimary
        border.width: 3
        color: Appearance.applyAlpha(Appearance.colors.colPrimaryContainer, 0.82)
        Text {
            anchors.centerIn: parent
            visible: !!board.preview?.newId
            text: qsTr("New group")
            font.family: Fonts.ui
            color: Appearance.colors.colOnPrimaryContainer
        }
    }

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

    interactive: !editingDrag
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    flickableDirection: Flickable.HorizontalFlick
    contentWidth: Math.max(width, strip.width + (editingDrag ? 4 * step + gutter : gutter))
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
                readonly property var boardItem: board
                width: Grid.width(modelData) * board.step
                height: board.height
                function edit() {
                    editor.text = board.title(modelData);
                    editor.forceActiveFocus();
                    editor.selectAll();
                }

                Rectangle {
                    visible: !group.modelData.tiles.length
                    y: board.header
                    width: parent.width
                    height: board.step * 2
                    color: "transparent"
                    radius: 4
                    border.color: Appearance.colors.colOutlineVariant
                }
                TextInput {
                    id: editor
                    visible: board.editing === group.modelData.id
                    width: parent.width
                    height: board.header
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: Fonts.ui
                    font.pixelSize: 22
                    color: Appearance.colors.colOnSurface
                    maximumLength: 60
                    clip: true
                    onEditingFinished: board.rename(group.modelData.id, text)
                    Keys.onEscapePressed: {
                        board.editing = "";
                        board.finishedEditing();
                    }
                }
                Text {
                    visible: !editor.visible
                    width: parent.width
                    height: board.header
                    verticalAlignment: Text.AlignVCenter
                    text: board.title(group.modelData)
                    font.family: Fonts.ui
                    font.pixelSize: 22
                    color: Appearance.colors.colOnSurface
                    elide: Text.ElideRight
                    DragSource {
                        board: group.boardItem
                        payload: ({
                                      group: group.modelData,
                                      label: parent.text
                                  })
                        onActivate: group.boardItem.editTitle(group.modelData.id)
                        onContext: pos => group.boardItem.context(pos, group.modelData, null)
                    }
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
                        readonly property var placement: board.preview?.group?.id === group.modelData.id
                                                         ? board.preview.group.tiles.find(t => Grid.key(t)
                                                                                               === Grid.key(
                                                                                                   modelData))
                                                           || modelData : modelData
                        opacity: board.drag?.tile && Grid.key(board.drag.tile) === Grid.key(modelData) ? 0.28 :
                                                                                                         1
                        x: placement.x * board.step
                        y: board.header + placement.y * board.step
                        width: Grid.columns(modelData) * board.step - board.gap
                        height: Grid.height(modelData) * board.step - board.gap
                        color: board.tileColor(Grid.key(modelData))
                        border.width: hover.hovered ? 3 : 0
                        border.color: "#b0ffffff"
                        scale: click.pressed ? 0.97 : 1
                        Accessible.role: Accessible.Button
                        Accessible.name: label
                        Loader {
                            id: live
                            anchors.fill: parent
                            anchors.margins: tile.border.width
                            active: tile.dynamicTile
                            sourceComponent: LiveTile {
                                tile: live.dataTile
                            }
                            readonly property var dataTile: tile.modelData
                        }
                        StartIcon {
                            visible: !live.item?.available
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
                            visible: !live.item?.available && tile.modelData.size !== "small"
                            color: "white"
                            text: tile.label
                            elide: Text.ElideRight
                            font.family: Fonts.ui
                            font.pixelSize: Math.min(15, board.step * 0.2)
                        }
                        HoverHandler {
                            id: hover
                        }
                        DragSource {
                            id: click
                            board: group.boardItem
                            payload: ({
                                          tile: tile.modelData,
                                          label: tile.label
                                      })
                            onContext: pos => group.boardItem.context(pos, group.modelData, tile.modelData)
                            onActivate: {
                                if (!tile.dynamicTile)
                                    group.boardItem.launch(tile.entry, tile, tile.color);
                                else if (tile.modelData.kind === "media" &&
                                         !PersonalizationConfig.keystoneEnabled)
                                    group.boardItem.mediaUnavailable();
                                else
                                    StartMenuService.openPanel(tile.modelData.kind);
                            }
                        }
                    }
                }
            }
        }
    }
}
