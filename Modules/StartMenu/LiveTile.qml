pragma ComponentBehavior: Bound
import QtQuick
import qs.Common
import qs.Components
import qs.Services
import "../../Common/functions/DateFormat.js" as DateFormat
import "../Sidebars/Dashboard/infoTools/calendar_layout.js" as CalendarLayout

Item {
    id: root
    required property var tile
    readonly property bool detailed: tile.size === "wide" || tile.size === "large"
    readonly property real unit: Math.min(width / (detailed ? 4 : 2), height / 2)
    readonly property var player: tile.kind === "media" ? MediaManager.active : null
    readonly property bool available: tile.live !== false && tile.size !== "small" && (tile.kind
                                                                                       === "calendar" || (
                                                                                           tile.kind
                                                                                           === "weather"
                                                                                           ? WeatherPlugin.hasValidData :
                                                                                             !!player
                                                                                             ?.trackTitle))
    visible: available
    clip: true

    component Line: Text {
        font.family: Fonts.ui
        font.pixelSize: Math.max(1, root.unit * 0.19)
        textFormat: Text.PlainText
        color: StartMenuColors.text
        elide: Text.ElideRight
    }

    Loader {
        anchors.fill: parent
        active: root.available
        sourceComponent: root.tile.kind === "calendar" ? calendar : root.tile.kind === "weather" ? weather :
                                                                                                   media
    }

    Component {
        id: calendar
        Item {
            id: dateTile
            readonly property date today: Time.minuteDate
            readonly property var weeks: CalendarLayout.getCalendarLayout(today, true)
            readonly property var headings: DateFormat.calendarWeekdays(I18nService.language)

            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: root.detailed ? parent.width * 0.36 : parent.width
                Line {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: dateTile.today.getDate()
                    font.pixelSize: Math.max(1, root.unit * 0.8)
                    font.weight: Font.Light
                }
                Line {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: DateFormat.compactDate(dateTile.today, I18nService.language, Qt.locale(),
                                                 "ddd, MMM d")
                    font.pixelSize: Math.max(1, root.unit * 0.16)
                }
            }
            Grid {
                id: month
                visible: root.detailed
                columns: 7
                x: parent.width * 0.36
                anchors.verticalCenter: parent.verticalCenter
                readonly property real cell: Math.min((parent.height - 12) / 7, parent.width * 0.61 / 7)
                Repeater {
                    model: root.detailed ? 49 : 0
                    delegate: Rectangle {
                        id: day
                        required property int index
                        readonly property var value: index < 7 ? null : dateTile.weeks[Math.floor(index / 7)
                                                                                       - 1][index % 7]
                        width: month.cell
                        height: width
                        radius: width / 2
                        color: value?.today === 1 ? StartMenuColors.accent : "transparent"
                        Line {
                            anchors.centerIn: parent
                            font.pixelSize: Math.max(1, month.cell * 0.59)
                            text: day.value ? day.value.day : dateTile.headings[day.index]
                            color: day.value?.today === 1 ? StartMenuColors.tint : StartMenuColors.text
                            opacity: day.value?.today === -1 ? 0.4 : 1
                        }
                    }
                }
            }
        }
    }
    Component {
        id: weather
        Item {
            id: forecast
            function temperature(c) {
                return Number.isFinite(c) ? Math.round(UiPreferences.weatherTemperature(c)) + "°" : "–";
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: root.detailed ? parent.width * 0.4 : parent.width
                MaterialSymbol {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: WeatherPlugin.currentIconName || "cloud"
                    iconSize: root.unit * 0.67
                    color: StartMenuColors.text
                }
                Line {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: forecast.temperature(WeatherPlugin.currentTemperatureC)
                    font.pixelSize: Math.max(1, root.unit * 0.52)
                }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                x: parent.width * 0.42
                width: parent.width * 0.55
                spacing: root.unit * 0.06
                visible: root.detailed
                Line {
                    width: parent.width
                    text: WeatherPlugin.locationName
                    font.bold: true
                    font.pixelSize: Math.max(1, root.unit * 0.24)
                }
                Line {
                    width: parent.width
                    text: WeatherPlugin.currentWeatherText
                }
                Repeater {
                    model: Math.min(root.tile.size === "large" ? 5 : 2, WeatherPlugin.dailyForecast.count())
                    delegate: Line {
                        required property int index
                        readonly property var dataDay: WeatherPlugin.dailyForecast.get(index)
                        readonly property date date: new Date(Time.minuteDate.getFullYear(), Time.minuteDate.getMonth(),
                                                              Time.minuteDate.getDate() + index)
                        width: parent.width
                        text: qsTr("%1  %2 / %3").arg(DateFormat.compactDate(date, I18nService.language,
                                                                             Qt.locale(), "ddd")).arg(
                                  forecast.temperature(dataDay.temperatureMaxC)).arg(forecast.temperature(
                                                                                         dataDay.temperatureMinC))
                        font.pixelSize: Math.max(1, root.unit * 0.16)
                    }
                }
            }
        }
    }
    Component {
        id: media
        Item {
            Image {
                id: cover
                anchors.fill: parent
                source: root.player?.trackArtUrl || ""
                sourceSize: Qt.size(512, 512)
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
            }
            MaterialSymbol {
                visible: cover.status !== Image.Ready
                anchors.centerIn: parent
                iconSize: root.unit * 0.65
                color: StartMenuColors.text
                text: "music_note"
            }
            Rectangle {
                visible: root.detailed && cover.status === Image.Ready
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop {
                        position: 0
                        color: "transparent"
                    }
                    GradientStop {
                        position: 1
                        color: "#ee000000"
                    }
                }
            }
            Column {
                visible: root.detailed
                anchors {
                    left: parent.left
                    bottom: parent.bottom
                    right: parent.right
                    margins: root.unit * 0.18
                }
                Line {
                    width: parent.width
                    color: cover.status === Image.Ready ? "#ffffff" : StartMenuColors.text
                    text: root.player?.trackTitle || ""
                    font.pixelSize: Math.max(1, root.unit * 0.26)
                    font.bold: true
                }
                Line {
                    width: parent.width
                    color: cover.status === Image.Ready ? "#ffffff" : StartMenuColors.text
                    text: root.player?.trackArtist || ""
                }
            }
        }
    }
}
