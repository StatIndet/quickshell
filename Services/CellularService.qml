pragma Singleton

import QtQuick
import Quickshell
import Clavis.Modem

Singleton {
    id: root

    readonly property bool available: backend.available
    readonly property bool serviceAvailable: backend.serviceAvailable
    readonly property bool enabled: backend.wwanEnabled
    readonly property bool hardwareEnabled: backend.wwanHardwareEnabled
    readonly property bool busy: backend.busy
    readonly property string pendingOperation: backend.pendingOperation
    readonly property var modems: backend.modems
    readonly property var profiles: backend.profiles
    readonly property bool isPrimaryConnection: backend.isPrimaryConnection
    readonly property string lastErrorCode: backend.lastErrorCode
    readonly property string lastError: translateError(backend.lastErrorCode, backend.lastErrorDetail)

    readonly property var primaryModem: {
        const list = root.modems || [];
        if (list.length === 0)
            return null;

        for (const item of list) {
            if (item && item.connected)
                return item;
        }
        for (const item of list) {
            if (item && item.connecting)
                return item;
        }
        for (const item of list) {
            if (item && item.registered)
                return item;
        }
        return list[0];
    }

    readonly property bool connected: primaryModem ? !!primaryModem.connected : false
    readonly property bool connecting: primaryModem ? !!primaryModem.connecting : false
    readonly property int signalStrength: primaryModem ? Number(primaryModem.signalStrength || 0) : 0
    readonly property string accessTechnology: primaryModem ? String(primaryModem.accessTechnology || "") : ""
    readonly property string operatorName: primaryModem ? String(primaryModem.operatorName || "") : ""

    readonly property var activeNetwork: {
        const modem = root.primaryModem;
        if (!modem || !modem.connected)
            return null;

        const name = String(modem.operatorName || modem.activeProfileName || modem.activeApn
                            || modem.accessTechnology || qsTr("Mobile network"));
        return ({
                    "type": "cellular",
                    "name": name,
                    "deviceName": String(modem.deviceName || ""),
                    "ipInterface": String(modem.ipInterface || modem.deviceName || ""),
                    "address": "",
                    "strength": Number(modem.signalStrength || 0),
                    "accessTechnology": String(modem.accessTechnology || ""),
                    "operatorName": String(modem.operatorName || ""),
                    "imei": String(modem.imei || ""),
                    "roaming": !!modem.roaming,
                    "connected": true
                });
    }

    signal profileSaved(bool success, string message)
    signal profileDeleted(bool success, string message)
    signal simUnlocked(bool success, string message)

    function translateError(code, detail) {
        switch (String(code || "")) {
        case "":
            return "";
        case "invalid-apn":
            return qsTr("Enter a valid APN");
        case "invalid-name":
            return qsTr("Enter a valid connection name");
        case "invalid-pin":
            return qsTr("PIN must be 4–8 digits");
        case "invalid-puk":
            return qsTr("PUK must be 8 digits");
        case "incorrect-pin":
            return qsTr("Incorrect PIN or PUK");
        case "sim-pin-required":
            return qsTr("SIM PIN is required");
        case "sim-puk-required":
            return qsTr("SIM PUK is required");
        case "no-sim":
            return qsTr("No SIM card detected");
        case "no-modem-device":
            return qsTr("Cellular modem is unavailable");
        case "no-apn-profile":
            return qsTr("Add an APN before connecting");
        case "not-authorized":
            return qsTr("Permission denied for cellular operation");
        case "profile-not-found":
            return qsTr("APN profile not found");
        default:
            return String(detail || "").trim() || qsTr("Cellular operation failed");
        }
    }

    function iconForStrength(strength) {
        const value = Number(strength || 0);
        if (value >= 80)
            return "signal_cellular_4_bar";
        if (value >= 60)
            return "signal_cellular_3_bar";
        if (value >= 40)
            return "signal_cellular_2_bar";
        if (value >= 20)
            return "signal_cellular_1_bar";
        return "signal_cellular_0_bar";
    }

    function setEnabled(enabled) {
        return backend.setWwanEnabled(!!enabled);
    }

    function toggle() {
        return backend.setWwanEnabled(!root.enabled);
    }

    function connect(modemPath, profileUuid) {
        return backend.connectCellular(String(modemPath || ""), String(profileUuid || ""));
    }

    function disconnect(modemPath) {
        return backend.disconnectCellular(String(modemPath || ""));
    }

    function saveProfile(spec) {
        return backend.saveApnProfile(spec);
    }

    function deleteProfile(uuid) {
        return backend.deleteApnProfile(String(uuid || ""));
    }

    function unlockPin(modemPath, pin) {
        return backend.unlockSimPin(String(modemPath || ""), String(pin || ""));
    }

    function unlockPuk(modemPath, puk, newPin) {
        return backend.unlockSimPuk(String(modemPath || ""), String(puk || ""), String(newPin || ""));
    }

    function clearError() {
        backend.clearError();
    }

    ModemBackend {
        id: backend

        onOperationFinished: (operation, success, errorCode, errorDetail) => {
            const msg = success ? "" : root.translateError(errorCode, errorDetail);
            if (operation === "save-apn")
                root.profileSaved(success, msg);
            else if (operation === "delete-apn")
                root.profileDeleted(success, msg);
            else if (operation === "unlock-sim")
                root.simUnlocked(success, msg);
        }
    }
}
