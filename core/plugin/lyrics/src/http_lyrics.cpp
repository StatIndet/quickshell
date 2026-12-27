#include "lyrics.h"

#include <QNetworkRequest>
#include <QRegularExpression>

namespace {
constexpr int maxBytes = 2 * 1024 * 1024;

QUrl expand(const QString &pattern, const QMap<QString, QString> &values)
{
    // Metadata must never choose the destination host or insert query delimiters.
    static const QRegularExpression authority(R"(^https?://[^/?#{}@]+)",
                                              QRegularExpression::CaseInsensitiveOption);
    const auto prefix = authority.match(pattern);
    if (!prefix.hasMatch() ||
        (prefix.capturedEnd() < pattern.size() && !QString("/?").contains(pattern.at(prefix.capturedEnd()))))
        return {};
    QString expanded = pattern;
    for (auto it = values.cbegin(); it != values.cend(); ++it)
        expanded.replace("{" + it.key() + "}", QString::fromLatin1(QUrl::toPercentEncoding(it.value())));
    if (expanded.contains('{') || expanded.contains('}'))
        return {};
    const QUrl url(expanded, QUrl::StrictMode);
    if (!url.isValid() || url.host().isEmpty() || !url.userInfo().isEmpty() || url.hasFragment())
        return {};
    return url;
}
} // namespace

QString Lyrics::playerName(const QString &identity) const
{
    QString name = identity.section(':', 0, 0);
    name.remove(QRegularExpression(R"(^org\.mpris\.MediaPlayer2\.)"));
    name.remove(QRegularExpression(R"(\.instance\d+$)"));
    return name;
}

void Lyrics::configureSource(const QVariantMap &settings)
{
    if (settings == m_http)
        return;
    auto previous = m_http;
    m_http = settings;
    auto next = settings;
    previous.remove("simulate");
    next.remove("simulate");
    if (previous == next || m_manual ||
        (!previous.value("enabled").toBool() && !settings.value("enabled").toBool())) {
        if (!m_original.isEmpty())
            rebuildTimelineFromSource();
        return;
    }
    m_lastHttpId.clear();
    m_lastHttpKey.clear();
    if (m_title.isEmpty())
        return;
    beginGeneration();
    clearLyrics();
    clearCandidates();
    setProvider({});
    setError({});
    setLoading(true);
    setStatus("loading");
    m_forceNetwork = false;
    scheduleLoad();
}

bool Lyrics::httpEnabled() const
{
    const auto filter = m_http.value("player").toString();
    return m_http.value("enabled").toBool() && !m_http.value("url").toString().trimmed().isEmpty() &&
           (filter.isEmpty() || playerName(m_playerId).compare(filter, Qt::CaseInsensitive) == 0);
}

bool Lyrics::tryHttp(quint64 generation)
{
    if (generation != m_generation || m_httpTried || !httpEnabled())
        return false;
    m_httpTried = true;
    requestHttp(m_http, false);
    return true;
}

void Lyrics::testSource(const QVariantMap &settings)
{
    if (m_probe) {
        auto previous = m_probe;
        m_probe = nullptr;
        previous->abort();
    }
    requestHttp(settings, true);
}

QUrl Lyrics::sourceUrl(const QString &pattern) const
{
    const QString player = playerName(m_playerId);
    return expand(pattern, {{"artist", m_artist},
                            {"title", m_title},
                            {"album", m_album},
                            {"duration", QString::number(m_duration, 'g', 15)},
                            {"durationMs", QString::number(qRound64(m_duration * 1000))},
                            {"player", player}});
}

bool Lyrics::validSourceUrl(const QString &pattern) const { return !sourceUrl(pattern.trimmed()).isEmpty(); }

void Lyrics::requestHttp(const QVariantMap &settings, bool probe, int attempt, bool refreshTiming)
{
    const QString pattern = settings.value("url").toString().trimmed();
    const QUrl url = sourceUrl(pattern);
    const quint64 generation = m_generation;
    const bool preferred = settings.value("prefer", true).toBool();
    const QString filter = settings.value("player").toString();
    if (probe && !filter.isEmpty() && filter.compare(playerName(m_playerId), Qt::CaseInsensitive) != 0) {
        emit sourceTested({{"error", "player"}});
        return;
    }
    if (url.isEmpty() || (pattern.contains('{') && m_title.isEmpty())) {
        if (probe)
            emit sourceTested({{"error", url.isEmpty() ? "url" : "track"}});
        else if (preferred)
            startBuiltins(generation);
        else if (!m_hasLyrics)
            finishEmpty();
        return;
    }
    QNetworkRequest request(url);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::AuthenticationReuseAttribute, QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
    request.setRawHeader("Accept", "application/json, text/plain, application/ttml+xml, application/xml");
    request.setRawHeader("Cache-Control", "no-store");
    auto *reply = m_manager->get(request);
    if (probe)
        m_probe = reply;
    else
        m_reply = reply;
    QTimer::singleShot(probe ? 6000 : 3000, reply, [reply] {
        if (!reply->isFinished())
            reply->abort();
    });
    connect(reply, &QNetworkReply::readyRead, reply, [reply] {
        if (reply->bytesAvailable() > maxBytes)
            reply->abort();
    });
    connect(reply, &QNetworkReply::finished, this,
            [this, reply, probe, preferred, generation, attempt, settings, refreshTiming] {
                reply->deleteLater();
                if ((probe ? m_probe : m_reply) != reply)
                    return;
                if (probe)
                    m_probe = nullptr;
                else
                    m_reply = nullptr;
                if (generation != m_generation) {
                    if (probe)
                        emit sourceTested({{"error", "changed"}});
                    return;
                }

                QVariantMap result;
                QVariantList lines;
                const int code = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
                if (reply->bytesAvailable() > maxBytes) {
                    result["error"] = "size";
                } else if (code && (code < 200 || code >= 300)) {
                    result["error"] = "http";
                    result["code"] = code;
                } else if (reply->error() == QNetworkReply::ConnectionRefusedError) {
                    result["error"] = "refused";
                } else if (reply->error() != QNetworkReply::NoError) {
                    result["error"] =
                        reply->error() == QNetworkReply::OperationCanceledError ? "timeout" : "network";
                } else {
                    const auto bytes = reply->read(maxBytes + 1);
                    if (bytes.size() <= maxBytes)
                        lines = parseHttp(bytes, settings, result);
                    if (lines.isEmpty() && !result.contains("error"))
                        result["error"] = "format";
                }
                if (probe) {
                    emit sourceTested(result);
                    return;
                }
                const auto id = result.value("id").toString();
                const auto key = m_artist.toCaseFolded() + QLatin1Char('\n') + m_title.toCaseFolded();
                if (!id.isEmpty() && id == m_lastHttpId && key != m_lastHttpKey) {
                    lines.clear();
                    result["error"] = "mismatch";
                }
                if (!lines.isEmpty()) {
                    // Current-track endpoints are volatile. Never put them in the built-in disk cache.
                    m_lastHttpId = id;
                    m_lastHttpKey = key;
                    if ((preferred && !refreshTiming) || quality(lines) > quality(m_original)) {
                        setSelectedCandidate({});
                        publish("HTTP", lines);
                    }
                    // A current-track feed can expose line timing before its word data arrives.
                    // Recheck a fixed endpoint once. Never downgrade an existing timeline.
                    if (!refreshTiming && !settings.value("url").toString().contains('{') &&
                        quality(m_original) < 3) {
                        QTimer::singleShot(1600, this, [this, generation] {
                            if (generation == m_generation && !m_reply)
                                requestHttp(m_http, false, 0, true);
                        });
                    }
                    return;
                }
                if (refreshTiming)
                    return;
                const QString error = result.value("error").toString();
                if (attempt < 2 && (error == "format" || error == "mismatch" || code == 404)) {
                    QTimer::singleShot(attempt ? 900 : 350, this, [this, generation, attempt] {
                        if (generation == m_generation)
                            requestHttp(m_http, false, attempt + 1);
                    });
                    return;
                }
                if (preferred)
                    startBuiltins(generation);
                else if (!m_hasLyrics)
                    finishEmpty();
            });
}
