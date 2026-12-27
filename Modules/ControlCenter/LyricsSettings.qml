pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import Clavis.Lyrics
import qs.Common
import qs.Services
import qs.Widgets.common

KeystoneSection {
    id: root

    iconName: "lyrics"

    readonly property var saved: PersonalizationConfig.lyricsOptions
    property var draft: saved
    property string fileError: ""
    property bool testing: false
    property string testedSource: ""
    property var report: null
    readonly property bool supported: typeof Lyrics.importSource === "function"
    readonly property bool validUrl: supported && !!source.url && Lyrics.validSourceUrl(source.url)
    readonly property bool dirty: JSON.stringify(draft) !== JSON.stringify(saved)
    readonly property bool useHttp: draft.enabled === true
    readonly property var source: LyricsTrackService.resolve(draft)
    readonly property var selected: LyricsTrackService.provider(draft.file)
    readonly property var choices: {
        const list = [
                  {
                      label: qsTr("Direct URL"),
                      value: ""
                  }
              ];
        for (const entry of LyricsTrackService.files)
            list.push({
                          label: entry.name ? entry.name + " · " + entry.file : entry.file,
                          value: entry.file
                      });
        if (draft.file && !selected)
            list.push({
                          label: draft.file,
                          value: draft.file
                      });
        return list;
    }

    function editUrl(url) {
        // Keep legacy field overrides only for the URL they were saved with.
        const settings = url === saved.url ? Object.assign({}, saved) : {};
        for (const key of ["enabled", "prefer", "simulate", "player", "file"]) {
            if (draft[key] !== undefined)
                settings[key] = draft[key];
            else
                delete settings[key];
        }
        settings.url = url;
        draft = settings;
        report = null;
    }

    function change(key, value) {
        const options = Object.assign({}, draft);
        fileError = "";
        options[key] = value;
        draft = options;
        report = null;
    }

    function save(options) {
        PersonalizationConfig.saveLyricsOptions(options);
        draft = Qt.binding(() => root.saved);
    }

    function explain(result) {
        switch (result.error) {
        case "manifest":
            return qsTr("Invalid provider file. Check the name, URL and field definitions.");
        case "version":
            return qsTr("Only provider file version 1 is supported.");
        case "read":
            return qsTr("Choose a readable local .json file up to 64 KiB.");
        case "write":
            return qsTr("Could not write to the providers folder.");
        case "exists":
            return qsTr("This filename is already in use. Rename the file before importing.");
        case "missing":
            return qsTr("The selected file is missing. Restore it or choose another source.");
        case "refused":
            return qsTr("Connection refused. Check the service and port.");
        case "url":
            return qsTr("Enter an HTTP or HTTPS URL with a fixed host. Check the placeholders.");
        case "player":
            return qsTr("Start playback in the selected player to test this source.");
        case "track":
            return qsTr("Play a track to test a URL template.");
        case "changed":
            return qsTr("The track changed. Test again.");
        case "mismatch":
            return qsTr("The response belongs to another track.");
        case "size":
            return qsTr("The response exceeds 2 MB.");
        case "http":
            return qsTr("The server returned HTTP %1.").arg(result.code);
        case "timeout":
            return qsTr("The request timed out.");
        case "network":
            return qsTr("Could not connect to the lyrics source.");
        case "format":
            return qsTr("No usable lyrics. Check the format and field paths.");
        default:
            const timing = result.timing === 3 ? qsTr("Word timing") : result.timing === 2 ? qsTr(
                                                                                                 "Line timing only") :
                                                                                             qsTr("No timing");
            return qsTr("Connected · %1 · %2 · Lines %3 · Translations %4").arg(result.format).arg(timing).arg(
                        result.lines).arg(result.translations);
        }
    }

    readonly property var players: {
        const options = [
                  {
                      label: qsTr("All players"),
                      value: ""
                  }
              ];
        if (!root.supported)
            return options;
        const known = new Set();
        for (const player of MediaManager.list) {
            const name = Lyrics.playerName(player.dbusName || player.identity);
            if (name && !known.has(name)) {
                known.add(name);
                options.push({
                                 label: player.identity || name,
                                 value: name
                             });
            }
        }
        for (const name of [root.saved.player, root.draft.player]) {
            if (name && !known.has(name)) {
                options.push({
                                 label: name,
                                 value: name
                             });
                known.add(name);
            }
        }
        return options;
    }

    Connections {
        target: Lyrics
        function onSourceFilesChanged() {
            if (root.draft.file)
                root.report = null;
        }
        ignoreUnknownSignals: true
        function onSourceTested(result) {
            if (!root.testing)
                return;
            root.testing = false;
            root.report = root.testedSource === JSON.stringify(root.source) ? result : null;
        }
    }

    FileDialog {
        id: picker
        title: qsTr("Import lyrics source")
        nameFilters: ["JSON (*.json)"]
        onAccepted: {
            const result = Lyrics.importSource(selectedFile, root.saved.file || "");
            if (result.error)
                root.fileError = root.explain(result);
            else
                root.change("file", result.file);
        }
    }

    component Choice: SettingsRow {
        id: choice
        required property string key
        required property var choices
        property string fallback: ""
        Layout.fillWidth: true
        trailing: SearchSelectMenuField {
            implicitWidth: Math.min(224, choice.width * 0.49)
            implicitHeight: 40
            closeOnAccept: true
            options: choice.choices
            value: root.draft[choice.key] || choice.fallback
            onAccepted: value => root.change(choice.key, value)
        }
    }

    InlineStatusBanner {
        Layout.fillWidth: true
        visible: !root.supported
        tone: "warning"
        message: qsTr("Restart the shell to load the updated lyrics module.")
    }

    SettingsRow {
        Layout.fillWidth: true
        enabled: root.supported
        title: qsTr("Simulate word highlighting")
        supportingText: qsTr("Distribute characters evenly across lines without word timing.")
        trailing: StyledSwitch {
            checked: !!root.saved.simulate
            Accessible.name: qsTr("Simulate word highlighting")
            onToggled: {
                if (root.dirty)
                    root.change("simulate", checked);
                PersonalizationConfig.saveLyricsOptions(Object.assign({}, root.saved, {
                                                                          simulate: checked
                                                                      }));
            }
        }
    }

    SettingsRow {
        Layout.fillWidth: true
        enabled: root.supported && !root.testing
        title: qsTr("Custom HTTP lyrics source")
        trailing: StyledSwitch {
            checked: root.useHttp
            Accessible.name: qsTr("Custom HTTP lyrics source")
            onToggled: {
                if (checked) {
                    root.change("enabled", true);
                } else {
                    root.save(Object.assign({}, root.saved, {
                                                enabled: false
                                            }));
                    root.report = null;
                }
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        visible: root.supported && root.useHttp
        enabled: !root.testing
        spacing: Metrics.spacingS

        Choice {
            title: qsTr("Lyrics source")
            key: "file"
            choices: root.choices
        }

        Flow {
            Layout.fillWidth: true
            spacing: Metrics.spacingS
            ActionButton {
                text: qsTr("Import lyrics source")
                onClicked: picker.open()
            }
            ActionButton {
                text: qsTr("Open folder")
                onClicked: {
                    const url = Lyrics.sourceDirectory();
                    root.fileError = url.toString() && Qt.openUrlExternally(url) ? "" : qsTr(
                                                                                       "Could not open the providers folder.");

                }
            }
        }

        InlineStatusBanner {
            Layout.fillWidth: true
            visible: !!message
            tone: "error"
            message: root.fileError || (root.draft.file && !root.selected?.settings ? root.explain({
                                                                                                       error: root.selected
                                                                                                              ?.error
                                                                                                              || "missing"
                                                                                                   }) : "")
        }

        Text {
            Layout.fillWidth: true
            visible: !!root.selected?.settings
            textFormat: Text.PlainText
            text: qsTr("%1\nPlayer · %2").arg(root.source.url || "").arg(root.source.player || qsTr(
                                                                             "All players"))
            font.family: Fonts.ui
            font.pixelSize: 14
            color: Appearance.colors.colOnSurface
            wrapMode: Text.WrapAnywhere
        }

        OutlinedTextField {
            id: address
            Layout.fillWidth: true
            visible: !root.draft.file
            labelText: qsTr("API URL")
            text: root.draft.url || ""
            errorText: !!root.draft.url && !root.validUrl && !address.fieldItem.activeFocus ? root.explain({
                                                                                                               error: "url"
                                                                                                           }) : ""
            fieldItem.onTextEdited: root.editUrl(address.text.trim())
        }

        Text {
            Layout.fillWidth: true
            visible: !root.draft.file && address.fieldItem.activeFocus
            text: "{title}  {artist}  {album}  {duration}  {durationMs}  {player}"
            font.family: Fonts.mono
            font.pixelSize: 12
            color: Appearance.colors.colOnSurfaceVariant
            wrapMode: Text.Wrap
        }

        Text {
            Layout.fillWidth: true
            text: qsTr(
                      "Only use trusted URLs. Placeholders send track details to the server. The URL is saved as plain text.")
            font.family: Fonts.ui
            font.pixelSize: 13
            color: Appearance.colors.colOnSurfaceVariant
            wrapMode: Text.Wrap
        }

        Choice {
            visible: !root.draft.file
            title: qsTr("Player")
            key: "player"
            choices: root.players
        }

        SettingsRow {
            Layout.fillWidth: true
            title: qsTr("Prefer custom lyrics")
            supportingText: qsTr("When off, use this source for missing lyrics or better timing.")
            trailing: StyledSwitch {
                checked: root.draft.prefer !== false
                Accessible.name: qsTr("Prefer custom lyrics")
                onToggled: root.change("prefer", checked)
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: root.supported && root.useHttp
        Item {
            Layout.fillWidth: true
        }
        InlineBusyIndicator {
            busy: root.testing
        }
        ActionButton {
            text: qsTr("Test connection")
            enabled: !root.testing && root.validUrl
            onClicked: {
                root.testing = true;
                root.testedSource = JSON.stringify(root.source);
                Lyrics.testSource(root.source);
            }
        }
        ActionButton {
            filled: true
            text: qsTr("Apply")
            enabled: root.dirty && !root.testing && root.validUrl
            onClicked: root.save(root.draft)
        }
    }

    InlineStatusBanner {
        Layout.fillWidth: true
        visible: !!root.report && root.useHttp
        tone: root.report?.error ? "error" : "info"
        message: root.report ? root.explain(root.report) : ""
    }
}
