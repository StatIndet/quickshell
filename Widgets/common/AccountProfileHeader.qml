pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import qs.Common
import qs.Components
import qs.Modules.Wallpaper
import "../../Common/functions/WallpaperSource.js" as Source

Rectangle {
    id: root

    property string wallpaperPath: ""
    property string previewWallpaperPath: ""
    property bool colorWallpaper: false
    property string avatarUrl: ""
    property string fallbackAvatarUrl: ""
    property string accountIdentity: ""
    property bool showNetworkStatus: false
    property string networkIconName: "wifi_off"
    property string networkStatusText: ""
    property string networkStatusDetail: ""
    property string avatarActionLabel: qsTr("Change avatar")
    property real coverHeight: Math.max(150, Math.min(220, width * 0.23))
    property real profileAreaHeight: 120
    property real avatarSize: 104
    property real avatarCoverFraction: 0.42

    signal bannerFileActivated
    signal bannerColorActivated
    signal bannerCleared

    signal avatarActivated
    signal networkActivated

    property color surfaceColor: Appearance.m3colors.m3surfaceContainerHigh
    readonly property color profileSurfaceColor: surfaceColor
    readonly property string wallpaperUrl: Source.isImage(wallpaperPath) ? Paths.fileUrl(wallpaperPath) : ""

    implicitHeight: coverHeight + profileAreaHeight
    radius: Appearance.rounding.extraLarge
    color: profileSurfaceColor
    antialiasing: true
    clip: true

    Rectangle {
        id: cover

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: root.coverHeight
        topLeftRadius: root.radius
        topRightRadius: root.radius
        color: root.colorWallpaper ? root.wallpaperPath : Appearance.colors.colPrimaryContainer

        gradient: root.wallpaperUrl === "" && !root.colorWallpaper ? fallbackGradient : null

        Gradient {
            id: fallbackGradient
            orientation: Gradient.Horizontal
            GradientStop {
                position: 0
                color: Appearance.colors.colPrimaryContainer
            }
            GradientStop {
                position: 1
                color: Appearance.colors.colTertiaryContainer
            }
        }

        Item {
            id: wallpaperImage
            anchors.fill: parent
            // Keep the image subtree visible to Qt's scene graph. The layer
            // applies the mask directly, including after palette-to-image changes.
            layer.enabled: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: coverMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1
            }
            opacity: ready ? 1 : 0
            Behavior on opacity {
                NumberAnimation {
                    duration: Appearance.animation.expressiveDefaultEffects.duration
                    easing.type: Appearance.animation.expressiveDefaultEffects.type
                    easing.bezierCurve: Appearance.animation.expressiveDefaultEffects.bezierCurve
                }
            }
            readonly property bool ready: savedWallpaper.ready || (previewLoader.item !== null
                                                                   && previewLoader.item.ready)

            // Preview is an overlay: cancelling must not clear and reload the
            // saved image's texture in the masked banner layer.
            WallpaperImageViewport {
                id: savedWallpaper
                anchors.fill: parent
                sourcePath: root.wallpaperPath
            }
            Loader {
                id: previewLoader
                anchors.fill: parent
                active: root.previewWallpaperPath !== ""
                sourceComponent: WallpaperImageViewport {
                    sourcePath: root.previewWallpaperPath
                }
            }
        }

        Rectangle {
            id: coverMask

            anchors.fill: parent
            topLeftRadius: root.radius
            topRightRadius: root.radius
            color: "black"
            visible: false
            layer.enabled: true
        }

        Rectangle {
            anchors.fill: parent
            topLeftRadius: root.radius
            topRightRadius: root.radius
            color: Appearance.applyAlpha(Appearance.colors.colPrimary, 0.08)
        }
        WallpaperActions {
            anchors.fill: parent
            topRadius: root.radius
            bottomRadius: 0
            fileTooltip: qsTr("Choose banner image")
            clearTooltip: qsTr("Reset to desktop wallpaper")
            onChooseFile: root.bannerFileActivated()
            onChooseColor: root.bannerColorActivated()
            onClearWallpaper: root.bannerCleared()
        }
    }

    Rectangle {
        id: avatarFrame
        x: Appearance.spacing.panelPadding
        y: root.coverHeight - root.avatarSize * root.avatarCoverFraction
        z: 2
        width: root.avatarSize
        height: root.avatarSize
        radius: Appearance.rounding.full
        color: "transparent"

        Rectangle {
            id: avatarSurface

            anchors.fill: parent
            radius: Appearance.rounding.full
            color: Appearance.colors.colPrimaryContainer

            Image {
                id: fallbackAvatar
                anchors.fill: parent
                source: root.fallbackAvatarUrl
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                visible: false
            }

            Image {
                id: profileAvatar
                anchors.fill: parent
                source: root.avatarUrl
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                visible: false
            }

            Rectangle {
                id: avatarMask
                anchors.fill: parent
                radius: Appearance.rounding.full
                visible: false
                layer.enabled: true
            }

            MultiEffect {
                anchors.fill: parent
                source: profileAvatar.status === Image.Ready ? profileAvatar : fallbackAvatar
                maskEnabled: true
                maskSource: avatarMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1
                visible: profileAvatar.status === Image.Ready || fallbackAvatar.status === Image.Ready
            }

            MaterialSymbol {
                anchors.centerIn: parent
                visible: profileAvatar.status !== Image.Ready && fallbackAvatar.status !== Image.Ready
                text: "account_circle"
                iconSize: 42
                color: Appearance.colors.colOnPrimaryContainer
            }

            Rectangle {
                anchors.fill: parent
                radius: Appearance.rounding.full
                color: Appearance.applyAlpha(Appearance.m3colors.m3scrim, 0.68)
                opacity: avatarButton.pointerHovered ? 1 : 0

                Behavior on opacity {
                    NumberAnimation {
                        duration: 160
                    }
                }

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "edit"
                    iconSize: 28
                    fill: 1
                    color: Appearance.colors.colOnImage
                }
            }
        }

        RippleButton {
            id: avatarButton

            anchors.fill: parent
            padding: 0
            focusPolicy: Qt.StrongFocus
            buttonRadius: Appearance.rounding.full
            containerColor: "transparent"
            stateLayerEnabled: false
            rippleColor: Appearance.colors.colOnImage
            Accessible.name: root.avatarActionLabel
            onClicked: {
                focus = false;
                root.avatarActivated();
            }
            contentItem: Item {}
        }
    }

    RowLayout {
        id: profileDetails

        anchors.left: avatarFrame.right
        anchors.leftMargin: Appearance.spacing.large
        anchors.right: parent.right
        anchors.rightMargin: Appearance.spacing.large
        anchors.top: cover.bottom
        height: root.profileAreaHeight
        spacing: Appearance.spacing.large

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: Appearance.spacing.xSmall

            Text {
                Layout.fillWidth: true
                text: root.accountIdentity
                color: Appearance.colors.colOnSurface
                font.family: Fonts.ui
                font.pixelSize: Typography.titleLarge.pixelSize
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
        }

        RippleButton {
            Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
            visible: root.showNetworkStatus
            Layout.maximumWidth: Math.max(48, profileDetails.width * 0.4)
            implicitWidth: networkContent.implicitWidth + Appearance.spacing.large * 2
            implicitHeight: 48
            buttonRadius: Appearance.rounding.full
            containerColor: "transparent"
            stateLayerColor: Appearance.colors.colSecondaryContainer
            pressedStateLayerColor: Appearance.colors.colSecondaryContainer
            hoverStateLayerOpacity: 0.5
            focusStateLayerOpacity: 0.5
            pressedStateLayerOpacity: 0.7
            rippleColor: Appearance.colors.colPrimary
            Accessible.name: root.networkStatusDetail.length > 0 ? root.networkStatusText + ", "
                                                                   + root.networkStatusDetail :
                                                                   root.networkStatusText
            onClicked: root.networkActivated()

            contentItem: ButtonLabel {
                id: networkContent

                iconName: root.networkIconName
                primaryText: root.networkStatusText
                supportingText: root.networkStatusDetail
                maximumTextWidth: 180
                iconColor: Appearance.colors.colPrimary
                primaryPixelSize: Typography.bodyMedium.pixelSize
                primaryWeight: Font.DemiBold
            }
        }
    }
}
