pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets.common

SettingsSection {
    id: root
    flat: true
    title: qsTr("Hyprland blur")
    supportingText: qsTr("Changes affect the entire desktop, including other apps.")
    iconName: "blur_on"
    property bool advanced: false
    readonly property var labels: ({
                                       enabled: qsTr("Background blur"),
                                       variant: qsTr("Material"),
                                       size: qsTr("Blur radius"),
                                       passes: qsTr("Passes"),
                                       ignore_opacity: qsTr("Ignore window opacity"),
                                       new_optimizations: qsTr("Blur optimizations"),
                                       xray: qsTr("X-ray"),
                                       proportional: qsTr("Scale blur with opacity"),
                                       noise: qsTr("Noise"),
                                       contrast: qsTr("Contrast"),
                                       brightness: qsTr("Brightness"),
                                       vibrancy: qsTr("Vibrancy"),
                                       vibrancy_darkness: qsTr("Vibrancy in shadows"),
                                       special: qsTr("Special workspace"),
                                       popups: qsTr("Pop-ups"),
                                       popups_ignorealpha: qsTr("Pop-up opacity threshold"),
                                       input_methods: qsTr("Input methods"),
                                       input_methods_ignorealpha: qsTr("Input method opacity threshold"),
                                       "glass:size": qsTr("Glass pattern size"),
                                       "glass:refraction": qsTr("Glass refraction"),
                                       "glass:roughness": qsTr("Glass roughness"),
                                       refraction: qsTr("Refraction"),
                                       bulb: qsTr("Edge width"),
                                       clarity: qsTr("Clarity"),
                                       aberration: qsTr("Chromatic aberration"),
                                       tint: qsTr("Tint"),
                                       speed: qsTr("Speed"),
                                       intensity: qsTr("Intensity"),
                                       color1: qsTr("First color"),
                                       color2: qsTr("Second color"),
                                       iridescence: qsTr("Iridescence"),
                                       strength: qsTr("Strength"),
                                       radius: qsTr("Radius"),
                                       width: qsTr("Width"),
                                       duration: qsTr("Duration (s)"),
                                       color: qsTr("Color"),
                                       damping: qsTr("Damping"),
                                       fill_amount: qsTr("Fill level"),
                                       mass: qsTr("Mass"),
                                       precision: qsTr("Precision"),
                                       turbulence: qsTr("Turbulence"),
                                       distortion: qsTr("Distortion")
                                   })
    readonly property var materials: ({
                                          kawase: "Kawase",
                                          acrylic: qsTr("Acrylic"),
                                          frost: qsTr("Frost"),
                                          drops: qsTr("Drops"),
                                          ripple: qsTr("Ripple"),
                                          water: qsTr("Water"),
                                          prism: qsTr("Prism"),
                                          haze: qsTr("Haze"),
                                          heat_shimmer: qsTr("Heat shimmer"),
                                          aurora: qsTr("Aurora"),
                                          fluid_jar: qsTr("Fluid jar")
                                      })
    readonly property var variants: NativeBlur.options.variant?.choices ?? ({})
    readonly property string material: Object.keys(variants).find(k => variants[k]
                                                                       === NativeBlur.values.variant) || ""
    readonly property var mainKeys: ["enabled", "variant", "size", "passes", "brightness", "contrast",
        "vibrancy", "vibrancy_darkness", "noise"]
    function order(key) {
        if (mainKeys.includes(key))
            return mainKeys.indexOf(key);
        return key.includes(":") && !key.startsWith("glass:") ? 10 : 20;
    }

    HyprlandSetupPrompt {
        Layout.fillWidth: true
        title: root.title
        description: qsTr("Manage all desktop blur settings with Clavis, keeping the current values.")
        integrationState: NativeBlur.managed ? "ready" : HyprlandConfigService.ready("effects") ? "missing" :
                                                                                                  HyprlandConfigService.state(
                                                                                                      "effects")
        blocked: NativeBlur.busy || HyprlandConfigService.busy || integrationState === "conflict" ||
                 !Object.keys(NativeBlur.options).length
        busy: NativeBlur.busy
        error: HyprlandConfigService.readError
        onSetupRequested: NativeBlur.setup()
    }
    InlineStatusBanner {
        Layout.fillWidth: true
        tone: "error"
        visible: message !== ""
        message: NativeBlur.error
    }
    ActionButton {
        visible: NativeBlur.error !== ""
        text: qsTr("Reload")
        enabled: !NativeBlur.busy
        onClicked: {
            NativeBlur.error = "";
            HyprlandConfigService.refresh();
            NativeBlur.read();
        }
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: NativeBlur.managed
        enabled: NativeBlur.ready && !NativeBlur.busy
        Repeater {
            model: Object.keys(NativeBlur.options).sort((a, b) => root.order(a) - root.order(b))
            delegate: Loader {
                id: row
                required property string modelData
                readonly property string key: modelData
                readonly property var spec: NativeBlur.options[key] ?? ({})
                readonly property var current: NativeBlur.values[key] ?? spec.initial
                readonly property string label: root.labels[key] || root.labels[key.split(":").pop()] || key
                Layout.fillWidth: true
                visible: root.order(key) === 20 ? root.advanced : root.order(key) !== 10 ||
                                                  !root.materials[key.split(":")[0]] || key.startsWith(
                                                      root.material + ":")
                enabled: key === "enabled" || NativeBlur.enabled
                opacity: enabled ? 1 : 0.45
                active: row.visible
                sourceComponent: spec.kind === "toggle" ? toggleField : spec.kind === "choice" ? choiceField :
                                                                                                 spec.kind
                                                                                                 === "color"
                                                                                                 ? colorField :
                                                                                                   numberField
                function save(next) {
                    NativeBlur.change(key, next);
                    NativeBlur.commit();
                }
                Component {
                    id: toggleField
                    SettingsRow {
                        title: row.label
                        trailing: StyledSwitch {
                            Accessible.name: row.label
                            checked: row.current === true
                            onToggled: row.save(checked)
                        }
                    }
                }
                Component {
                    id: choiceField
                    DisplayChoice {
                        title: row.label
                        options: Object.entries(row.spec.choices || {}).map(([k, v]) => ({
                            value: String(v),
                            label: root.materials[k] || k
                        })).sort((a, b) => Number(a.value) - Number(b.value))
                        value: String(row.current)
                        onSelected: value => row.save(Number(value))
                    }
                }
                Component {
                    id: colorField
                    RowLayout {
                        Rectangle {
                            implicitWidth: Metrics.controlHeightM
                            implicitHeight: implicitWidth
                            radius: width / 2
                            color: row.spec.kind === "color" ? "#" + row.current : "transparent"
                            border.color: Appearance.colors.colOnSurfaceVariant
                        }
                        OutlinedTextField {
                            Layout.fillWidth: true
                            labelText: qsTr("%1 · AARRGGBB").arg(row.label)
                            text: String(row.current)
                            error: !/^[a-fA-F0-9]{8}$/.test(text)
                            onEditingFinished: {
                                if (!error)
                                    row.save(text.toLowerCase());
                                text = Qt.binding(() => String(row.current));
                            }
                        }
                    }
                }
                Component {
                    id: numberField
                    ColumnLayout {
                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                Layout.fillWidth: true
                                text: row.label
                                font.family: Fonts.ui
                                font.pixelSize: Typography.bodyMedium.pixelSize
                                color: Appearance.colors.colOnSurface
                            }
                            Text {
                                text: String(row.current)
                                font.family: Fonts.numeric
                                font.pixelSize: Typography.bodyMedium.pixelSize
                                color: Appearance.colors.colOnSurfaceVariant
                            }
                        }
                        MaterialSlider {
                            Layout.fillWidth: true
                            accessibleName: row.label
                            from: row.spec.low ?? 0
                            to: row.spec.high ?? 1
                            stepSize: row.spec.kind === "integer" ? 1 : to <= 2 ? 0.0001 : 0.01
                            value: typeof row.current === "number" ? row.current : 0
                            valueFormatter: v => String(Number(v.toFixed(4)))
                            onMoved: v => {
                                NativeBlur.change(row.key, Number(v.toFixed(4)));
                                if (!pressed)
                                    NativeBlur.commit();
                            }
                            onCommitted: NativeBlur.commit()
                        }
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            ActionButton {
                iconName: root.advanced ? "expand_less" : "expand_more"
                text: qsTr("Advanced")
                onClicked: root.advanced = !root.advanced
            }
            Item {
                Layout.fillWidth: true
            }
            ActionButton {
                text: qsTr("Undo")
                enabled: !!NativeBlur.previous
                onClicked: NativeBlur.replaceAll(NativeBlur.previous)
            }
            ActionButton {
                text: qsTr("Restore defaults")
                onClicked: NativeBlur.reset()
            }
        }
    }
}
