#pragma once

#include "modem_state.h"

#include <QDBusObjectPath>
#include <QMap>
#include <QObject>
#include <QSet>
#include <QString>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QDBusServiceWatcher;

class ModemPathRelay : public QObject {
    Q_OBJECT

  public:
    explicit ModemPathRelay(QString objectPath, QObject *parent = nullptr);
    const QString &objectPath() const { return m_objectPath; }

  public slots:
    void onPropertiesChanged(const QString &interfaceName, const QVariantMap &changedProperties,
                             const QStringList &invalidatedProperties);
    void onUpdated();

  signals:
    void propertiesChanged(const QString &objectPath, const QString &interfaceName,
                           const QVariantMap &changedProperties);
    void updated(const QString &objectPath);

  private:
    QString m_objectPath;
};

class ModemBackend : public QObject {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(bool serviceAvailable READ serviceAvailable NOTIFY changed)
    Q_PROPERTY(bool wwanEnabled READ wwanEnabled NOTIFY changed)
    Q_PROPERTY(bool wwanHardwareEnabled READ wwanHardwareEnabled NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(QString pendingOperation READ pendingOperation NOTIFY changed)
    Q_PROPERTY(QString lastErrorCode READ lastErrorCode NOTIFY changed)
    Q_PROPERTY(QString lastErrorDetail READ lastErrorDetail NOTIFY changed)
    Q_PROPERTY(QVariantList modems READ modems NOTIFY changed)
    Q_PROPERTY(QVariantList profiles READ profiles NOTIFY changed)
    Q_PROPERTY(bool isPrimaryConnection READ isPrimaryConnection NOTIFY changed)

  public:
    explicit ModemBackend(QObject *parent = nullptr);
    ~ModemBackend() override;

    bool available() const;
    bool serviceAvailable() const;
    bool wwanEnabled() const;
    bool wwanHardwareEnabled() const;
    bool busy() const;
    QString pendingOperation() const;
    QString lastErrorCode() const;
    QString lastErrorDetail() const;
    QVariantList modems() const;
    QVariantList profiles() const;
    bool isPrimaryConnection() const;

    Q_INVOKABLE bool setWwanEnabled(bool enabled);
    Q_INVOKABLE bool connectCellular(const QString &modemPath = QString(),
                                     const QString &profileUuid = QString());
    Q_INVOKABLE bool disconnectCellular(const QString &modemPath = QString());
    Q_INVOKABLE bool saveApnProfile(const QVariantMap &spec);
    Q_INVOKABLE bool deleteApnProfile(const QString &uuid);
    Q_INVOKABLE bool unlockSimPin(const QString &modemPath, const QString &pin);
    Q_INVOKABLE bool unlockSimPuk(const QString &modemPath, const QString &puk, const QString &newPin);
    Q_INVOKABLE void clearError();

  signals:
    void changed();
    void operationFinished(const QString &operation, bool success, const QString &errorCode,
                           const QString &errorDetail);

  private slots:
    void onServiceRegistered(const QString &serviceName);
    void onServiceUnregistered(const QString &serviceName);
    void onNmRootPropertiesChanged(const QString &interfaceName, const QVariantMap &changedProperties,
                                   const QStringList &invalidatedProperties);
    void onNmDeviceAdded(const QDBusObjectPath &devicePath);
    void onNmDeviceRemoved(const QDBusObjectPath &devicePath);
    void onNmConnectionAdded(const QDBusObjectPath &connectionPath);
    void onNmConnectionRemoved(const QDBusObjectPath &connectionPath);
    void onMmInterfacesAdded(const QDBusObjectPath &objectPath, const NmSettingsMap &interfaces);
    void onMmInterfacesRemoved(const QDBusObjectPath &objectPath, const QStringList &interfaces);

  private:
    void initBus();
    void refreshNetworkManager();
    void refreshModemManager();
    void fetchNmRootProperties();
    void fetchNmDevices();
    void fetchNmDevice(const QString &devicePath);
    void fetchNmDeviceModemProps(const QString &devicePath);
    void fetchNmConnections();
    void fetchNmConnectionSettings(const QString &connectionPath);
    void fetchActiveConnectionUuid(const QString &activeConnPath);
    void fetchMmSimProps(const QString &simPath);
    void ensureMmSubscriptionsForPath(const QString &path);
    void subscribeNmDevice(const QString &devicePath);
    void subscribeNmConnection(const QString &connectionPath);
    void subscribeActiveConnection(const QString &activeConnPath);
    void applyMmInterfaces(const QString &path, const NmSettingsMap &interfaces);
    void handleNmDevicePropertiesChanged(const QString &devicePath, const QString &interfaceName,
                                         const QVariantMap &changedProperties);
    void handleNmActiveConnectionPropertiesChanged(const QString &activeConnPath,
                                                   const QString &interfaceName,
                                                   const QVariantMap &changedProperties);
    void handleMmPropertiesChanged(const QString &path, const QString &interfaceName,
                                   const QVariantMap &changedProperties);
    void clearRelayMap(QMap<QString, ModemPathRelay *> &map);
    void recomputeAndNotify();
    void beginOperation(const QString &operation);
    void finishOperation(const QString &operation, bool success, const QString &errorCode = QString(),
                         const QString &errorDetail = QString());
    QString findSimPathForModem(const QString &modemPath) const;
    QString findNmDevicePathForModem(const QString &modemPath) const;
    QString findConnectionPathForUuid(const QString &uuid) const;
    QString chooseProfilePathForModem(const QVariantMap &modem, const QString &requestedUuid) const;
    void performSaveApn(const QVariantMap &spec, const QString &existingConnPath,
                        const NmSettingsMap &existingSettings, const QVariantMap &existingSecrets);

    QDBusServiceWatcher *m_serviceWatcher = nullptr;
    bool m_busAvailable = false;
    bool m_nmServicePresent = false;
    bool m_mmServicePresent = false;
    bool m_mmFetched = false;
    bool m_wwanEnabled = false;
    bool m_wwanHardwareEnabled = false;
    bool m_busy = false;
    QString m_pendingOperation;
    QString m_lastErrorCode;
    QString m_lastErrorDetail;

    ModemState::SnapshotInput m_input;
    ModemState::DerivedSnapshot m_derived;
    QMap<QString, NmSettingsMap> m_allNmConnections;
    QMap<QString, ModemPathRelay *> m_mmRelays;
    QMap<QString, ModemPathRelay *> m_nmDeviceRelays;
    QMap<QString, ModemPathRelay *> m_nmConnectionRelays;
    QMap<QString, ModemPathRelay *> m_nmActiveConnRelays;
};
