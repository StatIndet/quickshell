import QtQuick
import qs.Common
import qs.Services

Rectangle {
    id: root

    required property BarAxis axis
    readonly property color tint: Appearance.colors.colLayer0Base

    anchors.fill: parent
    visible: HyprlandConfigService.barBlur
    rotation: axis.isBottom || axis.isRight ? 180 : 0

    // Hyprland uses the surface alpha to blend the live, blurred backdrop.
    // Ease out to zero before the surface ends, including at fractional scales.
    gradient: Gradient {
        orientation: root.axis.isHorizontal ? Gradient.Vertical : Gradient.Horizontal

        GradientStop {
            position: 0
            color: Appearance.applyAlpha(root.tint, 0.5)
        }
        GradientStop {
            position: 0.28
            color: Appearance.applyAlpha(root.tint, 0.38)
        }
        GradientStop {
            position: 0.56
            color: Appearance.applyAlpha(root.tint, 0.17)
        }
        GradientStop {
            position: 0.8
            color: Appearance.applyAlpha(root.tint, 0.035)
        }
        GradientStop {
            position: 0.98
            color: Appearance.applyAlpha(root.tint, 0)
        }
    }
}
