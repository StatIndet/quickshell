#include "lyrics.h"

#include <QDir>
#include <QFile>
#include <QTemporaryFile>

namespace {
constexpr int maxManifestBytes = 64 * 1024;
QVariantMap failure(const QString &reason) { return {{"error", reason}}; }

bool validField(const QJsonValue &v)
{
    const auto s = v.toString();
    return !s.trimmed().isEmpty() && s.trimmed() == s && !s.contains(QChar::Null) && !s.contains('\n') &&
           !s.contains('\r');
}
} // namespace

QVariantMap Lyrics::readSource(const QString &path, QByteArray &bytes) const
{
    QFile file(path);
    if (!QFileInfo(path).isFile() || !file.open(QIODevice::ReadOnly))
        return failure("read");
    bytes = file.read(maxManifestBytes + 1);
    if (file.error() != QFileDevice::NoError || bytes.size() > maxManifestBytes)
        return failure("read");
    const auto doc = QJsonDocument::fromJson(bytes);
    const auto obj = doc.object();
    if (!doc.isObject() || !validField(obj["name"]) || !validField(obj["url"]))
        return failure("manifest");
    if (obj["version"].toInt() != 1)
        return failure("version");
    if (!validSourceUrl(obj["url"].toString()))
        return failure("url");

    // Only copy data fields. A file cannot enable itself or override user policy.
    const QStringList formats{"auto", "json", "plain", "lrc", "yrc", "ttml"};
    const QStringList units{"ms", "s"};
    const QStringList fields{"lyrics", "text", "translation", "words", "word", "start", "end", "offset"};
    QVariantMap settings;
    for (auto it = obj.begin(); it != obj.end(); ++it) {
        const auto key = it.key();
        if (key == "version" || key == "name")
            continue;
        if (key == "mapping") {
            if (!it.value().isObject())
                return failure("manifest");
            const auto mapping = it.value().toObject();
            for (auto field = mapping.begin(); field != mapping.end(); ++field) {
                const auto value = field.value().toString();
                if (!fields.contains(field.key()) || !validField(field.value()) ||
                    value.split('.').contains(QString()))
                    return failure("manifest");
                settings.insert(field.key() == "lyrics" ? "path" : field.key(), value);
            }
            continue;
        }
        if (!validField(it.value()) || !(key == "url" || key == "player" ||
                                         (key == "format" && formats.contains(it.value().toString())) ||
                                         (key == "unit" && units.contains(it.value().toString()))))
            return failure("manifest");
        settings.insert(key, it.value().toString());
    }
    return {{"name", obj["name"].toString()}, {"settings", settings}};
}

QUrl Lyrics::sourceDirectory()
{
    if (m_sourceDirectory.isEmpty() || !QDir().mkpath(m_sourceDirectory))
        return {};
    return QUrl::fromLocalFile(m_sourceDirectory);
}

void Lyrics::watchSources(const QString &configHome)
{
    if (!m_sourceDirectory.isEmpty() || !QDir::isAbsolutePath(configHome))
        return;
    m_sourceDirectory = QDir(configHome).filePath("lyrics/providers");
    m_sourceDebounce.setSingleShot(true);
    m_sourceDebounce.setInterval(120);
    connect(&m_sourceDebounce, &QTimer::timeout, this, &Lyrics::scanSources);
    connect(&m_sourceWatcher, &QFileSystemWatcher::fileChanged, this, [this] { m_sourceDebounce.start(); });
    connect(&m_sourceWatcher, &QFileSystemWatcher::directoryChanged, this,
            [this] { m_sourceDebounce.start(); });
    scanSources();
}

void Lyrics::scanSources()
{
    // Watch individual files for in-place edits and the directory for atomic replacements.
    const QDir dir(m_sourceDirectory);
    QStringList paths;
    QVariantList files;
    if (!sourceDirectory().isEmpty()) {
        paths << dir.absolutePath() << QFileInfo(dir.absolutePath()).absolutePath();
        for (const auto &file :
             dir.entryInfoList({"*.json"}, QDir::Files | QDir::CaseSensitive, QDir::Name)) {
            QByteArray bytes;
            auto entry = readSource(file.absoluteFilePath(), bytes);
            entry.insert("file", file.fileName());
            files.append(entry);
            paths << file.absoluteFilePath();
        }
    }
    const auto watched = m_sourceWatcher.files() + m_sourceWatcher.directories();
    for (const auto &path : watched) {
        if (!paths.removeOne(path))
            m_sourceWatcher.removePath(path);
    }
    if (!paths.isEmpty())
        m_sourceWatcher.addPaths(paths);
    if (files != m_sourceFiles) {
        m_sourceFiles = files;
        emit sourceFilesChanged();
    }
}

QVariantMap Lyrics::importSource(const QUrl &url, const QString &reserved)
{
    if (!url.isLocalFile() || !url.host().isEmpty() || !url.fileName().endsWith(".json") ||
        url.fileName().startsWith('.'))
        return failure("read");
    QByteArray bytes;
    auto entry = readSource(url.toLocalFile(), bytes);
    if (entry.contains("error"))
        return entry;
    if (sourceDirectory().isEmpty())
        return failure("write");
    const auto name = url.fileName();
    const auto destination = QDir(m_sourceDirectory).filePath(name);
    // Never overwrite a provider or reactivate a missing selected file on import.
    if (name == reserved || QFileInfo::exists(destination))
        return failure("exists");
    QTemporaryFile copy(m_sourceDirectory + "/.import-XXXXXX");
    if (!copy.open() || copy.write(bytes) != bytes.size() || !copy.flush() || !copy.rename(destination))
        return failure("write");
    copy.setAutoRemove(false);
    scanSources();
    return {{"file", name}};
}
