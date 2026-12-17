#pragma once

#include <QDBusObjectPath>
#include <QMap>
#include <QString>
#include <QVariant>
#include <QVariantList>
#include <QVariantMap>

using NmSettingsMap = QMap<QString, QVariantMap>;
using MmManagedObjectsMap = QMap<QDBusObjectPath, NmSettingsMap>;

Q_DECLARE_METATYPE(NmSettingsMap)
Q_DECLARE_METATYPE(MmManagedObjectsMap)

namespace ModemState {

QVariant unwrapVariant(const QVariant &value);
QString parseObjectPath(const QVariant &value);
int parseSignalQuality(const QVariant &value);
void parseUnlockRetries(const QVariant &value, int &pinRetries, int &pukRetries);
QString accessTechnologyLabel(uint mask);
QString modemStateName(int state);
QString failedReasonName(uint reason);
QString unlockRequiredName(uint lock);

struct SnapshotInput {
    QMap<QString, QVariantMap> mmModems;
    QMap<QString, QVariantMap> mmSims;
    QMap<QString, QVariantMap> nmModemDevices;
    QMap<QString, NmSettingsMap> nmGsmConnections;
    QMap<QString, QString> activeConnectionUuids;
    QString primaryConnectionPath;
    QString primaryConnectionType;
};

struct DerivedSnapshot {
    QVariantList modems;
    QVariantList profiles;
    bool isPrimaryConnection = false;
};

DerivedSnapshot deriveSnapshot(const SnapshotInput &input);

bool buildGsmConnectionSettings(const QVariantMap &spec, const NmSettingsMap &existingSettings,
                                const QVariantMap &existingSecrets, NmSettingsMap &outSettings,
                                QString &errorCode);

} // namespace ModemState
