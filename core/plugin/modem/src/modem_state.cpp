#include "modem_state.h"

#include <QDBusArgument>
#include <QDBusVariant>
#include <QUuid>
#include <algorithm>

namespace ModemState {

QVariant unwrapVariant(const QVariant &value)
{
    if (value.userType() == qMetaTypeId<QDBusVariant>())
        return value.value<QDBusVariant>().variant();
    return value;
}

QString parseObjectPath(const QVariant &value)
{
    const QVariant unwrapped = unwrapVariant(value);
    QString path;
    if (unwrapped.userType() == qMetaTypeId<QDBusObjectPath>())
        path = unwrapped.value<QDBusObjectPath>().path();
    else
        path = unwrapped.toString().trimmed();

    if (path == QStringLiteral("/"))
        return QString();
    return path;
}

int parseSignalQuality(const QVariant &value)
{
    const QVariant unwrapped = unwrapVariant(value);
    int quality = 0;

    if (unwrapped.userType() == qMetaTypeId<QDBusArgument>()) {
        const QDBusArgument arg = unwrapped.value<QDBusArgument>();
        if (arg.currentType() == QDBusArgument::StructureType) {
            uint rawQuality = 0;
            bool recent = false;
            arg.beginStructure();
            if (!arg.atEnd())
                arg >> rawQuality;
            if (!arg.atEnd())
                arg >> recent;
            arg.endStructure();
            Q_UNUSED(recent)
            quality = static_cast<int>(rawQuality);
        }
    } else if (unwrapped.metaType().id() == QMetaType::QVariantList) {
        const QVariantList list = unwrapped.toList();
        if (!list.isEmpty())
            quality = list.first().toInt();
    } else {
        quality = unwrapped.toInt();
    }

    return std::clamp(quality, 0, 100);
}

void parseUnlockRetries(const QVariant &value, int &pinRetries, int &pukRetries)
{
    pinRetries = -1;
    pukRetries = -1;

    constexpr uint kMmModemLockSimPin = 2;
    constexpr uint kMmModemLockSimPuk = 4;

    const QVariant unwrapped = unwrapVariant(value);
    if (unwrapped.userType() == qMetaTypeId<QDBusArgument>()) {
        const QDBusArgument arg = unwrapped.value<QDBusArgument>();
        if (arg.currentType() == QDBusArgument::MapType) {
            arg.beginMap();
            while (!arg.atEnd()) {
                uint lockType = 0;
                uint retries = 0;
                arg.beginMapEntry();
                arg >> lockType >> retries;
                arg.endMapEntry();
                if (lockType == kMmModemLockSimPin)
                    pinRetries = static_cast<int>(retries);
                else if (lockType == kMmModemLockSimPuk)
                    pukRetries = static_cast<int>(retries);
            }
            arg.endMap();
        }
        return;
    }

    if (unwrapped.metaType().id() == QMetaType::QVariantMap) {
        const QVariantMap map = unwrapped.toMap();
        const QString pinKey = QString::number(kMmModemLockSimPin);
        const QString pukKey = QString::number(kMmModemLockSimPuk);
        if (map.contains(pinKey))
            pinRetries = map.value(pinKey).toInt();
        if (map.contains(pukKey))
            pukRetries = map.value(pukKey).toInt();
    }
}

QString accessTechnologyLabel(uint mask)
{
    if (mask & (1u << 15)) // MM_MODEM_ACCESS_TECHNOLOGY_5GNR
        return QStringLiteral("5G");
    if (mask & ((1u << 14) | (1u << 16) | (1u << 17))) // LTE / LTE_CAT_M / LTE_NB_IOT
        return QStringLiteral("4G");
    if (mask & ((1u << 5) | (1u << 6) | (1u << 7) | (1u << 8) | (1u << 9) | (1u << 11) | (1u << 12) |
                (1u << 13))) // UMTS..HSPA+, EVDO*
        return QStringLiteral("3G");
    if (mask & ((1u << 1) | (1u << 2) | (1u << 3) | (1u << 4) | (1u << 10))) // GSM..EDGE, 1XRTT
        return QStringLiteral("2G");
    return QString();
}

QString modemStateName(int state)
{
    switch (state) {
    case -1:
        return QStringLiteral("failed");
    case 0:
        return QStringLiteral("unknown");
    case 1:
        return QStringLiteral("initializing");
    case 2:
        return QStringLiteral("locked");
    case 3:
        return QStringLiteral("disabled");
    case 4:
        return QStringLiteral("disabling");
    case 5:
        return QStringLiteral("enabling");
    case 6:
        return QStringLiteral("enabled");
    case 7:
        return QStringLiteral("searching");
    case 8:
        return QStringLiteral("registered");
    case 9:
        return QStringLiteral("disconnecting");
    case 10:
        return QStringLiteral("connecting");
    case 11:
        return QStringLiteral("connected");
    default:
        return QStringLiteral("unknown");
    }
}

QString failedReasonName(uint reason)
{
    switch (reason) {
    case 0:
        return QString();
    case 1:
        return QStringLiteral("unknown");
    case 2:
        return QStringLiteral("sim-missing");
    case 3:
        return QStringLiteral("sim-error");
    case 4:
        return QStringLiteral("unknown-capabilities");
    case 5:
        return QStringLiteral("esim-without-profiles");
    default:
        return QStringLiteral("unknown");
    }
}

QString unlockRequiredName(uint lock)
{
    switch (lock) {
    case 0: // MM_MODEM_LOCK_UNKNOWN
    case 1: // MM_MODEM_LOCK_NONE
    case 3: // MM_MODEM_LOCK_SIM_PIN2 (FDN only; does not block data connection)
    case 5: // MM_MODEM_LOCK_SIM_PUK2 (FDN only; does not block data connection)
        return QString();
    case 2: // MM_MODEM_LOCK_SIM_PIN
        return QStringLiteral("sim-pin");
    case 4: // MM_MODEM_LOCK_SIM_PUK
        return QStringLiteral("sim-puk");
    default:
        return QStringLiteral("facility-lock");
    }
}

namespace {

bool isRegistered3gppState(uint regState)
{
    // HOME=1, ROAMING=5, SMS_ONLY_HOME=6, SMS_ONLY_ROAMING=7, CSFB_NOT_PREFERRED_HOME=9, ROAMING=10
    return regState == 1 || regState == 5 || regState == 6 || regState == 7 || regState == 9 ||
           regState == 10;
}

bool isRoaming3gppState(uint regState) { return regState == 5 || regState == 7 || regState == 10; }

bool hasControlChar(const QString &value)
{
    for (const QChar ch : value) {
        if (ch.unicode() < 0x20 || ch.unicode() == 0x7f)
            return true;
    }
    return false;
}

} // namespace

DerivedSnapshot deriveSnapshot(const SnapshotInput &input)
{
    DerivedSnapshot snapshot;

    // 1. Collect all NM active connection UUIDs attached to modem devices so profiles can mark active state.
    QMap<QString, QString> activeUuidByNmDevice;
    QMap<QString, bool> activeUuidConnectedOrConnecting;
    for (auto it = input.nmModemDevices.cbegin(); it != input.nmModemDevices.cend(); ++it) {
        const QVariantMap &nmProps = it.value();
        const QString activeConnPath = parseObjectPath(nmProps.value(QStringLiteral("ActiveConnection")));
        const QString uuid = input.activeConnectionUuids.value(activeConnPath);
        if (!uuid.isEmpty()) {
            activeUuidByNmDevice.insert(it.key(), uuid);
            const uint nmState = unwrapVariant(nmProps.value(QStringLiteral("State"))).toUInt();
            if (nmState >= 40 && nmState <= 100)
                activeUuidConnectedOrConnecting.insert(uuid, true);
        }
    }

    // 2. Build normalized APN profiles from NM gsm/cdma connections.
    QMap<QString, QVariantMap> profilesByUuid;
    for (auto it = input.nmGsmConnections.cbegin(); it != input.nmGsmConnections.cend(); ++it) {
        const NmSettingsMap &settings = it.value();
        const QVariantMap conn = settings.value(QStringLiteral("connection"));
        const QString connType = unwrapVariant(conn.value(QStringLiteral("type"))).toString();
        if (connType != QStringLiteral("gsm") && connType != QStringLiteral("cdma"))
            continue;

        const QVariantMap section = settings.value(connType);
        const QString uuid = unwrapVariant(conn.value(QStringLiteral("uuid"))).toString();
        if (uuid.isEmpty())
            continue;

        const QString name = unwrapVariant(conn.value(QStringLiteral("id"))).toString();
        const QString apn = unwrapVariant(section.value(QStringLiteral("apn"))).toString();
        const QString username = unwrapVariant(section.value(QStringLiteral("username"))).toString();
        const bool hasPassword =
            !unwrapVariant(section.value(QStringLiteral("password"))).toString().isEmpty() ||
            (section.contains(QStringLiteral("password-flags")) &&
             unwrapVariant(section.value(QStringLiteral("password-flags"))).toUInt() == 0);
        const bool autoconnect = conn.contains(QStringLiteral("autoconnect"))
                                     ? unwrapVariant(conn.value(QStringLiteral("autoconnect"))).toBool()
                                     : true;
        const bool homeOnly = unwrapVariant(section.value(QStringLiteral("home-only"))).toBool();
        const QString interfaceName = unwrapVariant(conn.value(QStringLiteral("interface-name"))).toString();
        const bool active = activeUuidConnectedOrConnecting.value(uuid, false);

        QVariantMap profile{
            {QStringLiteral("uuid"), uuid},
            {QStringLiteral("path"), it.key()},
            {QStringLiteral("name"), name.isEmpty() ? apn : name},
            {QStringLiteral("apn"), apn},
            {QStringLiteral("username"), username},
            {QStringLiteral("hasPassword"), hasPassword},
            {QStringLiteral("autoconnect"), autoconnect},
            {QStringLiteral("roamingAllowed"), !homeOnly},
            {QStringLiteral("interfaceName"), interfaceName},
            {QStringLiteral("active"), active},
        };
        snapshot.profiles.append(profile);
        profilesByUuid.insert(uuid, profile);
    }

    std::sort(snapshot.profiles.begin(), snapshot.profiles.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap mapA = a.toMap();
        const QVariantMap mapB = b.toMap();
        const bool activeA = mapA.value(QStringLiteral("active")).toBool();
        const bool activeB = mapB.value(QStringLiteral("active")).toBool();
        if (activeA != activeB)
            return activeA;
        return mapA.value(QStringLiteral("name"))
                   .toString()
                   .compare(mapB.value(QStringLiteral("name")).toString(), Qt::CaseInsensitive) < 0;
    });

    // 3. Index NM modem devices by Udi and Interface for pairing with ModemManager objects.
    QMap<QString, QString> nmByUdi;
    QMap<QString, QString> nmByInterface;
    for (auto it = input.nmModemDevices.cbegin(); it != input.nmModemDevices.cend(); ++it) {
        const QString udi = parseObjectPath(it.value().value(QStringLiteral("Udi")));
        const QString iface = unwrapVariant(it.value().value(QStringLiteral("Interface"))).toString();
        if (!udi.isEmpty())
            nmByUdi.insert(udi, it.key());
        if (!iface.isEmpty())
            nmByInterface.insert(iface, it.key());
    }

    QMap<QString, bool> pairedNmDevices;

    auto buildModemEntry = [&](const QString &mmPath, const QVariantMap &mmProps, const QString &nmPath,
                               const QVariantMap &nmProps) {
        const QString primaryPort = unwrapVariant(mmProps.value(QStringLiteral("PrimaryPort"))).toString();
        const QString nmIface = unwrapVariant(nmProps.value(QStringLiteral("Interface"))).toString();
        const QString deviceName = !nmIface.isEmpty() ? nmIface : primaryPort;
        const QString nmIpIface = unwrapVariant(nmProps.value(QStringLiteral("IpInterface"))).toString();
        const QString ipInterface = !nmIpIface.isEmpty() ? nmIpIface : deviceName;

        const QString simPath = parseObjectPath(mmProps.value(QStringLiteral("Sim")));
        const QVariantMap simProps = !simPath.isEmpty() ? input.mmSims.value(simPath) : QVariantMap{};

        const bool hasMmState = mmProps.contains(QStringLiteral("State"));
        const int mmState = hasMmState ? unwrapVariant(mmProps.value(QStringLiteral("State"))).toInt() : 0;
        const QString state = modemStateName(mmState);
        const uint failedReasonCode =
            unwrapVariant(mmProps.value(QStringLiteral("StateFailedReason"))).toUInt();
        const QString failedReason = failedReasonName(failedReasonCode);
        const uint unlockCode = unwrapVariant(mmProps.value(QStringLiteral("UnlockRequired"))).toUInt();
        const QString unlockRequired = unlockRequiredName(unlockCode);

        int pinRetries = -1;
        int pukRetries = -1;
        parseUnlockRetries(mmProps.value(QStringLiteral("UnlockRetries")), pinRetries, pukRetries);

        const bool simPresent = failedReason != QStringLiteral("sim-missing") && !simPath.isEmpty();
        const bool simMissing = failedReason == QStringLiteral("sim-missing") ||
                                (!simPresent && hasMmState && state != QStringLiteral("initializing") &&
                                 state != QStringLiteral("unknown"));

        const uint regState = unwrapVariant(mmProps.value(QStringLiteral("RegistrationState"))).toUInt();
        const bool registered = mmState >= 8 || isRegistered3gppState(regState);
        const bool roaming = isRoaming3gppState(regState);
        const bool searching = mmState == 7 || regState == 2;

        QString operatorName =
            unwrapVariant(mmProps.value(QStringLiteral("OperatorName"))).toString().trimmed();
        if (operatorName.isEmpty())
            operatorName = unwrapVariant(simProps.value(QStringLiteral("OperatorName"))).toString().trimmed();
        if (operatorName.isEmpty())
            operatorName = unwrapVariant(mmProps.value(QStringLiteral("OperatorCode"))).toString().trimmed();

        QString operatorCode =
            unwrapVariant(mmProps.value(QStringLiteral("OperatorCode"))).toString().trimmed();
        if (operatorCode.isEmpty())
            operatorCode =
                unwrapVariant(simProps.value(QStringLiteral("OperatorIdentifier"))).toString().trimmed();

        QString imei = unwrapVariant(mmProps.value(QStringLiteral("Imei"))).toString().trimmed();
        if (imei.isEmpty())
            imei = unwrapVariant(mmProps.value(QStringLiteral("EquipmentIdentifier"))).toString().trimmed();

        const uint accessMask = unwrapVariant(mmProps.value(QStringLiteral("AccessTechnologies"))).toUInt();
        const QString accessTechnology = accessTechnologyLabel(accessMask);
        const int signalStrength = parseSignalQuality(mmProps.value(QStringLiteral("SignalQuality")));

        const bool hasNmDevice = !nmPath.isEmpty();
        const uint nmState = hasNmDevice ? unwrapVariant(nmProps.value(QStringLiteral("State"))).toUInt() : 0;
        const bool connected = hasNmDevice ? (nmState == 100) : (mmState == 11);
        const bool connecting =
            (hasNmDevice && nmState >= 40 && nmState <= 90) || mmState == 10 || mmState == 5;
        const bool disconnecting = (hasNmDevice && nmState == 110) || mmState == 9 || mmState == 4;

        const QString activeProfileUuid = activeUuidByNmDevice.value(nmPath);
        const QVariantMap activeProfile =
            !activeProfileUuid.isEmpty() ? profilesByUuid.value(activeProfileUuid) : QVariantMap{};
        const QString activeProfileName = activeProfile.value(QStringLiteral("name")).toString();
        QString activeApn = activeProfile.value(QStringLiteral("apn")).toString();
        if (activeApn.isEmpty())
            activeApn = unwrapVariant(nmProps.value(QStringLiteral("Apn"))).toString().trimmed();

        QString manufacturer = unwrapVariant(mmProps.value(QStringLiteral("Manufacturer"))).toString();
        QString model = unwrapVariant(mmProps.value(QStringLiteral("Model"))).toString();

        return QVariantMap{
            {QStringLiteral("path"), !mmPath.isEmpty() ? mmPath : nmPath},
            {QStringLiteral("nmDevicePath"), nmPath},
            {QStringLiteral("deviceName"), deviceName},
            {QStringLiteral("ipInterface"), ipInterface},
            {QStringLiteral("manufacturer"), manufacturer},
            {QStringLiteral("model"), model},
            {QStringLiteral("imei"), imei},
            {QStringLiteral("state"), state},
            {QStringLiteral("failedReason"), failedReason},
            {QStringLiteral("simPath"), simPath},
            {QStringLiteral("simPresent"), simPresent},
            {QStringLiteral("simMissing"), simMissing},
            {QStringLiteral("unlockRequired"), unlockRequired},
            {QStringLiteral("pinRetries"), pinRetries},
            {QStringLiteral("pukRetries"), pukRetries},
            {QStringLiteral("registered"), registered},
            {QStringLiteral("roaming"), roaming},
            {QStringLiteral("searching"), searching},
            {QStringLiteral("operatorName"), operatorName},
            {QStringLiteral("operatorCode"), operatorCode},
            {QStringLiteral("accessTechnology"), accessTechnology},
            {QStringLiteral("signalStrength"), signalStrength},
            {QStringLiteral("connected"), connected},
            {QStringLiteral("connecting"), connecting},
            {QStringLiteral("disconnecting"), disconnecting},
            {QStringLiteral("activeProfileUuid"), activeProfileUuid},
            {QStringLiteral("activeProfileName"), activeProfileName},
            {QStringLiteral("activeApn"), activeApn},
        };
    };

    for (auto it = input.mmModems.cbegin(); it != input.mmModems.cend(); ++it) {
        const QString &mmPath = it.key();
        const QVariantMap &mmProps = it.value();
        QString nmPath = nmByUdi.value(mmPath);
        if (nmPath.isEmpty()) {
            const QString primaryPort =
                unwrapVariant(mmProps.value(QStringLiteral("PrimaryPort"))).toString();
            if (!primaryPort.isEmpty())
                nmPath = nmByInterface.value(primaryPort);
        }
        if (!nmPath.isEmpty())
            pairedNmDevices.insert(nmPath, true);
        snapshot.modems.append(buildModemEntry(mmPath, mmProps, nmPath, input.nmModemDevices.value(nmPath)));
    }

    // Include any NM WWAN device not currently paired with an MM object (e.g., MM restarting).
    for (auto it = input.nmModemDevices.cbegin(); it != input.nmModemDevices.cend(); ++it) {
        if (pairedNmDevices.contains(it.key()))
            continue;
        const QString udi = parseObjectPath(it.value().value(QStringLiteral("Udi")));
        snapshot.modems.append(buildModemEntry(udi, QVariantMap{}, it.key(), it.value()));
    }

    std::sort(snapshot.modems.begin(), snapshot.modems.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap mapA = a.toMap();
        const QVariantMap mapB = b.toMap();
        const QString devA = mapA.value(QStringLiteral("deviceName")).toString();
        const QString devB = mapB.value(QStringLiteral("deviceName")).toString();
        if (devA != devB)
            return devA < devB;
        return mapA.value(QStringLiteral("path")).toString() < mapB.value(QStringLiteral("path")).toString();
    });

    const QString primaryPath = parseObjectPath(input.primaryConnectionPath);
    snapshot.isPrimaryConnection = input.primaryConnectionType == QStringLiteral("gsm") ||
                                   input.primaryConnectionType == QStringLiteral("cdma");
    if (!snapshot.isPrimaryConnection && !primaryPath.isEmpty()) {
        for (const QVariantMap &nmProps : input.nmModemDevices) {
            if (parseObjectPath(nmProps.value(QStringLiteral("ActiveConnection"))) == primaryPath &&
                unwrapVariant(nmProps.value(QStringLiteral("State"))).toUInt() == 100) {
                snapshot.isPrimaryConnection = true;
                break;
            }
        }
    }

    return snapshot;
}

bool buildGsmConnectionSettings(const QVariantMap &spec, const NmSettingsMap &existingSettings,
                                const QVariantMap &existingSecrets, NmSettingsMap &outSettings,
                                QString &errorCode)
{
    const QString apn = spec.value(QStringLiteral("apn")).toString().trimmed();
    if (apn.isEmpty() || apn.size() > 100 || hasControlChar(apn)) {
        errorCode = QStringLiteral("invalid-apn");
        return false;
    }

    QString name = spec.value(QStringLiteral("name")).toString().trimmed();
    if (name.isEmpty())
        name = apn;
    if (name.size() > 128 || hasControlChar(name)) {
        errorCode = QStringLiteral("invalid-name");
        return false;
    }

    NmSettingsMap next = existingSettings;
    QVariantMap conn = next.value(QStringLiteral("connection"));
    QVariantMap gsm = next.value(QStringLiteral("gsm"));

    QString uuid = spec.value(QStringLiteral("uuid")).toString().trimmed();
    if (uuid.isEmpty())
        uuid = unwrapVariant(conn.value(QStringLiteral("uuid"))).toString().trimmed();
    if (uuid.isEmpty())
        uuid = QUuid::createUuid().toString(QUuid::WithoutBraces);

    const bool autoconnect = spec.contains(QStringLiteral("autoconnect"))
                                 ? spec.value(QStringLiteral("autoconnect")).toBool()
                                 : (conn.contains(QStringLiteral("autoconnect"))
                                        ? unwrapVariant(conn.value(QStringLiteral("autoconnect"))).toBool()
                                        : true);
    const QString interfaceName = spec.value(QStringLiteral("interfaceName")).toString().trimmed();

    conn.insert(QStringLiteral("id"), name);
    conn.insert(QStringLiteral("uuid"), uuid);
    conn.insert(QStringLiteral("type"), QStringLiteral("gsm"));
    conn.insert(QStringLiteral("autoconnect"), autoconnect);
    if (!interfaceName.isEmpty())
        conn.insert(QStringLiteral("interface-name"), interfaceName);
    else
        conn.remove(QStringLiteral("interface-name"));

    const bool roamingAllowed = spec.contains(QStringLiteral("roamingAllowed"))
                                    ? spec.value(QStringLiteral("roamingAllowed")).toBool()
                                    : !unwrapVariant(gsm.value(QStringLiteral("home-only"))).toBool();

    gsm.insert(QStringLiteral("apn"), apn);
    gsm.insert(QStringLiteral("home-only"), !roamingAllowed);

    const QString username = spec.value(QStringLiteral("username")).toString().trimmed();
    if (!username.isEmpty())
        gsm.insert(QStringLiteral("username"), username);
    else
        gsm.remove(QStringLiteral("username"));

    const bool clearPassword = spec.value(QStringLiteral("clearPassword")).toBool();
    const QString password = spec.value(QStringLiteral("password")).toString();
    if (clearPassword) {
        gsm.remove(QStringLiteral("password"));
        gsm.remove(QStringLiteral("password-flags"));
    } else if (!password.isEmpty()) {
        gsm.insert(QStringLiteral("password"), password);
        gsm.insert(QStringLiteral("password-flags"), QVariant::fromValue<quint32>(0));
    } else {
        const QVariantMap secretGsm = existingSecrets.value(QStringLiteral("gsm")).toMap();
        const QString preservedPassword =
            unwrapVariant(secretGsm.value(QStringLiteral("password"))).toString();
        if (!preservedPassword.isEmpty()) {
            gsm.insert(QStringLiteral("password"), preservedPassword);
            gsm.insert(QStringLiteral("password-flags"), QVariant::fromValue<quint32>(0));
        }
    }

    next.insert(QStringLiteral("connection"), conn);
    next.insert(QStringLiteral("gsm"), gsm);
    outSettings = next;
    errorCode.clear();
    return true;
}

} // namespace ModemState
