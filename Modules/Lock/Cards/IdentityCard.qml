import QtQuick
import qs.Common
import qs.Services

Rectangle {
    color: Appearance.colors.colLayer3
    implicitHeight: identity.implicitHeight + 32

    Text {
        id: identity

        anchors.centerIn: parent
        width: Math.max(0, parent.width - 32)
        horizontalAlignment: Text.AlignHCenter
        text: SystemIdentityService.accountIdentity
        font.family: Fonts.ui
        font.pixelSize: Typography.titleLarge.pixelSize
        color: Appearance.colors.colOnSurface
        elide: Text.ElideRight
    }
}
