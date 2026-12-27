import QtQuick
import qs.Common

Column {
    id: root

    required property bool vertical
    required property string label
    required property int percent

    // Reserve the three-digit width so changing utilization never shifts the bar.
    width: vertical ? Sizes.barPillThickness : Metrics.controlHeightM
    spacing: -Metrics.spacingXXS

    Text {
        width: parent.width
        text: root.label
        color: BarColors.foreground
        font.family: Fonts.ui
        font.pixelSize: Typography.labelSmall.pixelSize
        font.weight: Font.Medium
        horizontalAlignment: root.vertical ? Text.AlignHCenter : Text.AlignLeft
    }

    Text {
        width: parent.width
        text: root.percent < 0 ? "—" : qsTr("%1%").arg(root.percent)
        color: BarColors.selected
        font.family: Fonts.ui
        font.pixelSize: Typography.bodyLarge.pixelSize
        font.weight: Font.DemiBold
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: Typography.bodySmall.pixelSize
        horizontalAlignment: root.vertical ? Text.AlignHCenter : Text.AlignLeft
    }
}
