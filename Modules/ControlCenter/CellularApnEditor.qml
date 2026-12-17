import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets.common

StyledFlickable {
    id: root

    property var profile: null
    property bool connectOnCreate: false
    property bool saving: false
    property bool deleting: false
    property string errorMessage: ""
    readonly property bool isNew: !profile || !profile.uuid
    readonly property string trimmedApn: apnField.text.trim()
    readonly property bool validApn: trimmedApn.length > 0 && trimmedApn.length <= 100 && !
                                     /[\x00-\x1f\x7f]/.test(trimmedApn)
    readonly property var readyModem: CellularService.primaryModem
    readonly property bool canConnectModem: CellularService.enabled && CellularService.hardwareEnabled
                                            && readyModem !== null && !readyModem.simMissing
                                            && readyModem.unlockRequired.length === 0

    signal completed

    function resetEditor() {
        root.saving = false;
        root.deleting = false;
        root.errorMessage = "";
        nameField.text = root.profile ? String(root.profile.name || "") : "";
        apnField.text = root.profile ? String(root.profile.apn || "") : "";
        usernameField.text = root.profile ? String(root.profile.username || "") : "";
        passwordField.text = "";
        clearPasswordSwitch.checked = false;
        autoconnectSwitch.checked = root.profile ? !!root.profile.autoconnect : true;
        roamingSwitch.checked = root.profile ? !!root.profile.roamingAllowed : true;
    }

    function clearSensitiveData() {
        passwordField.text = "";
    }

    clip: true
    contentWidth: width
    contentHeight: contentColumn.implicitHeight + Metrics.pageMargin * 2
    Component.onCompleted: resetEditor()
    Component.onDestruction: root.clearSensitiveData()

    Connections {
        function onProfileSaved(success, message) {
            if (!root.saving)
                return;

            root.saving = false;
            if (success) {
                root.clearSensitiveData();
                root.completed();
            } else {
                root.errorMessage = message;
            }
        }

        function onProfileDeleted(success, message) {
            if (!root.deleting)
                return;

            root.deleting = false;
            if (success) {
                root.clearSensitiveData();
                root.completed();
            } else {
                root.errorMessage = message;
            }
        }

        target: CellularService
    }

    ColumnLayout {
        id: contentColumn

        width: Math.min(640, Math.max(0, root.width - Metrics.pageMargin * 2))
        x: Math.max(Metrics.pageMargin, (root.width - width) / 2)
        y: Metrics.pageMargin
        spacing: Metrics.spacingL

        RowLayout {
            Layout.fillWidth: true
            visible: !root.isNew
            spacing: Metrics.spacingS

            ActionButton {
                visible: root.profile !== null && !!root.profile.active
                text: qsTr("Disconnect")
                iconName: "link_off"
                enabled: !CellularService.busy && !root.saving && !root.deleting
                onClicked: CellularService.disconnect(root.readyModem ? root.readyModem.path : "")
            }

            ActionButton {
                visible: root.profile !== null && !root.profile.active && root.canConnectModem
                text: qsTr("Connect")
                iconName: "link"
                enabled: !CellularService.busy && !root.saving && !root.deleting
                onClicked: CellularService.connect(root.readyModem ? root.readyModem.path : "",
                                                   root.profile.uuid)
            }

            ActionButton {
                visible: !root.isNew
                text: qsTr("Delete")
                iconName: "delete"
                enabled: !CellularService.busy && !root.saving && !root.deleting
                onClicked: {
                    root.errorMessage = "";
                    root.deleting = true;
                    if (!CellularService.deleteProfile(root.profile.uuid))
                        root.deleting = false;
                }
            }

            Item {
                Layout.fillWidth: true
            }
        }

        SettingsSection {
            Layout.fillWidth: true
            title: qsTr("Access point")
            iconName: "cell_tower"
            contentSpacing: Metrics.spacingL

            OutlinedTextField {
                id: nameField

                Layout.fillWidth: true
                labelText: qsTr("Name")
                supportingText: qsTr("Defaults to the APN when left empty")
            }

            OutlinedTextField {
                id: apnField

                Layout.fillWidth: true
                labelText: qsTr("APN")
                errorText: text.trim().length > 0 && !root.validApn ? qsTr("Enter a valid APN") : ""
            }

            OutlinedTextField {
                id: usernameField

                Layout.fillWidth: true
                labelText: qsTr("Username")
            }

            OutlinedTextField {
                id: passwordField

                Layout.fillWidth: true
                labelText: qsTr("Password")
                passwordToggle: true
                supportingText: !root.isNew && root.profile && root.profile.hasPassword &&
                                !clearPasswordSwitch.checked ? qsTr("Leave blank to keep the saved password") :
                                                               ""
            }

            SettingsRow {
                Layout.fillWidth: true
                visible: !root.isNew && root.profile !== null && !!root.profile.hasPassword
                title: qsTr("Clear saved password")

                trailing: StyledSwitch {
                    id: clearPasswordSwitch
                }
            }

            SettingsRow {
                Layout.fillWidth: true
                title: qsTr("Connect automatically")

                trailing: StyledSwitch {
                    id: autoconnectSwitch

                    checked: true
                }
            }

            SettingsRow {
                Layout.fillWidth: true
                title: qsTr("Allow data roaming")

                trailing: StyledSwitch {
                    id: roamingSwitch

                    checked: true
                }
            }
        }

        InlineStatusBanner {
            Layout.fillWidth: true
            radius: Metrics.cornerM
            visible: root.errorMessage.length > 0
            tone: "error"
            message: root.errorMessage
        }

        RowLayout {
            Layout.fillWidth: true

            Item {
                Layout.fillWidth: true
            }

            ActionButton {
                id: saveButton

                text: root.isNew && root.connectOnCreate ? qsTr("Save and connect") : root.isNew ? qsTr("Save") :
                                                                                                   qsTr("Apply")
                iconName: "save"
                filled: true
                enabled: root.validApn && !root.saving && !root.deleting && !CellularService.busy
                onClicked: {
                    root.errorMessage = "";
                    root.saving = true;
                    const started = CellularService.saveProfile({
                                                                    "uuid": root.profile ? String(
                                                                                               root.profile.uuid
                                                                                               || "") : "",
                                                                    "name": nameField.text.trim(),
                                                                    "apn": root.trimmedApn,
                                                                    "username": usernameField.text.trim(),
                                                                    "password": passwordField.text,
                                                                    "clearPassword":
                                                                    clearPasswordSwitch.checked,
                                                                    "autoconnect": autoconnectSwitch.checked,
                                                                    "roamingAllowed": roamingSwitch.checked,
                                                                    "connectNow": root.isNew
                                                                                  && root.connectOnCreate,
                                                                    "modemPath": root.readyModem ? String(
                                                                                                       root.readyModem.path
                                                                                                       || "") : ""
                                                                });
                    if (!started) {
                        root.saving = false;
                        root.errorMessage = CellularService.lastError || qsTr("Unable to save APN");
                    }
                }

                InlineBusyIndicator {
                    anchors.right: parent.left
                    anchors.rightMargin: Metrics.spacingXS
                    anchors.verticalCenter: parent.verticalCenter
                    busy: root.saving || root.deleting
                }
            }
        }
    }
}
