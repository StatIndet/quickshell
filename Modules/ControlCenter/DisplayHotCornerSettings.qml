import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets.common

ColumnLayout {
    id: root

    readonly property var cornerOptions: [
        {
            value: "top-left",
            label: qsTranslate("HotCornersPage", "Top left")
        },
        {
            value: "top-right",
            label: qsTranslate("HotCornersPage", "Top right")
        },
        {
            value: "bottom-left",
            label: qsTranslate("HotCornersPage", "Bottom left")
        },
        {
            value: "bottom-right",
            label: qsTranslate("HotCornersPage", "Bottom right")
        }
    ]
    readonly property var actionOptions: [
        {
            value: "disabled",
            label: qsTranslate("HotCornersPage", "Disabled")
        },
        {
            value: "dashboard:info",
            label: qsTranslate("HotCornersPage", "Information")
        },
        {
            value: "dashboard:drawer",
            label: qsTranslate("HotCornersPage", "Drawer")
        },
        {
            value: "dashboard:weather",
            label: qsTranslate("HotCornersPage", "Weather")
        },
        {
            value: "quicksettings:settings",
            label: qsTranslate("HotCornersPage", "Quick settings")
        },
        {
            value: "quicksettings:network",
            label: qsTranslate("HotCornersPage", "Network")
        },
        {
            value: "quicksettings:bluetooth",
            label: qsTranslate("HotCornersPage", "Bluetooth")
        },
        {
            value: "quicksettings:audio",
            label: qsTranslate("HotCornersPage", "Audio output")
        },
        {
            value: "quicksettings:microphone",
            label: qsTranslate("HotCornersPage", "Microphone")
        },
        {
            value: "quicksettings:idle",
            label: qsTranslate("HotCornersPage", "Idle management")
        },
        {
            value: "quicksettings:night",
            label: qsTranslate("HotCornersPage", "Night light")
        }
    ]

    spacing: Metrics.spacingL

    SettingsSection {
        id: cornerSection

        Layout.fillWidth: true
        flat: true
        title: qsTranslate("HotCornersPage", "Hot corners")
        supportingText: qsTr("Actions apply to all displays.")
        iconName: "open_in_full"

        Repeater {
            model: root.cornerOptions

            DisplayChoice {
                required property var modelData

                Layout.fillWidth: true
                title: modelData.label
                options: root.actionOptions
                value: PersonalizationConfig.hotCornerActions[modelData.value]
                onSelected: value => PersonalizationConfig.setHotCornerAction(modelData.value, value)
            }
        }
    }
}
