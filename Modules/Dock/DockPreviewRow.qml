pragma ComponentBehavior: Bound
import QtQuick
import qs.Services

Row {
    id: strip
    required property var windowList
    required property string appName
    required property string appIcon
    required property var player
    required property real cardWidth
    required property bool thumbnails
    signal activated(var windowId)
    signal minimizeRequested(var windowId)
    Repeater {
        model: strip.windowList
        delegate: DockWindowCard {
            required property var modelData
            windowData: modelData
            applicationName: strip.appName
            applicationIcon: strip.appIcon
            mediaPlayer: strip.player
            width: strip.cardWidth
            // Each visible row owns its ScreencopyViews until the fade completes.
            showThumbnail: strip.visible && strip.thumbnails
            onActivated: strip.activated(modelData.id)
            onMinimizeRequested: strip.minimizeRequested(modelData.id)
            onCloseRequested: DockService.closeWindow(modelData.id)
        }
    }
}
