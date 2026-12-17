#include "modem_state.h"

#include <QDBusVariant>
#include <QtTest>

class ModemStateTest : public QObject {
    Q_OBJECT

  private slots:
    void dbusPrimitivesAndEnums()
    {
        QCOMPARE(ModemState::unwrapVariant(QVariant::fromValue(QDBusVariant(42))).toInt(), 42);
        QCOMPARE(ModemState::parseObjectPath(QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")))),
                 QString());
        QCOMPARE(ModemState::parseObjectPath(QVariant::fromValue(
                     QDBusObjectPath(QStringLiteral("/org/freedesktop/ModemManager1/Modem/3")))),
                 QStringLiteral("/org/freedesktop/ModemManager1/Modem/3"));
        QCOMPARE(ModemState::parseObjectPath(QStringLiteral(" / ")), QString());

        QCOMPARE(ModemState::parseSignalQuality(QVariantList{78, true}), 78);
        QCOMPARE(ModemState::parseSignalQuality(QVariantList{140, false}), 100);
        QCOMPARE(ModemState::parseSignalQuality(-10), 0);

        int pinRetries = 0;
        int pukRetries = 0;
        ModemState::parseUnlockRetries(QVariantMap{{QStringLiteral("2"), 2}, {QStringLiteral("4"), 9}},
                                       pinRetries, pukRetries);
        QCOMPARE(pinRetries, 2);
        QCOMPARE(pukRetries, 9);

        ModemState::parseUnlockRetries(QVariantMap{}, pinRetries, pukRetries);
        QCOMPARE(pinRetries, -1);
        QCOMPARE(pukRetries, -1);

        QCOMPARE(ModemState::accessTechnologyLabel(1u << 4), QStringLiteral("2G"));
        QCOMPARE(ModemState::accessTechnologyLabel(1u << 6), QStringLiteral("3G"));
        QCOMPARE(ModemState::accessTechnologyLabel(1u << 14), QStringLiteral("4G"));
        QCOMPARE(ModemState::accessTechnologyLabel(1u << 15), QStringLiteral("5G"));
        QCOMPARE(ModemState::accessTechnologyLabel((1u << 14) | (1u << 15)), QStringLiteral("5G"));
        QCOMPARE(ModemState::accessTechnologyLabel(0), QString());

        QCOMPARE(ModemState::modemStateName(-1), QStringLiteral("failed"));
        QCOMPARE(ModemState::modemStateName(11), QStringLiteral("connected"));
        QCOMPARE(ModemState::failedReasonName(2), QStringLiteral("sim-missing"));
        QCOMPARE(ModemState::unlockRequiredName(2), QStringLiteral("sim-pin"));
        QCOMPARE(ModemState::unlockRequiredName(3), QString());
        QCOMPARE(ModemState::unlockRequiredName(4), QStringLiteral("sim-puk"));
        QCOMPARE(ModemState::unlockRequiredName(5), QString());
    }

    void derivesNoSimLockedAndConnectedSnapshots()
    {
        // 1. Hardware present without SIM
        ModemState::SnapshotInput noSimInput;
        noSimInput.mmModems.insert(
            QStringLiteral("/org/freedesktop/ModemManager1/Modem/3"),
            QVariantMap{
                {QStringLiteral("Sim"), QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")))},
                {QStringLiteral("Manufacturer"), QStringLiteral("Example Wireless")},
                {QStringLiteral("Model"), QStringLiteral("Example LTE Modem")},
                {QStringLiteral("PrimaryPort"), QStringLiteral("cdc-wdm0")},
                {QStringLiteral("EquipmentIdentifier"), QStringLiteral("350000000000001")},
                {QStringLiteral("State"), -1},
                {QStringLiteral("StateFailedReason"), 2u},
                {QStringLiteral("UnlockRequired"), 0u},
                {QStringLiteral("AccessTechnologies"), 0u},
                {QStringLiteral("SignalQuality"), QVariantList{0u, true}},
            });
        noSimInput.nmModemDevices.insert(
            QStringLiteral("/org/freedesktop/NetworkManager/Devices/14"),
            QVariantMap{
                {QStringLiteral("Udi"), QStringLiteral("/org/freedesktop/ModemManager1/Modem/3")},
                {QStringLiteral("Interface"), QStringLiteral("cdc-wdm0")},
                {QStringLiteral("IpInterface"), QString()},
                {QStringLiteral("State"), 20u},
                {QStringLiteral("ActiveConnection"),
                 QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")))},
            });

        const auto noSim = ModemState::deriveSnapshot(noSimInput);
        QCOMPARE(noSim.modems.size(), 1);
        const QVariantMap noSimModem = noSim.modems.first().toMap();
        QCOMPARE(noSimModem.value(QStringLiteral("deviceName")).toString(), QStringLiteral("cdc-wdm0"));
        QCOMPARE(noSimModem.value(QStringLiteral("simMissing")).toBool(), true);
        QCOMPARE(noSimModem.value(QStringLiteral("simPresent")).toBool(), false);
        QCOMPARE(noSimModem.value(QStringLiteral("connected")).toBool(), false);
        QCOMPARE(noSim.isPrimaryConnection, false);

        // 2. SIM PIN locked
        ModemState::SnapshotInput lockedInput;
        lockedInput.mmModems.insert(
            QStringLiteral("/org/freedesktop/ModemManager1/Modem/1"),
            QVariantMap{
                {QStringLiteral("Sim"), QVariant::fromValue(QDBusObjectPath(
                                            QStringLiteral("/org/freedesktop/ModemManager1/SIM/1")))},
                {QStringLiteral("PrimaryPort"), QStringLiteral("cdc-wdm0")},
                {QStringLiteral("State"), 2},
                {QStringLiteral("StateFailedReason"), 0u},
                {QStringLiteral("UnlockRequired"), 2u},
                {QStringLiteral("UnlockRetries"),
                 QVariantMap{{QStringLiteral("2"), 3u}, {QStringLiteral("4"), 10u}}},
            });
        lockedInput.mmSims.insert(QStringLiteral("/org/freedesktop/ModemManager1/SIM/1"), QVariantMap{});

        const auto locked = ModemState::deriveSnapshot(lockedInput);
        const QVariantMap lockedModem = locked.modems.first().toMap();
        QCOMPARE(lockedModem.value(QStringLiteral("simMissing")).toBool(), false);
        QCOMPARE(lockedModem.value(QStringLiteral("simPresent")).toBool(), true);
        QCOMPARE(lockedModem.value(QStringLiteral("unlockRequired")).toString(), QStringLiteral("sim-pin"));
        QCOMPARE(lockedModem.value(QStringLiteral("pinRetries")).toInt(), 3);
        QCOMPARE(lockedModem.value(QStringLiteral("pukRetries")).toInt(), 10);

        // 2b. SIM reporting MM_MODEM_LOCK_SIM_PIN2 (3) while modem is in standby disabled state
        ModemState::SnapshotInput pin2Input;
        pin2Input.mmModems.insert(
            QStringLiteral("/org/freedesktop/ModemManager1/Modem/0"),
            QVariantMap{
                {QStringLiteral("Sim"), QVariant::fromValue(QDBusObjectPath(
                                            QStringLiteral("/org/freedesktop/ModemManager1/SIM/0")))},
                {QStringLiteral("PrimaryPort"), QStringLiteral("cdc-wdm0")},
                {QStringLiteral("State"), 3},
                {QStringLiteral("StateFailedReason"), 0u},
                {QStringLiteral("UnlockRequired"), 3u},
                {QStringLiteral("UnlockRetries"), QVariantMap{{QStringLiteral("3"), 3u}}},
            });
        pin2Input.mmSims.insert(
            QStringLiteral("/org/freedesktop/ModemManager1/SIM/0"),
            QVariantMap{{QStringLiteral("OperatorName"), QStringLiteral("Example Mobile")},
                        {QStringLiteral("OperatorIdentifier"), QStringLiteral("00101")}});
        pin2Input.nmModemDevices.insert(
            QStringLiteral("/org/freedesktop/NetworkManager/Devices/14"),
            QVariantMap{
                {QStringLiteral("Udi"), QStringLiteral("/org/freedesktop/ModemManager1/Modem/0")},
                {QStringLiteral("Interface"), QStringLiteral("cdc-wdm0")},
                {QStringLiteral("State"), 30u},
            });

        const auto pin2 = ModemState::deriveSnapshot(pin2Input);
        const QVariantMap pin2Modem = pin2.modems.first().toMap();
        QCOMPARE(pin2Modem.value(QStringLiteral("simPresent")).toBool(), true);
        QCOMPARE(pin2Modem.value(QStringLiteral("simMissing")).toBool(), false);
        QCOMPARE(pin2Modem.value(QStringLiteral("unlockRequired")).toString(), QString());
        QCOMPARE(pin2Modem.value(QStringLiteral("operatorName")).toString(),
                 QStringLiteral("Example Mobile"));
        QCOMPARE(pin2Modem.value(QStringLiteral("operatorCode")).toString(), QStringLiteral("00101"));

        // 3. Connected 4G roaming with SIM operator fallback and primary connection
        ModemState::SnapshotInput activeInput;
        activeInput.mmModems.insert(
            QStringLiteral("/org/freedesktop/ModemManager1/Modem/1"),
            QVariantMap{
                {QStringLiteral("Sim"), QVariant::fromValue(QDBusObjectPath(
                                            QStringLiteral("/org/freedesktop/ModemManager1/SIM/1")))},
                {QStringLiteral("Model"), QStringLiteral("Example LTE Modem")},
                {QStringLiteral("PrimaryPort"), QStringLiteral("cdc-wdm0")},
                {QStringLiteral("Imei"), QStringLiteral("350000000000001")},
                {QStringLiteral("State"), 11},
                {QStringLiteral("RegistrationState"), 5u},
                {QStringLiteral("OperatorName"), QString()},
                {QStringLiteral("OperatorCode"), QStringLiteral("00101")},
                {QStringLiteral("AccessTechnologies"), 1u << 14},
                {QStringLiteral("SignalQuality"), QVariantList{84u, true}},
            });
        activeInput.mmSims.insert(
            QStringLiteral("/org/freedesktop/ModemManager1/SIM/1"),
            QVariantMap{{QStringLiteral("OperatorName"), QStringLiteral("Example Mobile")}});
        activeInput.nmModemDevices.insert(
            QStringLiteral("/org/freedesktop/NetworkManager/Devices/14"),
            QVariantMap{
                {QStringLiteral("Udi"), QStringLiteral("/org/freedesktop/ModemManager1/Modem/1")},
                {QStringLiteral("Interface"), QStringLiteral("cdc-wdm0")},
                {QStringLiteral("IpInterface"), QStringLiteral("wwan0")},
                {QStringLiteral("State"), 100u},
                {QStringLiteral("ActiveConnection"),
                 QVariant::fromValue(
                     QDBusObjectPath(QStringLiteral("/org/freedesktop/NetworkManager/ActiveConnection/9")))},
            });
        activeInput.activeConnectionUuids.insert(
            QStringLiteral("/org/freedesktop/NetworkManager/ActiveConnection/9"),
            QStringLiteral("11111111-2222-3333-4444-555555555555"));
        activeInput.nmGsmConnections.insert(
            QStringLiteral("/org/freedesktop/NetworkManager/Settings/12"),
            NmSettingsMap{
                {QStringLiteral("connection"),
                 QVariantMap{{QStringLiteral("id"), QStringLiteral("LTE Data")},
                             {QStringLiteral("uuid"), QStringLiteral("11111111-2222-3333-4444-555555555555")},
                             {QStringLiteral("type"), QStringLiteral("gsm")},
                             {QStringLiteral("autoconnect"), true}}},
                {QStringLiteral("gsm"), QVariantMap{{QStringLiteral("apn"), QStringLiteral("internet")},
                                                    {QStringLiteral("home-only"), false}}},
            });
        activeInput.primaryConnectionPath =
            QStringLiteral("/org/freedesktop/NetworkManager/ActiveConnection/9");
        activeInput.primaryConnectionType = QStringLiteral("gsm");

        const auto active = ModemState::deriveSnapshot(activeInput);
        QCOMPARE(active.isPrimaryConnection, true);
        QCOMPARE(active.profiles.size(), 1);
        QCOMPARE(active.profiles.first().toMap().value(QStringLiteral("active")).toBool(), true);
        const QVariantMap activeModem = active.modems.first().toMap();
        QCOMPARE(activeModem.value(QStringLiteral("connected")).toBool(), true);
        QCOMPARE(activeModem.value(QStringLiteral("roaming")).toBool(), true);
        QCOMPARE(activeModem.value(QStringLiteral("accessTechnology")).toString(), QStringLiteral("4G"));
        QCOMPARE(activeModem.value(QStringLiteral("operatorName")).toString(),
                 QStringLiteral("Example Mobile"));
        QCOMPARE(activeModem.value(QStringLiteral("signalStrength")).toInt(), 84);
        QCOMPARE(activeModem.value(QStringLiteral("activeApn")).toString(), QStringLiteral("internet"));
        QCOMPARE(activeModem.value(QStringLiteral("ipInterface")).toString(), QStringLiteral("wwan0"));
    }

    void validatesAndMergesApnProfiles()
    {
        NmSettingsMap out;
        QString errorCode;

        QVERIFY(!ModemState::buildGsmConnectionSettings(
            QVariantMap{{QStringLiteral("apn"), QStringLiteral("   ")}}, NmSettingsMap{}, QVariantMap{}, out,
            errorCode));
        QCOMPARE(errorCode, QStringLiteral("invalid-apn"));

        QVERIFY(!ModemState::buildGsmConnectionSettings(
            QVariantMap{{QStringLiteral("apn"), QStringLiteral("cmnet\nbad")}}, NmSettingsMap{},
            QVariantMap{}, out, errorCode));
        QCOMPARE(errorCode, QStringLiteral("invalid-apn"));

        QVERIFY(!ModemState::buildGsmConnectionSettings(
            QVariantMap{{QStringLiteral("apn"), QString(101, QLatin1Char('a'))}}, NmSettingsMap{},
            QVariantMap{}, out, errorCode));
        QCOMPARE(errorCode, QStringLiteral("invalid-apn"));

        // New profile defaults name to APN and generates UUID
        QVERIFY(ModemState::buildGsmConnectionSettings(
            QVariantMap{{QStringLiteral("apn"), QStringLiteral("cmnet")},
                        {QStringLiteral("roamingAllowed"), false},
                        {QStringLiteral("password"), QStringLiteral("secret")}},
            NmSettingsMap{}, QVariantMap{}, out, errorCode));
        QCOMPARE(out.value(QStringLiteral("connection")).value(QStringLiteral("id")).toString(),
                 QStringLiteral("cmnet"));
        QCOMPARE(out.value(QStringLiteral("connection")).value(QStringLiteral("type")).toString(),
                 QStringLiteral("gsm"));
        QVERIFY(!out.value(QStringLiteral("connection")).value(QStringLiteral("uuid")).toString().isEmpty());
        QCOMPARE(out.value(QStringLiteral("gsm")).value(QStringLiteral("home-only")).toBool(), true);
        QCOMPARE(out.value(QStringLiteral("gsm")).value(QStringLiteral("password")).toString(),
                 QStringLiteral("secret"));

        // Edit existing profile: preserve ipv4 section and existing secret when password is empty
        NmSettingsMap existing{
            {QStringLiteral("connection"),
             QVariantMap{{QStringLiteral("id"), QStringLiteral("Old")},
                         {QStringLiteral("uuid"), QStringLiteral("aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")},
                         {QStringLiteral("type"), QStringLiteral("gsm")}}},
            {QStringLiteral("gsm"), QVariantMap{{QStringLiteral("apn"), QStringLiteral("old.apn")}}},
            {QStringLiteral("ipv4"), QVariantMap{{QStringLiteral("method"), QStringLiteral("auto")}}},
        };
        const QVariantMap secrets{
            {QStringLiteral("gsm"), QVariantMap{{QStringLiteral("password"), QStringLiteral("kept")}}}};

        NmSettingsMap updated;
        QVERIFY(ModemState::buildGsmConnectionSettings(
            QVariantMap{{QStringLiteral("uuid"), QStringLiteral("aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")},
                        {QStringLiteral("name"), QStringLiteral("Carrier")},
                        {QStringLiteral("apn"), QStringLiteral("3gnet")}},
            existing, secrets, updated, errorCode));
        QCOMPARE(updated.value(QStringLiteral("ipv4")).value(QStringLiteral("method")).toString(),
                 QStringLiteral("auto"));
        QCOMPARE(updated.value(QStringLiteral("gsm")).value(QStringLiteral("password")).toString(),
                 QStringLiteral("kept"));

        // Explicit clearPassword removes stored password
        NmSettingsMap cleared;
        QVERIFY(ModemState::buildGsmConnectionSettings(
            QVariantMap{{QStringLiteral("uuid"), QStringLiteral("aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")},
                        {QStringLiteral("apn"), QStringLiteral("3gnet")},
                        {QStringLiteral("clearPassword"), true}},
            updated, secrets, cleared, errorCode));
        QVERIFY(!cleared.value(QStringLiteral("gsm")).contains(QStringLiteral("password")));
    }
};

QTEST_GUILESS_MAIN(ModemStateTest)
#include "modem_state_test.moc"
