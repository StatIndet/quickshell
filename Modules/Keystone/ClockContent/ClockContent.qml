import QtQuick
import qs.Common
import qs.Services
import "../../../Common/functions/DateFormat.js" as DateFormat

Item {
    id: root

    readonly property real contentLength: horizontalClockLayout.implicitWidth

    // Keep a pill-sized resting surface even with a short 24-hour clock.
    readonly property real restingLength: Math.max(180, contentLength + 2
                                                   * PersonalizationConfig.keystoneClockPadding)

    property var player
    readonly property bool hideDate: PersonalizationConfig.keystoneHideDate
    property string dateStr: ""
    readonly property string clockFamily: Fonts.systemClock
    readonly property var horizontalClockAxes: root.safeHorizontalClockAxes(
                                                   PersonalizationConfig.horizontalClockAxes)
    readonly property real horizontalFontSize: root.boundedNumber(
                                                   PersonalizationConfig.horizontalClockFontSize, 22, 16, 28)
    // 【核心变化1】把时间拆分成 4 个独立的整数型变量，绑定动画目标值
    property int h0: 0
    property int h1: 0
    property int m0: 0
    property int m1: 0
    property string periodLead: "A"

    function boundedNumber(value, fallback, minimum, maximum) {
        const numberValue = Number(value);
        if (!isFinite(numberValue))
            return fallback;

        return Math.max(minimum, Math.min(maximum, numberValue));
    }

    function safeHorizontalClockAxes(source) {
        const defaults = PersonalizationConfig.horizontalClockAxisDefaults;
        const minimums = PersonalizationConfig.horizontalClockAxisMinimums;
        const maximums = PersonalizationConfig.horizontalClockAxisMaximums;
        const result = {};
        const names = ["wght", "wdth", "opsz", "GRAD", "ROND", "slnt"];
        const values = source && typeof source === "object" ? source : {};
        for (let i = 0; i < names.length; i += 1) {
            const name = names[i];
            result[name] = root.boundedNumber(values[name], defaults[name], minimums[name], maximums[name]);
        }
        return result;
    }

    function horizontalDigitColor(id) {
        const defaults = PersonalizationConfig.horizontalClockDigitDefaults;
        const configured = PersonalizationConfig.horizontalClockDigits;
        const fallback = defaults[id] || {};
        const candidate = configured && configured[id] ? configured[id] : fallback;
        if (candidate.colorRole === "custom" && /^#([0-9a-f]{6}|[0-9a-f]{8})$/i.test(String(
                                                                                         candidate.customColor
                                                                                         || "")))
            return candidate.customColor;

        return candidate.colorRole === "inversePrimary" ? Appearance.colors.colInversePrimary :
                                                          Appearance.colors.colPrimary;
    }

    function formatDate(date) {
        if (DateFormat.isChinese(I18nService.language))
            return String(date.getMonth() + 1).padStart(2, "0") + "月" + String(date.getDate()).padStart(2, "0")
                    + "日" + DateFormat.shortWeekdays(I18nService.language)[date.getDay()];

        return DateFormat.compactDate(date, I18nService.language, Qt.locale(I18nService.language),
                                      "ddd dd MMM");
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            let d = new Date();
            root.dateStr = root.formatDate(d);
            const hour24 = d.getHours();
            const displayHour = UiPreferences.useTwelveHourClock ? ((hour24 + 11) % 12) + 1 : hour24;
            let hStr = displayHour.toString().padStart(2, '0');
            let mStr = d.getMinutes().toString().padStart(2, '0');
            root.periodLead = hour24 >= 12 ? "P" : "A";
            // 转换为整数，驱动数字翻页动画
            root.h0 = parseInt(hStr[0]);
            root.h1 = parseInt(hStr[1]);
            root.m0 = parseInt(mStr[0]);
            root.m1 = parseInt(mStr[1]);
        }
    }

    Row {
        id: horizontalClockLayout
        anchors.centerIn: parent
        spacing: root.hideDate ? 0 : 10

        // --- 左侧日期部分 ---
        Text {
            text: root.dateStr
            visible: !root.hideDate
            width: root.hideDate ? 0 : implicitWidth
            color: Appearance.colors.colPrimary
            font.family: Fonts.ui
            font.pixelSize: 13
            font.bold: true
            anchors.verticalCenter: parent.verticalCenter
        }

        Item {
            visible: !root.hideDate
            width: root.hideDate ? 0 : 8
            height: root.horizontalFontSize + 2
            anchors.verticalCenter: parent.verticalCenter

            Rectangle {
                anchors.centerIn: parent
                width: 2
                height: 14
                radius: width / 2
                color: Appearance.colors.colOutlineVariant
            }
        }

        // --- 右侧 Standby 滚动时钟 ---
        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 5

            // 小时部分
            Row {
                spacing: -1

                RollingDigit {
                    targetDigit: root.h0
                    digitColor: root.horizontalDigitColor("h0")
                }

                RollingDigit {
                    targetDigit: root.h1
                    digitColor: root.horizontalDigitColor("h1")
                }
            }

            ClockLetter {
                letterId: "separator"
                value: ":"
            }

            // 分钟部分
            Row {
                spacing: 1

                RollingDigit {
                    targetDigit: root.m0
                    digitColor: root.horizontalDigitColor("m0")
                }

                RollingDigit {
                    targetDigit: root.m1
                    digitColor: root.horizontalDigitColor("m1")
                }
            }

            Row {
                visible: UiPreferences.useTwelveHourClock
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0

                ClockLetter {
                    letterId: "ap"
                    value: root.periodLead
                }

                ClockLetter {
                    letterId: "periodM"
                    value: "M"
                }
            }
        }
    }

    // ============================================================
    // 【核心变化2】定义可复用的滚动数字组件 (Qt 6 内联组件)
    // ============================================================
    component RollingDigit: Item {
        id: digitContainer

        property int targetDigit: 0
        property color digitColor: "white"
        readonly property real lineHeight: Math.max(18, root.horizontalFontSize + 2)

        width: digitMetrics.advanceWidth
        height: lineHeight
        clip: true
        anchors.verticalCenter: parent.verticalCenter

        TextMetrics {
            id: digitMetrics
            font: digitText.font
            text: String(digitContainer.targetDigit)
        }

        Text {
            id: digitText
            width: digitContainer.width
            horizontalAlignment: Text.AlignHCenter

            // 一次性渲染 0-9，通过改变 y 坐标来实现滚动
            text: "0\n1\n2\n3\n4\n5\n6\n7\n8\n9"
            color: digitContainer.digitColor
            font.family: root.clockFamily
            font.variableAxes: root.horizontalClockAxes
            font.pixelSize: root.horizontalFontSize
            lineHeight: digitContainer.lineHeight
            lineHeightMode: Text.FixedHeight
            // 计算 y 轴偏移量
            y: -digitContainer.targetDigit * digitContainer.lineHeight

            // 弹性动画，带来带有惯性回弹的机械翻页感
            Behavior on y {
                SpringAnimation {
                    spring: 3.5
                    damping: 0.75
                    mass: 1
                }
            }
        }
    }

    component ClockLetter: Item {
        id: letterContainer

        required property string letterId
        required property string value
        readonly property real lineHeight: Math.max(18, root.horizontalFontSize + 2)

        width: letterText.implicitWidth
        height: lineHeight
        anchors.verticalCenter: parent.verticalCenter

        Text {
            id: letterText

            text: letterContainer.value
            color: root.horizontalDigitColor(letterContainer.letterId)
            font.family: root.clockFamily
            font.variableAxes: root.horizontalClockAxes
            font.pixelSize: root.horizontalFontSize
            lineHeight: letterContainer.lineHeight
            lineHeightMode: Text.FixedHeight
        }
    }
}
