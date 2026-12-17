#include "modem_backend.h"

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusError>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusPendingCall>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QDBusVariant>
#include <QRegularExpression>
#include <QTimer>
#include <mutex>

namespace {

constexpr auto kNmService = "org.freedesktop.NetworkManager";
constexpr auto kNmRootPath = "/org/freedesktop/NetworkManager";
constexpr auto kNmSettingsPath = "/org/freedesktop/NetworkManager/Settings";
constexpr auto kNmSettingsIface = "org.freedesktop.NetworkManager.Settings";
constexpr auto kNmConnectionIface = "org.freedesktop.NetworkManager.Settings.Connection";
constexpr auto kNmDeviceIface = "org.freedesktop.NetworkManager.Device";
constexpr auto kNmDeviceModemIface = "org.freedesktop.NetworkManager.Device.Modem";
constexpr auto kNmActiveConnIface = "org.freedesktop.NetworkManager.Connection.Active";

constexpr auto kMmService = "org.freedesktop.ModemManager1";
constexpr auto kMmRootPath = "/org/freedesktop/ModemManager1";
constexpr auto kMmModemIface = "org.freedesktop.ModemManager1.Modem";
constexpr auto kMmModem3gppIface = "org.freedesktop.ModemManager1.Modem.Modem3gpp";
constexpr auto kMmSimIface = "org.freedesktop.ModemManager1.Sim";

constexpr auto kDbusPropsIface = "org.freedesktop.DBus.Properties";
constexpr auto kDbusObjectManagerIface = "org.freedesktop.DBus.ObjectManager";
constexpr uint kNmDeviceTypeModem = 8;

void registerModemDbusTypes()
{
    static std::once_flag once;
    std::call_once(once, []() {
        qDBusRegisterMetaType<NmSettingsMap>();
        qDBusRegisterMetaType<MmManagedObjectsMap>();
    });
}

QString mapDbusErrorCode(const QDBusError &error, const QString &fallback)
{
    const QString name = error.name();
    if (name.endsWith(QStringLiteral(".IncorrectPassword")))
        return QStringLiteral("incorrect-pin");
    if (name.endsWith(QStringLiteral(".SimPin")))
        return QStringLiteral("sim-pin-required");
    if (name.endsWith(QStringLiteral(".SimPuk")))
        return QStringLiteral("sim-puk-required");
    if (name.endsWith(QStringLiteral(".NotAuthorized")) || error.type() == QDBusError::AccessDenied)
        return QStringLiteral("not-authorized");
    return fallback;
}

bool validPinDigits(const QString &pin)
{
    static const QRegularExpression re(QStringLiteral("^\\d{4,8}$"));
    return re.match(pin).hasMatch();
}

bool validPukDigits(const QString &puk)
{
    static const QRegularExpression re(QStringLiteral("^\\d{8}$"));
    return re.match(puk).hasMatch();
}

} // namespace

ModemPathRelay::ModemPathRelay(QString objectPath, QObject *parent)
    : QObject(parent), m_objectPath(std::move(objectPath))
{}

void ModemPathRelay::onPropertiesChanged(const QString &interfaceName, const QVariantMap &changedProperties,
                                         const QStringList &invalidatedProperties)
{
    Q_UNUSED(invalidatedProperties)
    emit propertiesChanged(m_objectPath, interfaceName, changedProperties);
}

void ModemPathRelay::onUpdated() { emit updated(m_objectPath); }

ModemBackend::ModemBackend(QObject *parent) : QObject(parent)
{
    registerModemDbusTypes();
    QTimer::singleShot(0, this, &ModemBackend::initBus);
}

ModemBackend::~ModemBackend() = default;

bool ModemBackend::available() const { return !m_derived.modems.isEmpty(); }
bool ModemBackend::serviceAvailable() const { return m_nmServicePresent || m_mmServicePresent; }
bool ModemBackend::wwanEnabled() const { return m_wwanEnabled; }
bool ModemBackend::wwanHardwareEnabled() const { return m_wwanHardwareEnabled; }
bool ModemBackend::busy() const { return m_busy; }
QString ModemBackend::pendingOperation() const { return m_pendingOperation; }
QString ModemBackend::lastErrorCode() const { return m_lastErrorCode; }
QString ModemBackend::lastErrorDetail() const { return m_lastErrorDetail; }
QVariantList ModemBackend::modems() const { return m_derived.modems; }
QVariantList ModemBackend::profiles() const { return m_derived.profiles; }
bool ModemBackend::isPrimaryConnection() const { return m_derived.isPrimaryConnection; }

void ModemBackend::clearRelayMap(QMap<QString, ModemPathRelay *> &map)
{
    for (ModemPathRelay *relay : std::as_const(map)) {
        if (relay)
            relay->deleteLater();
    }
    map.clear();
}

void ModemBackend::clearError()
{
    if (m_lastErrorCode.isEmpty() && m_lastErrorDetail.isEmpty())
        return;
    m_lastErrorCode.clear();
    m_lastErrorDetail.clear();
    emit changed();
}

void ModemBackend::beginOperation(const QString &operation)
{
    m_busy = true;
    m_pendingOperation = operation;
    m_lastErrorCode.clear();
    m_lastErrorDetail.clear();
    emit changed();
}

void ModemBackend::finishOperation(const QString &operation, bool success, const QString &errorCode,
                                   const QString &errorDetail)
{
    m_busy = false;
    m_pendingOperation.clear();
    if (success) {
        m_lastErrorCode.clear();
        m_lastErrorDetail.clear();
    } else {
        m_lastErrorCode = errorCode;
        m_lastErrorDetail = errorDetail;
    }
    emit changed();
    emit operationFinished(operation, success, m_lastErrorCode, m_lastErrorDetail);
}

void ModemBackend::initBus()
{
    QDBusConnection bus = QDBusConnection::systemBus();
    if (!bus.isConnected())
        return;

    m_busAvailable = true;

    m_serviceWatcher = new QDBusServiceWatcher(this);
    m_serviceWatcher->setConnection(bus);
    m_serviceWatcher->setWatchMode(QDBusServiceWatcher::WatchForRegistration |
                                   QDBusServiceWatcher::WatchForUnregistration);
    m_serviceWatcher->addWatchedService(QString::fromLatin1(kNmService));
    m_serviceWatcher->addWatchedService(QString::fromLatin1(kMmService));
    connect(m_serviceWatcher, &QDBusServiceWatcher::serviceRegistered, this,
            &ModemBackend::onServiceRegistered);
    connect(m_serviceWatcher, &QDBusServiceWatcher::serviceUnregistered, this,
            &ModemBackend::onServiceUnregistered);

    bus.connect(QString::fromLatin1(kNmService), QString::fromLatin1(kNmRootPath),
                QString::fromLatin1(kDbusPropsIface), QStringLiteral("PropertiesChanged"), this,
                SLOT(onNmRootPropertiesChanged(QString, QVariantMap, QStringList)));
    bus.connect(QString::fromLatin1(kNmService), QString::fromLatin1(kNmRootPath),
                QString::fromLatin1(kNmService), QStringLiteral("DeviceAdded"), this,
                SLOT(onNmDeviceAdded(QDBusObjectPath)));
    bus.connect(QString::fromLatin1(kNmService), QString::fromLatin1(kNmRootPath),
                QString::fromLatin1(kNmService), QStringLiteral("DeviceRemoved"), this,
                SLOT(onNmDeviceRemoved(QDBusObjectPath)));
    bus.connect(QString::fromLatin1(kNmService), QString::fromLatin1(kNmSettingsPath),
                QString::fromLatin1(kNmSettingsIface), QStringLiteral("NewConnection"), this,
                SLOT(onNmConnectionAdded(QDBusObjectPath)));
    bus.connect(QString::fromLatin1(kNmService), QString::fromLatin1(kNmSettingsPath),
                QString::fromLatin1(kNmSettingsIface), QStringLiteral("ConnectionRemoved"), this,
                SLOT(onNmConnectionRemoved(QDBusObjectPath)));
    bus.connect(QString::fromLatin1(kMmService), QString::fromLatin1(kMmRootPath),
                QString::fromLatin1(kDbusObjectManagerIface), QStringLiteral("InterfacesAdded"), this,
                SLOT(onMmInterfacesAdded(QDBusObjectPath, NmSettingsMap)));
    bus.connect(QString::fromLatin1(kMmService), QString::fromLatin1(kMmRootPath),
                QString::fromLatin1(kDbusObjectManagerIface), QStringLiteral("InterfacesRemoved"), this,
                SLOT(onMmInterfacesRemoved(QDBusObjectPath, QStringList)));

    if (auto *iface = bus.interface()) {
        m_nmServicePresent = iface->isServiceRegistered(QString::fromLatin1(kNmService));
        m_mmServicePresent = iface->isServiceRegistered(QString::fromLatin1(kMmService));
    }

    if (m_nmServicePresent)
        refreshNetworkManager();
    if (m_mmServicePresent)
        refreshModemManager();
}

void ModemBackend::onServiceRegistered(const QString &serviceName)
{
    if (serviceName == QLatin1String(kNmService)) {
        m_nmServicePresent = true;
        refreshNetworkManager();
    } else if (serviceName == QLatin1String(kMmService)) {
        m_mmServicePresent = true;
        refreshModemManager();
    }
    emit changed();
}

void ModemBackend::onServiceUnregistered(const QString &serviceName)
{
    if (serviceName == QLatin1String(kNmService)) {
        m_nmServicePresent = false;
        m_wwanEnabled = false;
        m_wwanHardwareEnabled = false;
        m_input.nmModemDevices.clear();
        m_input.nmGsmConnections.clear();
        m_input.activeConnectionUuids.clear();
        m_input.primaryConnectionPath.clear();
        m_input.primaryConnectionType.clear();
        m_allNmConnections.clear();
        clearRelayMap(m_nmDeviceRelays);
        clearRelayMap(m_nmConnectionRelays);
        clearRelayMap(m_nmActiveConnRelays);
    } else if (serviceName == QLatin1String(kMmService)) {
        m_mmServicePresent = false;
        m_mmFetched = false;
        m_input.mmModems.clear();
        m_input.mmSims.clear();
        clearRelayMap(m_mmRelays);
    }
    recomputeAndNotify();
}

void ModemBackend::refreshNetworkManager()
{
    if (!m_busAvailable || !m_nmServicePresent)
        return;

    fetchNmRootProperties();
    fetchNmDevices();
    fetchNmConnections();
}

void ModemBackend::fetchNmRootProperties()
{
    QDBusMessage call =
        QDBusMessage::createMethodCall(QString::fromLatin1(kNmService), QString::fromLatin1(kNmRootPath),
                                       QString::fromLatin1(kDbusPropsIface), QStringLiteral("GetAll"));
    call << QString::fromLatin1(kNmService);
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        QDBusPendingReply<QVariantMap> reply(*w);
        if (reply.isError())
            return;
        const QVariantMap props = reply.value();
        m_wwanEnabled = ModemState::unwrapVariant(props.value(QStringLiteral("WwanEnabled"))).toBool();
        m_wwanHardwareEnabled =
            ModemState::unwrapVariant(props.value(QStringLiteral("WwanHardwareEnabled"))).toBool();
        m_input.primaryConnectionPath =
            ModemState::parseObjectPath(props.value(QStringLiteral("PrimaryConnection")));
        m_input.primaryConnectionType =
            ModemState::unwrapVariant(props.value(QStringLiteral("PrimaryConnectionType"))).toString();
        recomputeAndNotify();
    });
}

void ModemBackend::onNmRootPropertiesChanged(const QString &interfaceName,
                                             const QVariantMap &changedProperties,
                                             const QStringList &invalidatedProperties)
{
    Q_UNUSED(invalidatedProperties)
    if (interfaceName != QLatin1String(kNmService))
        return;

    bool dirty = false;
    if (changedProperties.contains(QStringLiteral("WwanEnabled"))) {
        m_wwanEnabled =
            ModemState::unwrapVariant(changedProperties.value(QStringLiteral("WwanEnabled"))).toBool();
        dirty = true;
    }
    if (changedProperties.contains(QStringLiteral("WwanHardwareEnabled"))) {
        m_wwanHardwareEnabled =
            ModemState::unwrapVariant(changedProperties.value(QStringLiteral("WwanHardwareEnabled")))
                .toBool();
        dirty = true;
    }
    if (changedProperties.contains(QStringLiteral("PrimaryConnection"))) {
        m_input.primaryConnectionPath =
            ModemState::parseObjectPath(changedProperties.value(QStringLiteral("PrimaryConnection")));
        dirty = true;
    }
    if (changedProperties.contains(QStringLiteral("PrimaryConnectionType"))) {
        m_input.primaryConnectionType =
            ModemState::unwrapVariant(changedProperties.value(QStringLiteral("PrimaryConnectionType")))
                .toString();
        dirty = true;
    }
    if (dirty)
        recomputeAndNotify();
}

void ModemBackend::fetchNmDevices()
{
    QDBusMessage call =
        QDBusMessage::createMethodCall(QString::fromLatin1(kNmService), QString::fromLatin1(kNmRootPath),
                                       QString::fromLatin1(kNmService), QStringLiteral("GetDevices"));
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        QDBusPendingReply<QList<QDBusObjectPath>> reply(*w);
        if (reply.isError())
            return;
        for (const QDBusObjectPath &obj : reply.value())
            fetchNmDevice(obj.path());
    });
}

void ModemBackend::onNmDeviceAdded(const QDBusObjectPath &devicePath) { fetchNmDevice(devicePath.path()); }

void ModemBackend::onNmDeviceRemoved(const QDBusObjectPath &devicePath)
{
    const QString path = devicePath.path();
    const bool hadDevice = m_input.nmModemDevices.remove(path) > 0;
    if (ModemPathRelay *relay = m_nmDeviceRelays.take(path)) {
        QDBusConnection::systemBus().disconnect(QString::fromLatin1(kNmService), path,
                                                QString::fromLatin1(kDbusPropsIface),
                                                QStringLiteral("PropertiesChanged"), relay,
                                                SLOT(onPropertiesChanged(QString, QVariantMap, QStringList)));
        relay->deleteLater();
    }
    if (hadDevice)
        recomputeAndNotify();
}

void ModemBackend::fetchNmDevice(const QString &devicePath)
{
    if (devicePath.isEmpty() || devicePath == QLatin1String("/"))
        return;

    QDBusMessage call =
        QDBusMessage::createMethodCall(QString::fromLatin1(kNmService), devicePath,
                                       QString::fromLatin1(kDbusPropsIface), QStringLiteral("GetAll"));
    call << QString::fromLatin1(kNmDeviceIface);
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this,
            [this, devicePath](QDBusPendingCallWatcher *w) {
                w->deleteLater();
                QDBusPendingReply<QVariantMap> reply(*w);
                if (reply.isError())
                    return;

                const QVariantMap props = reply.value();
                if (ModemState::unwrapVariant(props.value(QStringLiteral("DeviceType"))).toUInt() !=
                    kNmDeviceTypeModem)
                    return;

                QVariantMap merged = m_input.nmModemDevices.value(devicePath);
                for (auto it = props.cbegin(); it != props.cend(); ++it)
                    merged.insert(it.key(), it.value());
                m_input.nmModemDevices.insert(devicePath, merged);

                subscribeNmDevice(devicePath);
                fetchNmDeviceModemProps(devicePath);

                const QString activeConn =
                    ModemState::parseObjectPath(props.value(QStringLiteral("ActiveConnection")));
                if (!activeConn.isEmpty())
                    fetchActiveConnectionUuid(activeConn);

                if (!m_mmFetched) {
                    m_mmServicePresent = true;
                    refreshModemManager();
                }

                recomputeAndNotify();
            });
}

void ModemBackend::fetchNmDeviceModemProps(const QString &devicePath)
{
    QDBusMessage call =
        QDBusMessage::createMethodCall(QString::fromLatin1(kNmService), devicePath,
                                       QString::fromLatin1(kDbusPropsIface), QStringLiteral("GetAll"));
    call << QString::fromLatin1(kNmDeviceModemIface);
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this,
            [this, devicePath](QDBusPendingCallWatcher *w) {
                w->deleteLater();
                QDBusPendingReply<QVariantMap> reply(*w);
                if (reply.isError() || !m_input.nmModemDevices.contains(devicePath))
                    return;

                QVariantMap merged = m_input.nmModemDevices.value(devicePath);
                const QVariantMap props = reply.value();
                for (auto it = props.cbegin(); it != props.cend(); ++it)
                    merged.insert(it.key(), it.value());
                m_input.nmModemDevices.insert(devicePath, merged);
                recomputeAndNotify();
            });
}

void ModemBackend::subscribeNmDevice(const QString &devicePath)
{
    if (m_nmDeviceRelays.contains(devicePath))
        return;
    auto *relay = new ModemPathRelay(devicePath, this);
    m_nmDeviceRelays.insert(devicePath, relay);
    connect(relay, &ModemPathRelay::propertiesChanged, this, &ModemBackend::handleNmDevicePropertiesChanged);
    QDBusConnection::systemBus().connect(QString::fromLatin1(kNmService), devicePath,
                                         QString::fromLatin1(kDbusPropsIface),
                                         QStringLiteral("PropertiesChanged"), relay,
                                         SLOT(onPropertiesChanged(QString, QVariantMap, QStringList)));
}

void ModemBackend::handleNmDevicePropertiesChanged(const QString &devicePath, const QString &interfaceName,
                                                   const QVariantMap &changedProperties)
{
    if (interfaceName != QLatin1String(kNmDeviceIface) && interfaceName != QLatin1String(kNmDeviceModemIface))
        return;
    if (!m_input.nmModemDevices.contains(devicePath))
        return;

    QVariantMap merged = m_input.nmModemDevices.value(devicePath);
    for (auto it = changedProperties.cbegin(); it != changedProperties.cend(); ++it)
        merged.insert(it.key(), it.value());
    m_input.nmModemDevices.insert(devicePath, merged);

    if (changedProperties.contains(QStringLiteral("ActiveConnection"))) {
        const QString activeConn =
            ModemState::parseObjectPath(changedProperties.value(QStringLiteral("ActiveConnection")));
        if (!activeConn.isEmpty())
            fetchActiveConnectionUuid(activeConn);
    }
    recomputeAndNotify();
}

void ModemBackend::fetchActiveConnectionUuid(const QString &activeConnPath)
{
    if (activeConnPath.isEmpty() || activeConnPath == QLatin1String("/"))
        return;

    subscribeActiveConnection(activeConnPath);

    QDBusMessage call =
        QDBusMessage::createMethodCall(QString::fromLatin1(kNmService), activeConnPath,
                                       QString::fromLatin1(kDbusPropsIface), QStringLiteral("Get"));
    call << QString::fromLatin1(kNmActiveConnIface) << QStringLiteral("Uuid");
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this,
            [this, activeConnPath](QDBusPendingCallWatcher *w) {
                w->deleteLater();
                QDBusPendingReply<QDBusVariant> reply(*w);
                if (reply.isError())
                    return;
                const QString uuid = reply.value().variant().toString();
                if (!uuid.isEmpty()) {
                    m_input.activeConnectionUuids.insert(activeConnPath, uuid);
                    recomputeAndNotify();
                }
            });
}

void ModemBackend::subscribeActiveConnection(const QString &activeConnPath)
{
    if (m_nmActiveConnRelays.contains(activeConnPath))
        return;
    auto *relay = new ModemPathRelay(activeConnPath, this);
    m_nmActiveConnRelays.insert(activeConnPath, relay);
    connect(relay, &ModemPathRelay::propertiesChanged, this,
            &ModemBackend::handleNmActiveConnectionPropertiesChanged);
    QDBusConnection::systemBus().connect(QString::fromLatin1(kNmService), activeConnPath,
                                         QString::fromLatin1(kDbusPropsIface),
                                         QStringLiteral("PropertiesChanged"), relay,
                                         SLOT(onPropertiesChanged(QString, QVariantMap, QStringList)));
}

void ModemBackend::handleNmActiveConnectionPropertiesChanged(const QString &activeConnPath,
                                                             const QString &interfaceName,
                                                             const QVariantMap &changedProperties)
{
    if (interfaceName != QLatin1String(kNmActiveConnIface))
        return;
    if (!changedProperties.contains(QStringLiteral("Uuid")))
        return;

    const QString uuid =
        ModemState::unwrapVariant(changedProperties.value(QStringLiteral("Uuid"))).toString();
    if (!uuid.isEmpty()) {
        m_input.activeConnectionUuids.insert(activeConnPath, uuid);
        recomputeAndNotify();
    }
}

void ModemBackend::fetchNmConnections()
{
    QDBusMessage call = QDBusMessage::createMethodCall(
        QString::fromLatin1(kNmService), QString::fromLatin1(kNmSettingsPath),
        QString::fromLatin1(kNmSettingsIface), QStringLiteral("ListConnections"));
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        QDBusPendingReply<QList<QDBusObjectPath>> reply(*w);
        if (reply.isError())
            return;
        for (const QDBusObjectPath &path : reply.value())
            fetchNmConnectionSettings(path.path());
    });
}

void ModemBackend::onNmConnectionAdded(const QDBusObjectPath &connectionPath)
{
    fetchNmConnectionSettings(connectionPath.path());
}

void ModemBackend::onNmConnectionRemoved(const QDBusObjectPath &connectionPath)
{
    const QString path = connectionPath.path();
    m_allNmConnections.remove(path);
    const bool hadGsm = m_input.nmGsmConnections.remove(path) > 0;
    if (ModemPathRelay *relay = m_nmConnectionRelays.take(path)) {
        QDBusConnection::systemBus().disconnect(QString::fromLatin1(kNmService), path,
                                                QString::fromLatin1(kNmConnectionIface),
                                                QStringLiteral("Updated"), relay, SLOT(onUpdated()));
        relay->deleteLater();
    }
    if (hadGsm)
        recomputeAndNotify();
}

void ModemBackend::subscribeNmConnection(const QString &connectionPath)
{
    if (m_nmConnectionRelays.contains(connectionPath))
        return;
    auto *relay = new ModemPathRelay(connectionPath, this);
    m_nmConnectionRelays.insert(connectionPath, relay);
    connect(relay, &ModemPathRelay::updated, this, &ModemBackend::fetchNmConnectionSettings);
    QDBusConnection::systemBus().connect(QString::fromLatin1(kNmService), connectionPath,
                                         QString::fromLatin1(kNmConnectionIface), QStringLiteral("Updated"),
                                         relay, SLOT(onUpdated()));
}

void ModemBackend::fetchNmConnectionSettings(const QString &connectionPath)
{
    if (connectionPath.isEmpty() || connectionPath == QLatin1String("/"))
        return;

    QDBusMessage call = QDBusMessage::createMethodCall(QString::fromLatin1(kNmService), connectionPath,
                                                       QString::fromLatin1(kNmConnectionIface),
                                                       QStringLiteral("GetSettings"));
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this,
            [this, connectionPath](QDBusPendingCallWatcher *w) {
                w->deleteLater();
                QDBusPendingReply<NmSettingsMap> reply(*w);
                if (reply.isError())
                    return;

                const NmSettingsMap settings = reply.value();
                m_allNmConnections.insert(connectionPath, settings);
                const QString type =
                    ModemState::unwrapVariant(
                        settings.value(QStringLiteral("connection")).value(QStringLiteral("type")))
                        .toString();
                if (type == QLatin1String("gsm") || type == QLatin1String("cdma")) {
                    m_input.nmGsmConnections.insert(connectionPath, settings);
                    subscribeNmConnection(connectionPath);
                    recomputeAndNotify();
                } else if (m_input.nmGsmConnections.remove(connectionPath) > 0) {
                    recomputeAndNotify();
                }
            });
}

void ModemBackend::refreshModemManager()
{
    if (!m_busAvailable)
        return;
    m_mmFetched = true;

    QDBusMessage call = QDBusMessage::createMethodCall(
        QString::fromLatin1(kMmService), QString::fromLatin1(kMmRootPath),
        QString::fromLatin1(kDbusObjectManagerIface), QStringLiteral("GetManagedObjects"));
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        QDBusPendingReply<MmManagedObjectsMap> reply(*w);
        if (reply.isError())
            return;

        m_input.mmModems.clear();
        m_input.mmSims.clear();

        const MmManagedObjectsMap objects = reply.value();
        for (auto it = objects.cbegin(); it != objects.cend(); ++it)
            applyMmInterfaces(it.key().path(), it.value());
        recomputeAndNotify();
    });
}

void ModemBackend::applyMmInterfaces(const QString &path, const NmSettingsMap &interfaces)
{
    bool handled = false;
    if (interfaces.contains(QString::fromLatin1(kMmModemIface)) ||
        interfaces.contains(QString::fromLatin1(kMmModem3gppIface))) {
        QVariantMap merged = m_input.mmModems.value(path);
        const QVariantMap modemProps = interfaces.value(QString::fromLatin1(kMmModemIface));
        for (auto it = modemProps.cbegin(); it != modemProps.cend(); ++it)
            merged.insert(it.key(), it.value());
        const QVariantMap tgppProps = interfaces.value(QString::fromLatin1(kMmModem3gppIface));
        for (auto it = tgppProps.cbegin(); it != tgppProps.cend(); ++it)
            merged.insert(it.key(), it.value());
        m_input.mmModems.insert(path, merged);
        handled = true;
    }
    if (interfaces.contains(QString::fromLatin1(kMmSimIface))) {
        QVariantMap merged = m_input.mmSims.value(path);
        const QVariantMap simProps = interfaces.value(QString::fromLatin1(kMmSimIface));
        for (auto it = simProps.cbegin(); it != simProps.cend(); ++it)
            merged.insert(it.key(), it.value());
        m_input.mmSims.insert(path, merged);
        handled = true;
    }
    if (handled)
        ensureMmSubscriptionsForPath(path);

    if (m_input.mmModems.contains(path)) {
        const QString simPath =
            ModemState::parseObjectPath(m_input.mmModems.value(path).value(QStringLiteral("Sim")));
        if (!simPath.isEmpty())
            fetchMmSimProps(simPath);
    }
}

void ModemBackend::fetchMmSimProps(const QString &simPath)
{
    if (simPath.isEmpty() || simPath == QLatin1String("/"))
        return;

    ensureMmSubscriptionsForPath(simPath);

    QDBusMessage call =
        QDBusMessage::createMethodCall(QString::fromLatin1(kMmService), simPath,
                                       QString::fromLatin1(kDbusPropsIface), QStringLiteral("GetAll"));
    call << QString::fromLatin1(kMmSimIface);
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, simPath](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        QDBusPendingReply<QVariantMap> reply(*w);
        if (reply.isError())
            return;

        QVariantMap merged = m_input.mmSims.value(simPath);
        const QVariantMap props = reply.value();
        for (auto it = props.cbegin(); it != props.cend(); ++it)
            merged.insert(it.key(), it.value());
        m_input.mmSims.insert(simPath, merged);
        recomputeAndNotify();
    });
}

void ModemBackend::ensureMmSubscriptionsForPath(const QString &path)
{
    if (m_mmRelays.contains(path))
        return;
    auto *relay = new ModemPathRelay(path, this);
    m_mmRelays.insert(path, relay);
    connect(relay, &ModemPathRelay::propertiesChanged, this, &ModemBackend::handleMmPropertiesChanged);
    QDBusConnection::systemBus().connect(QString::fromLatin1(kMmService), path,
                                         QString::fromLatin1(kDbusPropsIface),
                                         QStringLiteral("PropertiesChanged"), relay,
                                         SLOT(onPropertiesChanged(QString, QVariantMap, QStringList)));
}

void ModemBackend::onMmInterfacesAdded(const QDBusObjectPath &objectPath, const NmSettingsMap &interfaces)
{
    applyMmInterfaces(objectPath.path(), interfaces);
    recomputeAndNotify();
}

void ModemBackend::onMmInterfacesRemoved(const QDBusObjectPath &objectPath, const QStringList &interfaces)
{
    const QString path = objectPath.path();
    bool removed = false;
    if (interfaces.contains(QString::fromLatin1(kMmModemIface))) {
        m_input.mmModems.remove(path);
        removed = true;
    }
    if (interfaces.contains(QString::fromLatin1(kMmSimIface))) {
        m_input.mmSims.remove(path);
        removed = true;
    }
    if (!m_input.mmModems.contains(path) && !m_input.mmSims.contains(path)) {
        if (ModemPathRelay *relay = m_mmRelays.take(path)) {
            QDBusConnection::systemBus().disconnect(
                QString::fromLatin1(kMmService), path, QString::fromLatin1(kDbusPropsIface),
                QStringLiteral("PropertiesChanged"), relay,
                SLOT(onPropertiesChanged(QString, QVariantMap, QStringList)));
            relay->deleteLater();
        }
    }
    if (removed)
        recomputeAndNotify();
}

void ModemBackend::handleMmPropertiesChanged(const QString &path, const QString &interfaceName,
                                             const QVariantMap &changedProperties)
{
    bool dirty = false;

    if (interfaceName == QLatin1String(kMmModemIface) || interfaceName == QLatin1String(kMmModem3gppIface)) {
        QVariantMap merged = m_input.mmModems.value(path);
        for (auto it = changedProperties.cbegin(); it != changedProperties.cend(); ++it)
            merged.insert(it.key(), it.value());
        m_input.mmModems.insert(path, merged);
        if (changedProperties.contains(QStringLiteral("Sim"))) {
            const QString simPath =
                ModemState::parseObjectPath(changedProperties.value(QStringLiteral("Sim")));
            if (!simPath.isEmpty())
                fetchMmSimProps(simPath);
        }
        dirty = true;
    } else if (interfaceName == QLatin1String(kMmSimIface)) {
        QVariantMap merged = m_input.mmSims.value(path);
        for (auto it = changedProperties.cbegin(); it != changedProperties.cend(); ++it)
            merged.insert(it.key(), it.value());
        m_input.mmSims.insert(path, merged);
        dirty = true;
    }

    if (dirty)
        recomputeAndNotify();
}

void ModemBackend::recomputeAndNotify()
{
    m_derived = ModemState::deriveSnapshot(m_input);
    emit changed();
}

QString ModemBackend::findSimPathForModem(const QString &modemPath) const
{
    for (const QVariant &entry : m_derived.modems) {
        const QVariantMap map = entry.toMap();
        if (modemPath.isEmpty() || map.value(QStringLiteral("path")).toString() == modemPath)
            return map.value(QStringLiteral("simPath")).toString();
    }
    return QString();
}

QString ModemBackend::findNmDevicePathForModem(const QString &modemPath) const
{
    for (const QVariant &entry : m_derived.modems) {
        const QVariantMap map = entry.toMap();
        if (modemPath.isEmpty() || map.value(QStringLiteral("path")).toString() == modemPath ||
            map.value(QStringLiteral("nmDevicePath")).toString() == modemPath)
            return map.value(QStringLiteral("nmDevicePath")).toString();
    }
    return QString();
}

QString ModemBackend::findConnectionPathForUuid(const QString &uuid) const
{
    if (uuid.isEmpty())
        return QString();
    for (const QVariant &entry : m_derived.profiles) {
        const QVariantMap map = entry.toMap();
        if (map.value(QStringLiteral("uuid")).toString() == uuid)
            return map.value(QStringLiteral("path")).toString();
    }
    return QString();
}

QString ModemBackend::chooseProfilePathForModem(const QVariantMap &modem, const QString &requestedUuid) const
{
    if (!requestedUuid.isEmpty())
        return findConnectionPathForUuid(requestedUuid);

    const QString deviceName = modem.value(QStringLiteral("deviceName")).toString();
    for (const QVariant &entry : m_derived.profiles) {
        const QVariantMap map = entry.toMap();
        const QString iface = map.value(QStringLiteral("interfaceName")).toString();
        if (!iface.isEmpty() && iface == deviceName)
            return map.value(QStringLiteral("path")).toString();
    }
    for (const QVariant &entry : m_derived.profiles) {
        const QVariantMap map = entry.toMap();
        if (map.value(QStringLiteral("interfaceName")).toString().isEmpty())
            return map.value(QStringLiteral("path")).toString();
    }
    if (!m_derived.profiles.isEmpty())
        return m_derived.profiles.first().toMap().value(QStringLiteral("path")).toString();
    return QString();
}

bool ModemBackend::setWwanEnabled(bool enabled)
{
    if (!m_busAvailable || !m_nmServicePresent || m_busy)
        return false;

    const QString op = QStringLiteral("wwan-toggle");
    beginOperation(op);

    QDBusMessage call =
        QDBusMessage::createMethodCall(QString::fromLatin1(kNmService), QString::fromLatin1(kNmRootPath),
                                       QString::fromLatin1(kDbusPropsIface), QStringLiteral("Set"));
    call << QString::fromLatin1(kNmService) << QStringLiteral("WwanEnabled")
         << QVariant::fromValue(QDBusVariant(enabled));
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this,
            [this, op, enabled](QDBusPendingCallWatcher *w) {
                w->deleteLater();
                QDBusPendingReply<> reply(*w);
                if (reply.isError()) {
                    finishOperation(op, false,
                                    mapDbusErrorCode(reply.error(), QStringLiteral("wwan-toggle-failed")),
                                    reply.error().message());
                    return;
                }
                m_wwanEnabled = enabled;
                finishOperation(op, true);
            });
    return true;
}

bool ModemBackend::connectCellular(const QString &modemPath, const QString &profileUuid)
{
    if (!m_busAvailable || !m_nmServicePresent || m_busy)
        return false;

    const QString op = QStringLiteral("connect");
    QVariantMap targetModem;
    for (const QVariant &entry : m_derived.modems) {
        const QVariantMap map = entry.toMap();
        if (modemPath.isEmpty() || map.value(QStringLiteral("path")).toString() == modemPath ||
            map.value(QStringLiteral("nmDevicePath")).toString() == modemPath) {
            targetModem = map;
            break;
        }
    }

    const QString nmDevicePath = targetModem.value(QStringLiteral("nmDevicePath")).toString();
    if (nmDevicePath.isEmpty()) {
        finishOperation(op, false, QStringLiteral("no-modem-device"));
        return false;
    }

    const QString connPath = chooseProfilePathForModem(targetModem, profileUuid);
    if (connPath.isEmpty()) {
        finishOperation(op, false, QStringLiteral("no-apn-profile"));
        return false;
    }

    beginOperation(op);
    QDBusMessage call =
        QDBusMessage::createMethodCall(QString::fromLatin1(kNmService), QString::fromLatin1(kNmRootPath),
                                       QString::fromLatin1(kNmService), QStringLiteral("ActivateConnection"));
    call << QVariant::fromValue(QDBusObjectPath(connPath))
         << QVariant::fromValue(QDBusObjectPath(nmDevicePath))
         << QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")));

    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, op](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        QDBusPendingReply<QDBusObjectPath> reply(*w);
        if (reply.isError()) {
            finishOperation(op, false, mapDbusErrorCode(reply.error(), QStringLiteral("connect-failed")),
                            reply.error().message());
            return;
        }
        finishOperation(op, true);
    });
    return true;
}

bool ModemBackend::disconnectCellular(const QString &modemPath)
{
    if (!m_busAvailable || !m_nmServicePresent || m_busy)
        return false;

    const QString op = QStringLiteral("disconnect");
    const QString nmDevicePath = findNmDevicePathForModem(modemPath);
    if (nmDevicePath.isEmpty()) {
        finishOperation(op, false, QStringLiteral("no-modem-device"));
        return false;
    }

    beginOperation(op);
    QDBusMessage call =
        QDBusMessage::createMethodCall(QString::fromLatin1(kNmService), nmDevicePath,
                                       QString::fromLatin1(kNmDeviceIface), QStringLiteral("Disconnect"));
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, op](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        QDBusPendingReply<> reply(*w);
        if (reply.isError()) {
            finishOperation(op, false, mapDbusErrorCode(reply.error(), QStringLiteral("disconnect-failed")),
                            reply.error().message());
            return;
        }
        finishOperation(op, true);
    });
    return true;
}

bool ModemBackend::saveApnProfile(const QVariantMap &spec)
{
    if (!m_busAvailable || !m_nmServicePresent || m_busy)
        return false;

    const QString op = QStringLiteral("save-apn");
    const QString uuid = spec.value(QStringLiteral("uuid")).toString().trimmed();
    const QString existingConnPath = findConnectionPathForUuid(uuid);

    if (existingConnPath.isEmpty()) {
        NmSettingsMap outSettings;
        QString errorCode;
        if (!ModemState::buildGsmConnectionSettings(spec, NmSettingsMap{}, QVariantMap{}, outSettings,
                                                    errorCode)) {
            finishOperation(op, false, errorCode);
            return false;
        }

        beginOperation(op);
        performSaveApn(spec, QString(), NmSettingsMap{}, QVariantMap{});
        return true;
    }

    const NmSettingsMap existingSettings = m_input.nmGsmConnections.value(existingConnPath);
    NmSettingsMap probeSettings;
    QString errorCode;
    if (!ModemState::buildGsmConnectionSettings(spec, existingSettings, QVariantMap{}, probeSettings,
                                                errorCode)) {
        finishOperation(op, false, errorCode);
        return false;
    }

    beginOperation(op);

    const bool clearPassword = spec.value(QStringLiteral("clearPassword")).toBool();
    const QString newPassword = spec.value(QStringLiteral("password")).toString();
    bool hasExistingPassword = false;
    for (const QVariant &entry : m_derived.profiles) {
        const QVariantMap map = entry.toMap();
        if (map.value(QStringLiteral("uuid")).toString() == uuid) {
            hasExistingPassword = map.value(QStringLiteral("hasPassword")).toBool();
            break;
        }
    }

    if (!clearPassword && newPassword.isEmpty() && hasExistingPassword) {
        QDBusMessage secretsCall = QDBusMessage::createMethodCall(
            QString::fromLatin1(kNmService), existingConnPath, QString::fromLatin1(kNmConnectionIface),
            QStringLiteral("GetSecrets"));
        secretsCall << QStringLiteral("gsm");
        auto *watcher =
            new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(secretsCall), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this,
                [this, spec, existingConnPath, existingSettings](QDBusPendingCallWatcher *w) {
                    w->deleteLater();
                    QVariantMap secretsMap;
                    QDBusPendingReply<NmSettingsMap> reply(*w);
                    if (!reply.isError()) {
                        const NmSettingsMap rawSecrets = reply.value();
                        if (rawSecrets.contains(QStringLiteral("gsm")))
                            secretsMap.insert(QStringLiteral("gsm"), rawSecrets.value(QStringLiteral("gsm")));
                    }
                    performSaveApn(spec, existingConnPath, existingSettings, secretsMap);
                });
        return true;
    }

    performSaveApn(spec, existingConnPath, existingSettings, QVariantMap{});
    return true;
}

void ModemBackend::performSaveApn(const QVariantMap &spec, const QString &existingConnPath,
                                  const NmSettingsMap &existingSettings, const QVariantMap &existingSecrets)
{
    const QString op = QStringLiteral("save-apn");
    NmSettingsMap outSettings;
    QString errorCode;
    if (!ModemState::buildGsmConnectionSettings(spec, existingSettings, existingSecrets, outSettings,
                                                errorCode)) {
        finishOperation(op, false, errorCode);
        return;
    }

    if (existingConnPath.isEmpty()) {
        const bool connectNow = spec.value(QStringLiteral("connectNow")).toBool();
        const QString nmDevicePath =
            connectNow ? findNmDevicePathForModem(spec.value(QStringLiteral("modemPath")).toString())
                       : QString();
        if (connectNow && !nmDevicePath.isEmpty()) {
            QDBusMessage call = QDBusMessage::createMethodCall(
                QString::fromLatin1(kNmService), QString::fromLatin1(kNmRootPath),
                QString::fromLatin1(kNmService), QStringLiteral("AddAndActivateConnection"));
            call << QVariant::fromValue(outSettings) << QVariant::fromValue(QDBusObjectPath(nmDevicePath))
                 << QVariant::fromValue(QDBusObjectPath(QStringLiteral("/")));
            auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
            connect(
                watcher, &QDBusPendingCallWatcher::finished, this, [this, op](QDBusPendingCallWatcher *w) {
                    w->deleteLater();
                    QDBusPendingReply<QDBusObjectPath, QDBusObjectPath> reply(*w);
                    if (reply.isError()) {
                        finishOperation(op, false,
                                        mapDbusErrorCode(reply.error(), QStringLiteral("save-apn-failed")),
                                        reply.error().message());
                        return;
                    }
                    fetchNmConnectionSettings(reply.argumentAt<0>().path());
                    finishOperation(op, true);
                });
            return;
        }

        QDBusMessage call = QDBusMessage::createMethodCall(
            QString::fromLatin1(kNmService), QString::fromLatin1(kNmSettingsPath),
            QString::fromLatin1(kNmSettingsIface), QStringLiteral("AddConnection"));
        call << QVariant::fromValue(outSettings);
        auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, op](QDBusPendingCallWatcher *w) {
            w->deleteLater();
            QDBusPendingReply<QDBusObjectPath> reply(*w);
            if (reply.isError()) {
                finishOperation(op, false, mapDbusErrorCode(reply.error(), QStringLiteral("save-apn-failed")),
                                reply.error().message());
                return;
            }
            fetchNmConnectionSettings(reply.value().path());
            finishOperation(op, true);
        });
        return;
    }

    QDBusMessage call =
        QDBusMessage::createMethodCall(QString::fromLatin1(kNmService), existingConnPath,
                                       QString::fromLatin1(kNmConnectionIface), QStringLiteral("Update"));
    call << QVariant::fromValue(outSettings);
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this,
            [this, op, existingConnPath](QDBusPendingCallWatcher *w) {
                w->deleteLater();
                QDBusPendingReply<> reply(*w);
                if (reply.isError()) {
                    finishOperation(op, false,
                                    mapDbusErrorCode(reply.error(), QStringLiteral("save-apn-failed")),
                                    reply.error().message());
                    return;
                }
                fetchNmConnectionSettings(existingConnPath);
                finishOperation(op, true);
            });
}

bool ModemBackend::deleteApnProfile(const QString &uuid)
{
    if (!m_busAvailable || !m_nmServicePresent || m_busy)
        return false;

    const QString op = QStringLiteral("delete-apn");
    const QString connPath = findConnectionPathForUuid(uuid);
    if (connPath.isEmpty()) {
        finishOperation(op, false, QStringLiteral("profile-not-found"));
        return false;
    }

    beginOperation(op);
    QDBusMessage call =
        QDBusMessage::createMethodCall(QString::fromLatin1(kNmService), connPath,
                                       QString::fromLatin1(kNmConnectionIface), QStringLiteral("Delete"));
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this,
            [this, op, connPath](QDBusPendingCallWatcher *w) {
                w->deleteLater();
                QDBusPendingReply<> reply(*w);
                if (reply.isError()) {
                    finishOperation(op, false,
                                    mapDbusErrorCode(reply.error(), QStringLiteral("delete-apn-failed")),
                                    reply.error().message());
                    return;
                }
                m_input.nmGsmConnections.remove(connPath);
                m_allNmConnections.remove(connPath);
                recomputeAndNotify();
                finishOperation(op, true);
            });
    return true;
}

bool ModemBackend::unlockSimPin(const QString &modemPath, const QString &pin)
{
    if (!m_busAvailable || m_busy)
        return false;

    const QString op = QStringLiteral("unlock-sim");
    const QString trimmedPin = pin.trimmed();
    if (!validPinDigits(trimmedPin)) {
        finishOperation(op, false, QStringLiteral("invalid-pin"));
        return false;
    }

    const QString simPath = findSimPathForModem(modemPath);
    if (simPath.isEmpty()) {
        finishOperation(op, false, QStringLiteral("no-sim"));
        return false;
    }

    beginOperation(op);
    QDBusMessage call =
        QDBusMessage::createMethodCall(QString::fromLatin1(kMmService), simPath,
                                       QString::fromLatin1(kMmSimIface), QStringLiteral("SendPin"));
    call << trimmedPin;
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, op](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        QDBusPendingReply<> reply(*w);
        if (reply.isError()) {
            finishOperation(op, false, mapDbusErrorCode(reply.error(), QStringLiteral("unlock-failed")),
                            reply.error().message());
            return;
        }
        finishOperation(op, true);
    });
    return true;
}

bool ModemBackend::unlockSimPuk(const QString &modemPath, const QString &puk, const QString &newPin)
{
    if (!m_busAvailable || m_busy)
        return false;

    const QString op = QStringLiteral("unlock-sim");
    const QString trimmedPuk = puk.trimmed();
    const QString trimmedPin = newPin.trimmed();
    if (!validPukDigits(trimmedPuk)) {
        finishOperation(op, false, QStringLiteral("invalid-puk"));
        return false;
    }
    if (!validPinDigits(trimmedPin)) {
        finishOperation(op, false, QStringLiteral("invalid-pin"));
        return false;
    }

    const QString simPath = findSimPathForModem(modemPath);
    if (simPath.isEmpty()) {
        finishOperation(op, false, QStringLiteral("no-sim"));
        return false;
    }

    beginOperation(op);
    QDBusMessage call =
        QDBusMessage::createMethodCall(QString::fromLatin1(kMmService), simPath,
                                       QString::fromLatin1(kMmSimIface), QStringLiteral("SendPuk"));
    call << trimmedPuk << trimmedPin;
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, op](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        QDBusPendingReply<> reply(*w);
        if (reply.isError()) {
            finishOperation(op, false, mapDbusErrorCode(reply.error(), QStringLiteral("unlock-failed")),
                            reply.error().message());
            return;
        }
        finishOperation(op, true);
    });
    return true;
}
