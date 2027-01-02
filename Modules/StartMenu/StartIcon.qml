import QtQuick
import qs.Common
import qs.Components
import qs.Services

Item {
    id: root

    required property var app
    readonly property string symbol: app?.symbol || ""

    Image {
        id: image
        anchors.fill: parent
        visible: !root.symbol
        source: visible && root.app ? ApplicationService.iconSourceForEntry(root.app) : ""
        sourceSize: Qt.size(192, 192)
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
    }
    MaterialSymbol {
        anchors.centerIn: parent
        visible: !!root.symbol || image.status === Image.Error
        text: root.symbol || "apps"
        color: StartMenuColors.text
        iconSize: Math.max(1, Math.min(root.width, root.height))
    }
}
