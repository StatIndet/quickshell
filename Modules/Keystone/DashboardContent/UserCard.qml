import QtQuick
import Qt5Compat.GraphicalEffects
import M3Shapes
import qs.Common
import qs.Components
import qs.Services

// Adapted from Caelestia Shell's dashboard user card (GPL-3.0).
Rectangle {
    id: root

    signal avatarEditRequested

    color: Appearance.colors.colLayer3
    radius: 24
    clip: true

    Item {
        id: avatarContainer

        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        width: 126
        height: 126

        MaterialShape {
            id: avatarShape

            anchors.centerIn: parent
            implicitSize: parent.height
            shape: MaterialShape.Pill
            color: Appearance.colors.colLayer4
        }

        MaterialShape {
            id: avatarMask

            anchors.centerIn: parent
            implicitSize: parent.height
            shape: MaterialShape.Pill
            color: "white"
            visible: false
            layer.enabled: true
        }

        Item {
            id: avatarContent

            anchors.fill: parent
            layer.enabled: true
            layer.effect: OpacityMask {
                maskSource: avatarMask
            }

            Image {
                id: fallbackAvatar

                anchors.fill: parent
                source: Paths.fileUrl(Paths.defaultAvatar)
                sourceSize: Qt.size(252, 252)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }

            Image {
                id: profileAvatar

                anchors.fill: parent
                source: AvatarService.avatarUrl
                sourceSize: Qt.size(252, 252)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
            }

            MaterialSymbol {
                anchors.centerIn: parent
                visible: profileAvatar.status !== Image.Ready && fallbackAvatar.status !== Image.Ready
                text: "person_add"
                iconSize: 40
                fill: 1
                color: Appearance.colors.colOnSurfaceVariant
            }

            Rectangle {
                anchors.fill: parent
                color: Appearance.applyAlpha(Appearance.colors.colScrim, 0.42)
                opacity: avatarMouse.containsMouse ? 1 : 0

                Behavior on opacity {
                    NumberAnimation {
                        duration: Appearance.animation.expressiveEffects.duration
                        easing.type: Appearance.animation.expressiveEffects.type
                        easing.bezierCurve: Appearance.animation.expressiveEffects.bezierCurve
                    }
                }
            }

            MaterialShape {
                anchors.centerIn: parent
                implicitSize: parent.height * 0.52
                shape: MaterialShape.Diamond
                color: Appearance.colors.colPrimary
                opacity: avatarMouse.containsMouse ? 1 : 0
                scale: avatarMouse.pressed ? 0.88 : avatarMouse.containsMouse ? 1 : 0.7

                Behavior on opacity {
                    NumberAnimation {
                        duration: Appearance.animation.expressiveEffects.duration
                    }
                }

                Behavior on scale {
                    NumberAnimation {
                        duration: Appearance.animation.elementMoveFast.duration
                        easing.type: Appearance.animation.elementMoveFast.type
                        easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                    }
                }

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "person_edit"
                    iconSize: 25
                    fill: 1
                    color: Appearance.colors.colOnPrimary
                }
            }
        }

        MouseArea {
            id: avatarMouse

            anchors.fill: parent
            containmentMask: QtObject {
                function contains(pt: point): bool {
                    return avatarShape.contains(pt);
                }
            }
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.avatarEditRequested()
        }
    }

    Text {
        id: userLabel

        anchors.left: avatarContainer.right
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 8
        anchors.rightMargin: 16
        text: SystemIdentityService.accountIdentity
        color: Appearance.colors.colOnSurface
        font.family: Fonts.ui
        font.pixelSize: 15
        font.weight: Font.DemiBold
        elide: Text.ElideRight
    }
}
