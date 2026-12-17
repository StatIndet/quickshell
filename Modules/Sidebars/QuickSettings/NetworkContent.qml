import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import qs.Common
import qs.Components
import qs.Services
import qs.Widgets.common

WidgetPanel {
    id: root

    property bool foreground: false
    readonly property bool isActive: root.foreground && WidgetState.quickSettingsView === "network"
    property bool scanLeaseAcquired: false
    property bool initialLoadAttempted: false
    property bool initialLoading: false
    property bool refreshLoading: false
    property var pendingForgetNetwork: null
    readonly property bool networkUsable: NetworkService.available && NetworkService.wifiAvailable
                                          && NetworkService.wifiEnabled
    readonly property var savedWifiProfiles: NetworkService.savedWifiProfiles
    readonly property var availableWifiNetworks: NetworkService.availableWifiNetworks
    readonly property bool linearLoading: (NetworkService.busy && !refreshLoading) || CellularService.busy
    readonly property string stateMessage: {
        if (NetworkService.lastError.length > 0)
            return NetworkService.lastError;

        if (CellularService.lastError.length > 0)
            return CellularService.lastError;

        if (!NetworkService.available)
            return qsTr("NetworkManager is currently unavailable");

        if (!NetworkService.wifiAvailable)
            return CellularService.connected ? "" : qsTr("No Wi-Fi device detected");

        if (!NetworkService.wifiHardwareEnabled)
            return CellularService.connected ? "" : qsTr("Wi-Fi is blocked by a hardware switch or rfkill");

        if (!NetworkService.wifiEnabled)
            return CellularService.connected ? "" : qsTr("Wi-Fi is off");

        return "";
    }

    function beginInitialLoad() {
        if (!root.isActive || !root.networkUsable || root.initialLoadAttempted)
            return;

        initialLoadTimer.stop();
        root.initialLoadAttempted = true;
        initialLoading = NetworkService.availableWifiNetworks.length === 0;
        if (initialLoading)
            initialLoadTimer.restart();
    }

    function finishTransientLoading() {
        initialLoading = false;
        refreshLoading = false;
        initialLoadTimer.stop();
        refreshTimer.stop();
    }

    function updateScanLease() {
        if (isActive && !scanLeaseAcquired) {
            NetworkService.acquireScan("right-sidebar-network");
            scanLeaseAcquired = true;
            Qt.callLater(root.beginInitialLoad);
        } else if (!isActive && scanLeaseAcquired) {
            NetworkService.releaseScan("right-sidebar-network");
            scanLeaseAcquired = false;
            finishTransientLoading();
            NetworkService.cancelPasswordRequest(null);
        }
    }

    function requestRefresh() {
        if (!root.networkUsable || root.refreshLoading)
            return;

        initialLoading = false;
        initialLoadTimer.stop();
        refreshLoading = true;
        refreshTimer.restart();
        NetworkService.requestScan();
    }

    function connectivityText() {
        if (NetworkService.captivePortal)
            return qsTr("Network sign-in required");

        if (NetworkService.limitedConnectivity)
            return qsTr("Network connectivity is limited");

        if (NetworkService.internetAvailable)
            return qsTr("Internet is available");

        if (NetworkService.connected)
            return qsTr("Connected; internet access could not be confirmed");

        return qsTr("No active connection");
    }

    function savedProfileDetails(profile) {
        const details = [];
        const profileName = String(profile.name || "");
        const ssid = String(profile.ssid || "");
        if (profileName.length > 0 && profileName !== ssid)
            details.push(ssid);

        if (profile.ipv4Method === "manual")
            details.push(qsTr("Manual IPv4"));
        else if (profile.customDns)
            details.push(qsTr("DHCP + custom DNS"));
        else
            details.push(qsTr("Automatic (DHCP)"));
        if (profile.autoconnect)
            details.push(qsTr("Connect automatically"));

        return details.join(" · ");
    }

    function forgetTargetLabel(target) {
        if (!target)
            return "";

        const name = String(target.name || target.ssid || "");
        if (!target.uuid)
            return name;

        const details = root.savedProfileDetails(target);
        return details.length > 0 ? name + " · " + details : name;
    }

    title: qsTr("Network")
    icon: "wifi"
    showBackButton: true
    backAction: () => {
        return WidgetState.quickSettingsView = "settings";
    }
    onIsActiveChanged: updateScanLease()
    onAvailableWifiNetworksChanged: {
        if (NetworkService.availableWifiNetworks.length > 0)
            root.finishTransientLoading();
    }
    Component.onCompleted: updateScanLease()
    Component.onDestruction: {
        if (scanLeaseAcquired)
            NetworkService.releaseScan("right-sidebar-network");

        NetworkService.cancelPasswordRequest(null);
    }

    Connections {
        function onWifiEnabledChanged() {
            if (!NetworkService.wifiEnabled)
                root.finishTransientLoading();
            else if (root.isActive)
                Qt.callLater(root.beginInitialLoad);
        }

        function onOperationFailed(operation, message) {
            if (operation === "scan") {
                root.refreshLoading = false;
                refreshTimer.stop();
            }
        }

        target: NetworkService
    }

    Timer {
        id: initialLoadTimer

        interval: 4000
        repeat: false
        onTriggered: root.initialLoading = false
    }

    Timer {
        id: refreshTimer

        interval: 4000
        repeat: false
        onTriggered: root.refreshLoading = false
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: Appearance.spacing.small

        ProgressBar {
            Layout.fillWidth: true
            Layout.preferredHeight: root.linearLoading ? 4 : 0
            opacity: root.linearLoading ? 1 : 0
            indeterminate: true
            Material.accent: Appearance.colors.colPrimary

            Behavior on Layout.preferredHeight {
                ElementMoveAnimation {}
            }

            Behavior on opacity {
                ElementMoveAnimation {}
            }
        }

        SidebarFlickable {
            id: sidebarScroll
            refreshEnabled: root.isActive && root.networkUsable && !NetworkService.busy
            refreshing: root.refreshLoading
            onRefreshRequested: root.requestRefresh()

            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: networkContent.implicitHeight + sidebarScroll.contentTopInset

            ColumnLayout {
                id: networkContent
                y: sidebarScroll.contentTopInset

                width: parent.width
                spacing: Metrics.spacingL
                SettingsSection {
                    pullExpansion: sidebarScroll.detailExpansion
                    Layout.topMargin: sidebarScroll.gapFor(0, 1)
                    Layout.fillWidth: true

                    SettingsRow {
                        Layout.fillWidth: true
                        iconName: {
                            if (!NetworkService.connected)
                                return "wifi_off";
                            if (NetworkService.activeNetwork && NetworkService.activeNetwork.type === "wired")
                                return "lan";
                            if (NetworkService.activeNetwork && NetworkService.activeNetwork.type
                                    === "cellular")
                                return CellularService.iconForStrength(NetworkService.signalStrength);
                            return "wifi";
                        }
                        title: NetworkService.activeNetwork ? NetworkService.activeConnection : qsTr(
                                                                  "Not connected")
                        supportingText: root.connectivityText()
                        highlighted: NetworkService.connected

                        trailing: RowLayout {
                            spacing: Appearance.spacing.xSmall

                            Text {
                                visible: NetworkService.wifiConnected || (NetworkService.activeNetwork
                                                                          && NetworkService.activeNetwork.type
                                                                          === "cellular")
                                text: (NetworkService.activeNetwork && NetworkService.activeNetwork.type
                                       === "cellular" && NetworkService.activeNetwork.accessTechnology
                                       ? NetworkService.activeNetwork.accessTechnology + " · " : "")
                                      + NetworkService.signalStrength + "%"
                                color: Appearance.colors.colOnLayer1
                                font.family: Fonts.numeric
                                font.pixelSize: 12
                            }

                            MaterialSymbol {
                                text: NetworkService.internetAvailable ? "language" :
                                                                         NetworkService.captivePortal
                                                                         ? "captive_portal" : "public_off"
                                iconSize: 19
                                color: NetworkService.internetAvailable ? Appearance.colors.colPrimary :
                                                                          Appearance.colors.colOnLayer1
                            }
                        }
                    }

                    ActionButton {
                        Layout.fillWidth: true
                        visible: NetworkService.captivePortal
                        text: qsTr("Open network portal")
                        filled: true
                        onClicked: {
                            WidgetState.closeAllPopups();
                            NetworkService.openPublicWifiPortal();
                        }
                    }
                }
                InlineStatusBanner {
                    Layout.topMargin: sidebarScroll.gapFor(1, 1)
                    Layout.fillWidth: true
                    visible: root.stateMessage.length > 0
                    tone: NetworkService.lastError.length > 0 ? "error" : "info"
                    message: root.stateMessage
                }

                SettingsSection {
                    pullExpansion: sidebarScroll.detailExpansion
                    Layout.topMargin: sidebarScroll.gapFor(2, 1)

                    Layout.fillWidth: true
                    visible: NetworkService.wiredDevices.length > 0
                    title: qsTr("Wired connections")
                    iconName: "lan"

                    Repeater {
                        model: wiredPages.items

                        SettingsRow {
                            required property var modelData
                            required property int index
                            Layout.topMargin: sidebarScroll.gapFor(index, 0.16)

                            Layout.fillWidth: true
                            title: modelData.name
                            iconName: "lan"
                            highlighted: modelData.connected
                            supportingText: !modelData.hasLink ? qsTr("Network cable unplugged") :
                                                                 modelData.linkSpeed > 0 ? qsTr("%1 Mbps").arg(
                                                                                               modelData.linkSpeed) :
                                                                                           ""
                            trailing: ActionButton {
                                text: modelData.connected ? qsTr("Disconnect") : qsTr("Connect")
                                enabled: modelData.hasLink && !NetworkService.busy
                                onClicked: {
                                    if (modelData.connected)
                                        NetworkService.disconnectNetwork(modelData);
                                    else
                                        NetworkService.connectNetwork(modelData);
                                }
                            }
                        }
                    }
                    ListPagination {
                        id: wiredPages
                        model: NetworkService.wiredDevices
                    }
                }

                SettingsSection {
                    pullExpansion: sidebarScroll.detailExpansion
                    Layout.topMargin: sidebarScroll.gapFor(2, 1)

                    Layout.fillWidth: true
                    visible: CellularService.available
                    title: qsTr("Mobile network")
                    iconName: "signal_cellular_alt"

                    SettingsRow {
                        Layout.fillWidth: true
                        title: qsTr("Mobile data")
                        supportingText: !CellularService.hardwareEnabled ? qsTr(
                                                                               "Disabled by a hardware switch or rfkill") :
                                                                           ""

                        trailing: StyledSwitch {
                            checked: CellularService.enabled
                            enabled: CellularService.hardwareEnabled && !CellularService.busy
                            onToggled: CellularService.setEnabled(checked)
                        }
                    }

                    SettingsRow {
                        id: cellularStatusRow

                        readonly property var modem: CellularService.primaryModem

                        Layout.fillWidth: true
                        visible: CellularService.enabled && CellularService.hardwareEnabled && modem !== null
                        iconName: !modem ? "signal_cellular_alt" : modem.simMissing ? "no_sim" :
                                                                                      modem.unlockRequired.length
                                                                                      > 0 ? "sim_card" :
                                                                                            modem.connected
                                                                                            ? CellularService.iconForStrength(
                                                                                                  modem.signalStrength) :
                                                                                              "signal_cellular_alt"
                        title: {
                            if (!modem)
                                return "";
                            if (modem.simMissing)
                                return qsTr("No SIM card");
                            if (modem.unlockRequired.length > 0)
                                return qsTr("SIM locked");
                            return modem.operatorName || modem.activeProfileName || modem.model || qsTr(
                                        "Mobile network");
                        }
                        supportingText: {
                            if (!modem)
                                return "";
                            if (modem.simMissing)
                                return modem.model || modem.deviceName || "";
                            if (modem.unlockRequired.length > 0)
                                return qsTr("Unlock SIM in settings");
                            if (modem.connecting)
                                return qsTr("Connecting");
                            if (modem.searching)
                                return qsTr("Searching");
                            if (modem.connected || modem.registered)
                                return [modem.accessTechnology, qsTr("%1%").arg(modem.signalStrength),
                                        modem.roaming ? qsTr("Roaming") : ""].filter(Boolean).join(" · ");
                            return modem.deviceName || "";
                        }
                        highlighted: modem ? !!modem.connected : false

                        trailing: ActionButton {
                            visible: cellularStatusRow.modem !== null && !cellularStatusRow.modem.simMissing
                            enabled: !CellularService.busy && (!cellularStatusRow.modem || (
                                                                   !cellularStatusRow.modem.connecting &&
                                                                   !cellularStatusRow.modem.disconnecting))
                            text: {
                                if (!cellularStatusRow.modem)
                                    return "";
                                if (cellularStatusRow.modem.unlockRequired.length > 0)
                                    return qsTr("Unlock");
                                if (cellularStatusRow.modem.connected)
                                    return qsTr("Disconnect");
                                return qsTr("Connect");
                            }
                            onClicked: {
                                const modem = cellularStatusRow.modem;
                                if (!modem)
                                    return;
                                if (modem.unlockRequired.length > 0 || (CellularService.profiles.length === 0
                                                                        && !modem.connected)) {
                                    WidgetState.closeAllPopups();
                                    ControlCenterService.openSearch("general.network.section.mobile-network");
                                    return;
                                }
                                if (modem.connected)
                                    CellularService.disconnect(modem.path);
                                else
                                    CellularService.connect(modem.path, "");
                            }
                        }
                    }
                }

                SettingsSection {
                    pullExpansion: sidebarScroll.detailExpansion
                    Layout.topMargin: sidebarScroll.gapFor(3, 1)

                    Layout.fillWidth: true
                    visible: NetworkService.activeWifi !== null
                    title: qsTr("Connection details")
                    iconName: "wifi"

                    SettingsRow {
                        Layout.fillWidth: true
                        title: qsTr("Signal strength")
                        supportingText: qsTr("%1%").arg(NetworkService.signalStrength)
                    }
                    SettingsRow {
                        Layout.fillWidth: true
                        title: qsTr("Security")
                        supportingText: NetworkService.activeWifi && NetworkService.activeWifi.isSecure ? qsTr(
                                                                                                              "Protected network") :
                                                                                                          qsTr("Open network")
                    }
                    SettingsRow {
                        Layout.fillWidth: true
                        title: qsTr("Network adapter")
                        supportingText: NetworkService.activeWifi ? NetworkService.activeWifi.deviceName : ""
                    }
                    ActionButton {
                        text: qsTr("Disconnect")
                        enabled: !NetworkService.busy
                        onClicked: NetworkService.disconnectWifiNetwork()
                    }
                }

                SettingsSection {
                    pullExpansion: sidebarScroll.detailExpansion
                    Layout.topMargin: sidebarScroll.gapFor(4, 1)

                    Layout.fillWidth: true
                    visible: root.networkUsable && root.savedWifiProfiles.length > 0
                    title: qsTr("Saved networks")

                    Repeater {
                        model: savedPages.items

                        SavedWifiProfileItem {
                            required property var modelData
                            required property int index
                            Layout.topMargin: sidebarScroll.gapFor(index, 0.16)

                            Layout.fillWidth: true
                            profile: modelData
                        }
                    }
                    ListPagination {
                        id: savedPages
                        model: root.savedWifiProfiles
                    }
                }

                SettingsSection {
                    pullExpansion: sidebarScroll.detailExpansion
                    Layout.topMargin: sidebarScroll.gapFor(5, 1)

                    Layout.fillWidth: true
                    title: qsTr("Available networks")
                    visible: root.networkUsable
                    supportingText: qsTr("%n network(s)", "", NetworkService.availableWifiNetworks.length)

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.initialLoading ? 116 : 0
                        visible: root.initialLoading
                        opacity: root.initialLoading ? 1 : 0
                        clip: true

                        Column {
                            anchors.centerIn: parent
                            spacing: Metrics.spacingL

                            MaterialLoadingIndicator {
                                anchors.horizontalCenter: parent.horizontalCenter
                                running: root.initialLoading
                                accessibleName: qsTr("Searching for available networks")
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: qsTr("Searching for available networks")
                                color: Appearance.colors.colOnLayer1
                                font.family: Fonts.ui
                                font.pixelSize: 12
                            }
                        }

                        Behavior on Layout.preferredHeight {
                            ElementMoveAnimation {}
                        }

                        Behavior on opacity {
                            ElementMoveAnimation {}
                        }
                    }

                    Repeater {
                        model: availablePages.items
                        WifiNetworkItem {
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true
                            Layout.topMargin: sidebarScroll.gapFor(index, 0.18)
                            wifiNetwork: modelData
                        }
                    }
                    ListPagination {
                        id: availablePages
                        model: NetworkService.availableWifiNetworks
                    }

                    SettingsRow {
                        Layout.fillWidth: true
                        visible: !root.initialLoading && !root.refreshLoading
                                 && NetworkService.availableWifiNetworks.length === 0
                        iconName: "search_off"
                        title: qsTr("No available networks found")
                    }
                }

                Item {
                    Layout.topMargin: sidebarScroll.gapFor(6, 1)

                    Layout.fillWidth: true
                    Layout.preferredHeight: Appearance.spacing.small
                }
            }
        }
    }

    MaterialDialog {
        id: forgetDialog

        width: Math.min(320, root.width - 48)
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        dialogTitle: qsTr("Forget network")
        messageText: root.pendingForgetNetwork ? qsTr("This will delete the saved connection for “%1”.").arg(
                                                     root.forgetTargetLabel(root.pendingForgetNetwork)) : ""

        actionsComponent: Component {
            RowLayout {
                spacing: Metrics.spacingS

                Item {
                    Layout.fillWidth: true
                }

                ActionButton {
                    text: qsTr("Cancel")
                    onClicked: {
                        forgetDialog.close();
                        root.pendingForgetNetwork = null;
                    }
                }

                ActionButton {
                    text: qsTr("Forget")
                    onClicked: {
                        const target = root.pendingForgetNetwork;
                        forgetDialog.close();
                        root.pendingForgetNetwork = null;
                        if (target) {
                            if (target.uuid && target.nativeSettings)
                                NetworkService.forgetProfile(target);
                            else
                                NetworkService.forgetNetwork(target);
                        }
                    }
                }
            }
        }
    }

    headerTools: RowLayout {
        spacing: Appearance.spacing.xSmall

        IconButton {
            enabled: root.networkUsable && !root.refreshLoading
            iconName: "refresh"
            iconSize: 21
            iconColor: Appearance.colors.colOnLayer2
            accessibleName: qsTr("Refresh network list")
            hoverStateLayerColor: Appearance.colors.colLayer2Hover
            pressedStateLayerColor: Appearance.colors.colLayer2Active
            onClicked: root.requestRefresh()
        }

        StyledSwitch {
            scale: 0.8
            checked: NetworkService.wifiEnabled
            enabled: NetworkService.available && NetworkService.wifiAvailable
                     && NetworkService.wifiHardwareEnabled && !NetworkService.busy
            Accessible.name: qsTr("Wi-Fi switch")
            onToggled: NetworkService.setWifiEnabled(checked)
        }
    }

    component SavedWifiProfileItem: Rectangle {
        id: profileRoot

        required property var profile
        readonly property bool targetBusy: NetworkService.connectTargetUuid.length > 0
                                           && NetworkService.connectTargetUuid === String(profile.uuid || "")

        implicitHeight: 64
        radius: Appearance.rounding.normal
        color: "transparent"

        SettingsRow {
            anchors.fill: parent
            iconName: profile.strength > 75 ? "signal_wifi_4_bar" : profile.strength > 50
                                              ? "network_wifi_3_bar" : profile.strength > 25
                                                ? "network_wifi_2_bar" : "signal_wifi_0_bar"
            title: profile.name || profile.ssid
            supportingText: root.savedProfileDetails(profile)
            interactive: !NetworkService.busy
            onClicked: NetworkService.connectProfile(profileRoot.profile)

            trailing: RowLayout {
                spacing: Appearance.spacing.xSmall

                MaterialSymbol {
                    visible: profileRoot.targetBusy
                    text: "progress_activity"
                    iconSize: 19
                    color: Appearance.colors.colPrimary

                    RotationAnimation on rotation {
                        from: 0
                        to: 360
                        duration: 850
                        loops: Animation.Infinite
                        running: profileRoot.targetBusy
                    }
                }

                IconButton {
                    controlSize: 36
                    enabled: !NetworkService.busy
                    iconName: "more_vert"
                    iconSize: 19
                    iconColor: Appearance.colors.colOnLayer2
                    accessibleName: qsTr("Network action")
                    hoverStateLayerColor: Appearance.colors.colLayer3Hover
                    pressedStateLayerColor: Appearance.colors.colLayer3Active
                    onClicked: profileMenu.open()

                    StyledMenu {
                        id: profileMenu

                        StyledMenuItem {
                            iconName: "delete"
                            destructive: true
                            text: qsTr("Forget network")
                            onTriggered: {
                                root.pendingForgetNetwork = profileRoot.profile;
                                forgetDialog.open();
                            }
                        }
                    }
                }
            }
        }
    }

    component WifiNetworkItem: Rectangle {
        id: itemRoot

        required property var wifiNetwork
        property bool showPassword: false
        readonly property bool networkActive: !!wifiNetwork.active
        readonly property bool networkSecure: !!wifiNetwork.isSecure
        readonly property bool networkKnown: !!wifiNetwork.known
        readonly property bool networkAskingPassword: !!wifiNetwork.askingPassword
        readonly property bool targetBusy: NetworkService.wifiConnectTarget
                                           && NetworkService.wifiConnectTarget.ssid === wifiNetwork.ssid
        readonly property real promptHeight: networkAskingPassword ? passwordContent.implicitHeight
                                                                     + Appearance.spacing.medium : 0

        function submitPassword() {
            const password = passwordField.text;
            if (password.length === 0)
                return;

            passwordField.text = "";
            passwordField.focus = false;
            showPassword = false;
            NetworkService.changePassword(wifiNetwork, password);
        }

        implicitHeight: 64 + promptHeight
        height: implicitHeight
        radius: Appearance.rounding.normal
        clip: true
        color: networkActive || networkAskingPassword ? Appearance.colors.colLayer2 : "transparent"
        onNetworkAskingPasswordChanged: {
            if (!networkAskingPassword) {
                passwordField.text = "";
                passwordField.focus = false;
                showPassword = false;
            }
        }

        SettingsRow {
            height: 64
            iconName: wifiNetwork.strength > 75 ? "signal_wifi_4_bar" : wifiNetwork.strength > 50
                                                  ? "network_wifi_3_bar" : wifiNetwork.strength > 25
                                                    ? "network_wifi_2_bar" : "signal_wifi_0_bar"
            title: wifiNetwork.ssid
            supportingText: networkActive ? qsTr("Connected · ") + wifiNetwork.strength + "%" : (networkKnown
                                                                                                 ? qsTr("Saved · ") :
                                                                                                   "") + (networkSecure
                                                                                                          ? wifiNetwork.security :
                                                                                                            qsTr("Open network"))
                                            + " · " + wifiNetwork.strength + "%"
            interactive: !NetworkService.busy && !networkAskingPassword
            highlighted: networkActive
            onClicked: NetworkService.connectToWifiNetwork(itemRoot.wifiNetwork)

            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
            }

            trailing: RowLayout {
                spacing: Appearance.spacing.xSmall

                MaterialSymbol {
                    visible: itemRoot.networkSecure && !itemRoot.networkActive
                    text: "lock"
                    iconSize: 18
                    color: Appearance.colors.colOnLayer1
                }

                MaterialSymbol {
                    visible: itemRoot.targetBusy
                    text: "progress_activity"
                    iconSize: 19
                    color: Appearance.colors.colPrimary

                    RotationAnimation on rotation {
                        from: 0
                        to: 360
                        duration: 850
                        loops: Animation.Infinite
                        running: itemRoot.targetBusy
                    }
                }

                IconButton {
                    visible: itemRoot.networkKnown
                    controlSize: 36
                    enabled: !NetworkService.busy
                    iconName: "more_vert"
                    iconSize: 19
                    iconColor: Appearance.colors.colOnLayer2
                    accessibleName: qsTr("Network action")
                    hoverStateLayerColor: Appearance.colors.colLayer3Hover
                    pressedStateLayerColor: Appearance.colors.colLayer3Active
                    onClicked: networkMenu.open()

                    StyledMenu {
                        id: networkMenu

                        StyledMenuItem {
                            visible: itemRoot.networkActive
                            iconName: "link_off"
                            text: qsTr("Disconnect")
                            onTriggered: NetworkService.disconnectNetwork(itemRoot.wifiNetwork)
                        }

                        StyledMenuItem {
                            iconName: "delete"
                            destructive: true
                            text: qsTr("Forget network")
                            onTriggered: {
                                root.pendingForgetNetwork = itemRoot.wifiNetwork;
                                forgetDialog.open();
                            }
                        }
                    }
                }
            }
        }

        Item {
            height: itemRoot.promptHeight
            opacity: itemRoot.networkAskingPassword ? 1 : 0
            clip: true

            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                topMargin: 64
            }

            ColumnLayout {
                id: passwordContent

                spacing: Metrics.spacingL

                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    leftMargin: Appearance.spacing.medium
                    rightMargin: Appearance.spacing.medium
                    topMargin: Appearance.spacing.small
                }

                MaterialTextField {
                    id: passwordField

                    Layout.fillWidth: true
                    placeholderText: qsTr("Network password")
                    echoMode: itemRoot.showPassword ? TextInput.Normal : TextInput.Password
                    inputMethodHints: Qt.ImhSensitiveData
                    enabled: !NetworkService.busy
                    onAccepted: itemRoot.submitPassword()

                    trailingContent: Component {
                        IconButton {
                            anchors.fill: parent
                            enabled: !NetworkService.busy
                            iconName: itemRoot.showPassword ? "visibility_off" : "visibility"
                            iconSize: 20
                            iconColor: Appearance.colors.colOnLayer1
                            accessibleName: itemRoot.showPassword ? qsTr("Hide password") : qsTr(
                                                                        "Show password")
                            hoverStateLayerColor: Appearance.colors.colLayer1Hover
                            pressedStateLayerColor: Appearance.colors.colLayer1Active
                            onClicked: itemRoot.showPassword = !itemRoot.showPassword
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Metrics.spacingL

                    Item {
                        Layout.fillWidth: true
                    }

                    ActionButton {
                        text: qsTr("Cancel")
                        onClicked: NetworkService.cancelPasswordRequest(itemRoot.wifiNetwork)
                    }

                    ActionButton {
                        text: qsTr("Connect")
                        filled: true
                        onClicked: itemRoot.submitPassword()
                    }
                }
            }

            Behavior on height {
                ElementMoveAnimation {}
            }

            Behavior on opacity {
                ElementMoveAnimation {}
            }
        }

        Behavior on height {
            ElementMoveAnimation {}
        }

        Behavior on color {
            ColorAnimation {
                duration: Appearance.animation.expressiveFastEffects.duration
            }
        }
    }
}
