#include "lyrics.h"

#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkCookieJar>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <QTimer>
#include <QUrlQuery>

#include <functional>
#include <limits>
#include <cmath>
#include <cstring>
#include <utility>

class ScopedEnvironment final {
  public:
    explicit ScopedEnvironment(const char *name)
        : m_name(name), m_wasSet(qEnvironmentVariableIsSet(name)), m_value(qgetenv(name))
    {}

    ~ScopedEnvironment()
    {
        if (m_wasSet)
            qputenv(m_name.constData(), m_value);
        else
            qunsetenv(m_name.constData());
    }

  private:
    QByteArray m_name;
    bool m_wasSet;
    QByteArray m_value;
};

class FixtureReply final : public QNetworkReply {
  public:
    FixtureReply(const QNetworkRequest &request, bool *aborted, QObject *parent)
        : QNetworkReply(parent), m_aborted(aborted)
    {
        setRequest(request);
        setUrl(request.url());
        setOperation(QNetworkAccessManager::GetOperation);
        setOpenMode(QIODevice::ReadOnly | QIODevice::Unbuffered);
        setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    }

    void complete(const QByteArray &body, int statusCode = 200,
                  QNetworkReply::NetworkError networkError = QNetworkReply::NoError)
    {
        if (m_completed)
            return;
        m_body = body;
        setAttribute(QNetworkRequest::HttpStatusCodeAttribute, statusCode);
        if (networkError != QNetworkReply::NoError)
            setError(networkError, QStringLiteral("fixture network failure"));
        m_completed = true;
        emit readyRead();
        emit finished();
    }

    void abort() override
    {
        if (m_completed || m_abortedState)
            return;
        if (m_aborted)
            *m_aborted = true;
        m_abortedState = true;
        setError(QNetworkReply::OperationCanceledError, QStringLiteral("cancelled"));
        emit finished();
    }

    bool isSequential() const override { return true; }
    bool completed() const { return m_completed; }
    bool aborted() const { return m_abortedState; }

  protected:
    qint64 readData(char *data, qint64 maxlen) override
    {
        if (m_offset >= m_body.size())
            return -1;
        const qint64 count = qMin(maxlen, static_cast<qint64>(m_body.size() - m_offset));
        memcpy(data, m_body.constData() + m_offset, static_cast<size_t>(count));
        m_offset += count;
        return count;
    }

  private:
    QByteArray m_body;
    qint64 m_offset = 0;
    bool *m_aborted = nullptr;
    bool m_completed = false;
    bool m_abortedState = false;
};

class FixtureNetworkAccessManager final : public QNetworkAccessManager {
  public:
    using Responder = std::function<QByteArray(const QUrl &, int)>;
    using StatusResponder = std::function<int(const QUrl &, int)>;
    using ErrorResponder = std::function<QNetworkReply::NetworkError(const QUrl &, int)>;

    bool autoFinish = true;
    int requests = 0;
    bool firstRequestAborted = false;
    Responder responder = [](const QUrl &, int) {
        return QByteArrayLiteral(R"({"syncedLyrics":"[00:01.00]Injected"})");
    };
    StatusResponder statusResponder = [](const QUrl &, int) { return 200; };
    ErrorResponder errorResponder = [](const QUrl &, int) { return QNetworkReply::NoError; };

    FixtureReply *replyAt(int index) const
    {
        return index >= 0 && index < m_replies.size() ? m_replies.at(index) : nullptr;
    }

    const QNetworkRequest &requestAt(int index) const { return m_requests.at(index); }

  protected:
    QNetworkReply *createRequest(Operation operation, const QNetworkRequest &request,
                                 QIODevice *outgoingData = nullptr) override
    {
        Q_UNUSED(operation)
        Q_UNUSED(outgoingData)
        ++requests;
        m_requests.append(request);
        auto *reply = new FixtureReply(request, requests == 1 ? &firstRequestAborted : nullptr, this);
        m_replies.append(reply);
        if (autoFinish) {
            QTimer::singleShot(0, reply, [this, reply]() {
                if (!reply->completed() && !reply->aborted())
                    reply->complete(responder(reply->url(), m_replies.indexOf(reply)),
                                    statusResponder(reply->url(), m_replies.indexOf(reply)),
                                    errorResponder(reply->url(), m_replies.indexOf(reply)));
            });
        }
        return reply;
    }

  private:
    QList<FixtureReply *> m_replies;
    QList<QNetworkRequest> m_requests;
};

class LyricsTest : public QObject {
    Q_OBJECT

  private slots:
    void parsesNormalAndMillisecondTimestamps();
    void parsesMultipleTimestampsWithSharedText();
    void parsesSortingOffsetAndPlainLyrics();
    void parsesEnhancedLrc();
    void fallsBackToLinesForInvalidWordTiming();
    void ignoresMalformedLrcMetadata();
    void mapsTimelineAndOffset();
    void localLyricsUseReadableFilename();
    void cacheUsesProviderIdentityAndDuration();
    void trackDurationIsSafe_data();
    void trackDurationIsSafe();
    void providerManifest();
    void httpTemplatesAndMapping();
    void httpProbeFormats();
    void httpRetryAndFallback();
    void delayedHttpTimingAndIsolation();
    void preserveCachedLinesDuringUpgrade();
    void upgradeAndSimulation();
    void netEaseRequestUsesCompatibleContract();
    void missingMetadataDoesNotRejectCandidates();
    void fallsBackToNetEaseWithScoring();
    void lrclibNotFoundAndNetEaseNotFoundAreEmpty();
    void netEaseTransportFailureIsError();
    void plainLyricsAreUnsynced();
    void reportsEmptyAndErrorStates();
    void deduplicatesSameTrackButRefreshes();
    void staleReplyCannotReplaceTrack();
    void rapidSwitchingAndClearTrackInvalidateReplies();
};

namespace {

void configureTemporaryPaths(const QString &root, ScopedEnvironment &cacheHome, ScopedEnvironment &dataHome,
                             ScopedEnvironment &localDirectory)
{
    Q_UNUSED(cacheHome)
    Q_UNUSED(dataHome)
    Q_UNUSED(localDirectory)
    qputenv("XDG_CACHE_HOME", QFile::encodeName(root + QStringLiteral("/cache")));
    qputenv("XDG_DATA_HOME", QFile::encodeName(root + QStringLiteral("/data")));
    qputenv("CLAVIS_LYRICS_DIR", QFile::encodeName(root + QStringLiteral("/local")));
    QVERIFY(QDir().mkpath(root + QStringLiteral("/local")));
}

void waitForRequests(const FixtureNetworkAccessManager &manager, int count)
{
    QTRY_VERIFY_WITH_TIMEOUT(manager.requests >= count, 1500);
}

QByteArray lrclibResponse(const QString &id, const QString &lyrics, const QString &lyricsfile = {})
{
    QJsonObject object{
        {QStringLiteral("id"), id},
        {QStringLiteral("trackName"), QStringLiteral("title")},
        {QStringLiteral("artistName"), QStringLiteral("artist")},
        {QStringLiteral("albumName"), QStringLiteral("album")},
        {QStringLiteral("duration"), 120.0},
        {QStringLiteral("syncedLyrics"), lyrics},
    };
    if (!lyricsfile.isEmpty()) {
        object.insert(QStringLiteral("hasWordSync"), true);
        object.insert(QStringLiteral("lyricsfile"), lyricsfile);
    }
    return QJsonDocument(object).toJson(QJsonDocument::Compact);
}

} // namespace

void LyricsTest::parsesNormalAndMillisecondTimestamps()
{
    Lyrics lyrics;
    const QVariantList lines =
        lyrics.parseLrc(QStringLiteral("[1:02]minute\n[00:03.1]tenths\n[00:04.125]milliseconds\n"));
    QCOMPARE(lines.size(), 3);
    QCOMPARE(lines.at(0).toMap().value(QStringLiteral("time")).toDouble(), 3.1);
    QCOMPARE(lines.at(1).toMap().value(QStringLiteral("time")).toDouble(), 4.125);
    QCOMPARE(lines.at(2).toMap().value(QStringLiteral("time")).toDouble(), 62.0);
}

void LyricsTest::parsesMultipleTimestampsWithSharedText()
{
    Lyrics lyrics;
    const QVariantList lines =
        lyrics.parseLrc(QStringLiteral("[00:10.00][00:02.50]second\n[00:01.00]first\n"));
    QCOMPARE(lines.size(), 3);
    QCOMPARE(lines.at(0).toMap().value(QStringLiteral("text")).toString(), QStringLiteral("first"));
    QCOMPARE(lines.at(1).toMap().value(QStringLiteral("text")).toString(), QStringLiteral("second"));
    QCOMPARE(lines.at(2).toMap().value(QStringLiteral("text")).toString(), QStringLiteral("second"));
    QCOMPARE(lines.at(1).toMap().value(QStringLiteral("time")).toDouble(), 2.5);
    QCOMPARE(lines.at(2).toMap().value(QStringLiteral("time")).toDouble(), 10.0);
}

void LyricsTest::parsesSortingOffsetAndPlainLyrics()
{
    Lyrics lyrics;
    const QVariantList lines =
        lyrics.parseLrc(QStringLiteral("[offset:500]\n[00:01.20]hello\nplain line\n[ti:title]\n"), -200.0);
    QCOMPARE(lines.size(), 2);
    QCOMPARE(lines.at(0).toMap().value(QStringLiteral("time")).toDouble(), 1.5);
    QCOMPARE(lines.at(1).toMap().value(QStringLiteral("time")).toDouble(), -1.0);
    QCOMPARE(lines.at(1).toMap().value(QStringLiteral("text")).toString(), QStringLiteral("plain line"));
}

void LyricsTest::parsesEnhancedLrc()
{
    Lyrics lyrics;
    const auto lines =
        lyrics.parseLrc(QStringLiteral("[offset:100]\n[00:01][00:07]<00:01>First <00:01.50>step<00:02.00>\n"
                                       "[00:10]下<00:10.25>雨"),
                        150);
    QCOMPARE(lines.size(), 3);
    QCOMPARE(lines[0].toMap().value("text").toString(), QStringLiteral("First step"));
    const auto words = lines[0].toMap().value("words").toList();
    QCOMPARE(words.size(), 2);
    QCOMPARE(words[0].toMap().value("text").toString(), QStringLiteral("First "));
    QCOMPARE(words[0].toMap().value("start").toDouble(), 1.25);
    QCOMPARE(words[0].toMap().value("end").toDouble(), 1.75);
    QCOMPARE(words[1].toMap().value("end").toDouble(), 2.25);
    const auto repeat = lines[1].toMap().value("words").toList();
    QCOMPARE(repeat.size(), 2);
    QCOMPARE(repeat[0].toMap().value("start").toDouble(), 7.25);
    const auto finalWords = lines[2].toMap().value("words").toList();
    QCOMPARE(finalWords.size(), 2);
    QCOMPARE(finalWords[1].toMap().value("start").toDouble(), 10.5);
    QCOMPARE(finalWords[1].toMap().value("end").toDouble(), 10.5);
}

void LyricsTest::fallsBackToLinesForInvalidWordTiming()
{
    Lyrics lyrics;
    const auto lines = lyrics.parseLrc(QStringLiteral("[00:01]<00:02>One <00:01>two\n[00:03]three"));
    QCOMPARE(lines.size(), 2);
    QCOMPARE(lines.first().toMap().value("text").toString(), QStringLiteral("One two"));
    QVERIFY(!lines.first().toMap().contains("words"));
    QVERIFY(!lines.last().toMap().contains("words"));
}

void LyricsTest::ignoresMalformedLrcMetadata()
{
    Lyrics lyrics;
    const QVariantList lines =
        lyrics.parseLrc(QStringLiteral("[00:xx]broken\n[ar:artist]\n[00:02]valid\n[bad:tag]plain\n"));
    QCOMPARE(lines.size(), 2);
    QCOMPARE(lines.at(0).toMap().value(QStringLiteral("text")).toString(), QStringLiteral("valid"));
    QCOMPARE(lines.at(1).toMap().value(QStringLiteral("text")).toString(), QStringLiteral("[bad:tag]plain"));
}

void LyricsTest::mapsTimelineAndOffset()
{
    Lyrics lyrics;
    lyrics.setOffsetMs(250.0);
    FixtureNetworkAccessManager manager;
    manager.autoFinish = false;
    lyrics.setNetworkAccessManager(&manager);
    lyrics.setTrack(QStringLiteral("artist"), QStringLiteral("title"));
    waitForRequests(manager, 1);
    manager.replyAt(0)->complete(QByteArrayLiteral(R"({"syncedLyrics":"[00:01.00]one\n[00:03.00]two"})"));
    QTRY_VERIFY_WITH_TIMEOUT(lyrics.hasLyrics(), 1000);
    QCOMPARE(lyrics.indexForTime(1.24), -1);
    QCOMPARE(lyrics.indexForTime(1.25), 0);
    QCOMPARE(lyrics.indexForTime(4.0), 1);
    QCOMPARE(lyrics.timeForIndex(1), 3.25);
    QCOMPARE(lyrics.timeForIndex(4), -1.0);
}

void LyricsTest::localLyricsUseReadableFilename()
{
    QTemporaryDir temporary;
    QVERIFY(temporary.isValid());
    ScopedEnvironment cacheHome("XDG_CACHE_HOME");
    ScopedEnvironment dataHome("XDG_DATA_HOME");
    ScopedEnvironment localDirectory("CLAVIS_LYRICS_DIR");
    configureTemporaryPaths(temporary.path(), cacheHome, dataHome, localDirectory);

    const QString path =
        QDir(temporary.path() + QStringLiteral("/local")).filePath(QStringLiteral("Artist - Title.lrc"));
    QFile local(path);
    QVERIFY(local.open(QIODevice::WriteOnly));
    local.write("[00:01.00]local line\n[00:02]gap\n[00:03]last line\n");
    local.close();
    QFile translation(temporary.filePath(QStringLiteral("local/Artist - Title.translated.lrc")));
    QVERIFY(translation.open(QIODevice::WriteOnly));
    translation.write("[00:01.10]第一句\n[00:03]最后一句\n");
    translation.close();

    FixtureNetworkAccessManager manager;
    Lyrics lyrics;
    lyrics.setNetworkAccessManager(&manager);
    lyrics.setTrack(QStringLiteral("Artist"), QStringLiteral("Title"));
    QTRY_VERIFY_WITH_TIMEOUT(lyrics.hasLyrics(), 1000);
    QCOMPARE(manager.requests, 0);
    QCOMPARE(lyrics.provider(), QStringLiteral("Local"));
    QCOMPARE(lyrics.lyrics().first().toMap().value(QStringLiteral("text")).toString(),
             QStringLiteral("local line"));
    lyrics.setOffsetMs(500);
    QCOMPARE(lyrics.lyrics().size(), 3);
    QCOMPARE(lyrics.lyrics()[0].toMap().value("translation").toString(), QStringLiteral("第一句"));
    QVERIFY(!lyrics.lyrics()[1].toMap().contains("translation"));
    QCOMPARE(lyrics.lyrics()[2].toMap().value("translation").toString(), QStringLiteral("最后一句"));
}

void LyricsTest::cacheUsesProviderIdentityAndDuration()
{
    QTemporaryDir temporary;
    QVERIFY(temporary.isValid());
    ScopedEnvironment cacheHome("XDG_CACHE_HOME");
    ScopedEnvironment dataHome("XDG_DATA_HOME");
    ScopedEnvironment localDirectory("CLAVIS_LYRICS_DIR");
    configureTemporaryPaths(temporary.path(), cacheHome, dataHome, localDirectory);

    FixtureNetworkAccessManager firstManager;
    firstManager.responder = [](const QUrl &, int) {
        return lrclibResponse(QStringLiteral("42"), QStringLiteral("[00:01.00]Two steps\n[00:04]Next line"),
                              QStringLiteral(R"(version: '1.0'
lines:
  - text: Two steps
    start_ms: 1000
    end_ms: 2500
    words:
      - {text: 'Two ', start_ms: 1000}
      - {text: steps, start_ms: 1500}
  - text: Next line
    start_ms: 4000
)"));
    };
    Lyrics first;
    first.setNetworkAccessManager(&firstManager);
    first.setTrack(QStringLiteral("artist"), QStringLiteral("title"), QStringLiteral("album"), 120.0);
    QTRY_VERIFY_WITH_TIMEOUT(first.hasLyrics(), 1000);
    QCOMPARE(first.selectedCandidate().value(QStringLiteral("id")).toString(), QStringLiteral("42"));

    FixtureNetworkAccessManager cacheManager;
    Lyrics cached;
    cached.setNetworkAccessManager(&cacheManager);
    cached.setTrack(QStringLiteral("artist"), QStringLiteral("title"), QStringLiteral("album"), 120.0);
    QTRY_VERIFY_WITH_TIMEOUT(cached.hasLyrics(), 1000);
    QCOMPARE(cacheManager.requests, 0);
    QCOMPARE(cached.provider(), QStringLiteral("LRCLIB"));
    QCOMPARE(cached.selectedCandidate().value(QStringLiteral("id")).toString(), QStringLiteral("42"));

    cached.setOffsetMs(250.0);
    QCOMPARE(cached.lyrics().size(), 2);
    QVERIFY(!cached.lyrics().last().toMap().contains("words"));
    const auto words = cached.lyrics().first().toMap().value("words").toList();
    QCOMPARE(words.size(), 2);
    QCOMPARE(words[0].toMap().value("end").toDouble(), 1.75);
    QCOMPARE(words[1].toMap().value("end").toDouble(), 2.75);
    cacheManager.responder = [](const QUrl &, int) {
        return lrclibResponse(QStringLiteral("43"), QStringLiteral("[00:02.00]refreshed"),
                              QStringLiteral("lines: ["));
    };
    cached.refresh();
    waitForRequests(cacheManager, 1);
    QTRY_COMPARE_WITH_TIMEOUT(cached.selectedCandidate().value(QStringLiteral("id")).toString(),
                              QStringLiteral("43"), 1000);

    QCOMPARE(cached.lyrics().first().toMap().value("text").toString(), QStringLiteral("refreshed"));
    QVERIFY(!cached.lyrics().first().toMap().contains("words"));

    FixtureNetworkAccessManager differentDurationManager;
    Lyrics differentDuration;
    differentDuration.setNetworkAccessManager(&differentDurationManager);
    differentDuration.setTrack(QStringLiteral("artist"), QStringLiteral("title"), QStringLiteral("album"),
                               121.0);
    waitForRequests(differentDurationManager, 1);
}

void LyricsTest::trackDurationIsSafe_data()
{
    QTest::addColumn<double>("duration");
    QTest::addColumn<double>("expected");
    const double limit = std::numeric_limits<int>::max();
    QTest::newRow("ordinary") << 120.6 << 120.6;
    QTest::newRow("largest-rounded-second") << limit + 0.49 << limit + 0.49;
    QTest::newRow("rounding-overflow") << limit + 0.5 << 0.0;
    QTest::newRow("mpris-sentinel") << double(std::numeric_limits<qint64>::max()) / 1000000.0 << 0.0;
    QTest::newRow("millisecond-overflow") << std::numeric_limits<double>::max() << 0.0;
    QTest::newRow("infinity") << std::numeric_limits<double>::infinity() << 0.0;
    QTest::newRow("nan") << std::numeric_limits<double>::quiet_NaN() << 0.0;
    QTest::newRow("negative") << -1.0 << 0.0;
    QTest::newRow("unknown") << 0.0 << 0.0;
}

void LyricsTest::trackDurationIsSafe()
{
    QFETCH(double, duration);
    QFETCH(double, expected);
    QTemporaryDir temporary;
    QVERIFY(temporary.isValid());
    ScopedEnvironment cacheHome("XDG_CACHE_HOME");
    ScopedEnvironment dataHome("XDG_DATA_HOME");
    ScopedEnvironment localDirectory("CLAVIS_LYRICS_DIR");
    configureTemporaryPaths(temporary.path(), cacheHome, dataHome, localDirectory);

    FixtureNetworkAccessManager manager;
    manager.responder = [](const QUrl &, int) {
        return lrclibResponse(QStringLiteral("42"), QStringLiteral("[00:01]line"));
    };
    Lyrics lyrics;
    lyrics.setNetworkAccessManager(&manager);
    lyrics.setTrack(QStringLiteral("artist"), QStringLiteral("title"), {}, duration);
    QCOMPARE(lyrics.trackDuration(), expected);
    QTRY_VERIFY_WITH_TIMEOUT(lyrics.hasLyrics(), 1500);
    QCOMPARE(manager.requests, 1);
    const QUrlQuery query(manager.requestAt(0).url());
    QCOMPARE(query.hasQueryItem(QStringLiteral("duration")), expected > 0.0);
    if (expected > 0.0)
        QCOMPARE(query.queryItemValue(QStringLiteral("duration")), QString::number(qRound(expected)));

    // Unknown/invalid lengths use the same cache identity, while supported
    // fractional durations retain their existing millisecond identity.
    FixtureNetworkAccessManager cachedManager;
    Lyrics cached;
    cached.setNetworkAccessManager(&cachedManager);
    cached.setTrack(QStringLiteral("artist"), QStringLiteral("title"), {}, expected);
    QTRY_VERIFY_WITH_TIMEOUT(cached.hasLyrics(), 1500);
    QCOMPARE(cachedManager.requests, 0);

    lyrics.setTrack(QStringLiteral("artist"), QStringLiteral("title"), {}, 240.0);
    QTRY_COMPARE_WITH_TIMEOUT(manager.requests, 2, 1500);
    QCOMPARE(lyrics.trackDuration(), 240.0);
    QCOMPARE(QUrlQuery(manager.requestAt(1).url()).queryItemValue(QStringLiteral("duration")),
             QStringLiteral("240"));
}

void LyricsTest::providerManifest()
{
    QTemporaryDir temp;
    QVERIFY(temp.isValid());
    Lyrics lyrics;
    lyrics.watchSources(temp.path());
    FixtureNetworkAccessManager manager;
    manager.autoFinish = false;
    lyrics.setNetworkAccessManager(&manager);
    const auto input = temp.filePath("example.json");
    const auto url = QUrl::fromLocalFile(input);
    const auto write = [](const QString &path, const QByteArray &data) {
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        QCOMPARE(file.write(data), data.size());
    };
    write(input, R"({"version":2,"name":"Example","url":"https://example.org"})");
    QCOMPARE(lyrics.importSource(url, {}).value("error").toString(), "version");
    write(input, R"({"version":1,"name":"Example","url":"https://{title}/"})");
    QCOMPARE(lyrics.importSource(url, {}).value("error").toString(), "url");
    write(input, R"({"version":1,"name":"Example","url":"https://example.org","mapping":{"words":1}})");
    QCOMPARE(lyrics.importSource(url, {}).value("error").toString(), "manifest");
    QVERIFY(lyrics.sourceFiles().isEmpty());
    write(input, R"({"version":1,"name":"Example","url":"https://example.org","format":"json","unit":"s",
                     "mapping":{"lyrics":"result.0.rows","words":"parts","start":"begin","end":"finish","word":"value"}})");
    QCOMPARE(lyrics.importSource(url, {}).value("file").toString(), "example.json");
    QCOMPARE(lyrics.importSource(url, {}).value("error").toString(), "exists");
    QCOMPARE(lyrics.sourceFiles().size(), 1);
    QCOMPARE(manager.requests, 0);
    QSignalSpy results(&lyrics, &Lyrics::sourceTested);
    lyrics.testSource(lyrics.sourceFiles().first().toMap().value("settings").toMap());
    QCOMPARE(manager.requests, 1);
    manager.replyAt(0)->complete(R"({"result":[{"rows":[{"parts":[{"begin":1,"finish":2,"value":"a"},
                                  {"begin":2,"finish":3,"value":"b"}]}]}]})");
    QCOMPARE(results.size(), 1);
    QCOMPARE(results.first().first().toMap().value("words").toInt(), 2);
    QCOMPARE(results.first().first().toMap().value("timing").toInt(), 3);

    const auto installed = temp.filePath("lyrics/providers/example.json");
    write(installed, "{}");
    QTRY_VERIFY(lyrics.sourceFiles().value(0).toMap().contains("error"));
    write(installed, R"({"version":1,"name":"Updated","url":"https://example.org"})");
    QTRY_COMPARE(lyrics.sourceFiles().value(0).toMap().value("name").toString(), "Updated");
    QVERIFY(QFile::remove(installed));
    QTRY_VERIFY(lyrics.sourceFiles().isEmpty());
    QCOMPARE(lyrics.importSource(url, "example.json").value("error").toString(), "exists");
}

void LyricsTest::httpTemplatesAndMapping()
{
    QTemporaryDir temp;
    ScopedEnvironment cache("XDG_CACHE_HOME"), data("XDG_DATA_HOME"), local("CLAVIS_LYRICS_DIR");
    configureTemporaryPaths(temp.path(), cache, data, local);
    FixtureNetworkAccessManager manager;
    manager.autoFinish = false;
    Lyrics lyrics;
    lyrics.setNetworkAccessManager(&manager);
    QVariantMap config{
        {"enabled", true},
        {"url", "https://lyrics.invalid/{player}/{title}?a={artist}&b={album}&s={duration}&ms={durationMs}"},
        {"player", "audio"},
        {"path", "data.0.verses"},
        {"words", "parts"},
        {"word", "token"},
        {"start", "from"},
        {"end", "to"},
        {"text", "label"},
        {"translation", "sub.text"},
        {"offset", "shift"},
        {"unit", "s"}};
    lyrics.configureSource(config);
    lyrics.setTrack("A + B", "蓝/天? #", "A&B", 42.25, "org.mpris.MediaPlayer2.audio.instance12:/song");
    waitForRequests(manager, 1);
    const auto url = manager.requestAt(0).url();
    QCOMPARE(url.host(), QStringLiteral("lyrics.invalid"));
    QVERIFY(url.toEncoded().contains("/audio/%E8%93%9D%2F%E5%A4%A9%3F%20%23"));
    const QUrlQuery params(url);
    QCOMPARE(params.queryItemValue("a", QUrl::FullyDecoded), QStringLiteral("A + B"));
    QCOMPARE(params.queryItemValue("b", QUrl::FullyDecoded), QStringLiteral("A&B"));
    QCOMPARE(params.queryItemValue("ms"), QStringLiteral("42250"));
    QCOMPARE(params.queryItemValue("s").toDouble(), 42.25);
    manager.replyAt(0)->complete(R"({"shift":0.25,"data":[{"verses":[
        {"from":1,"to":3,"sub":{"text":"Sky"},"parts":[{"from":1,"token":"蓝"},{"from":2,"token":"天"}]},
        {"from":3,"label":"Line"}]}]})");
    QCOMPARE(lyrics.provider(), QStringLiteral("HTTP"));
    QCOMPARE(lyrics.lyrics().size(), 2);
    QCOMPARE(lyrics.timeForIndex(0), 0.75);
    QCOMPARE(lyrics.lyrics().first().toMap().value("translation").toString(), QStringLiteral("Sky"));
    QCOMPARE(lyrics.lyrics().last().toMap().value("text").toString(), QStringLiteral("Line"));
    lyrics.setOffsetMs(500);
    QCOMPARE(lyrics.timeForIndex(0), 1.25);
    const auto words = lyrics.lyrics().first().toMap().value("words").toList();
    QCOMPARE(words.size(), 2);
    QCOMPARE(words.last().toMap().value("end").toDouble(), 3.25);
    lyrics.setTrack("A", "B", {}, 42, "org.mpris.MediaPlayer2.other:2");
    waitForRequests(manager, 2);
    QCOMPARE(manager.requestAt(1).url().host(), QStringLiteral("lrclib.net"));
}

void LyricsTest::httpProbeFormats()
{
    FixtureNetworkAccessManager manager;
    manager.autoFinish = false;
    Lyrics lyrics;
    lyrics.setNetworkAccessManager(&manager);
    QSignalSpy results(&lyrics, &Lyrics::sourceTested);
    const QVariantMap options{{"url", "http://127.0.0.1:9999/current"}};
    const auto check = [&](const QByteArray &body, const QString &name, int words, int translations) {
        int count = manager.requests;
        lyrics.testSource(options);
        QCOMPARE(manager.requests, count + 1);
        manager.replyAt(count)->complete(body);
        QCOMPARE(results.size(), 1);
        const auto report = results.takeFirst().first().toMap();
        QCOMPARE(report.value("format").toString(), name);
        QCOMPARE(report.value("words").toInt(), words);
        QCOMPARE(report.value("translations").toInt(), translations);
        QVERIFY(!lyrics.hasLyrics());
    };
    check(
        R"({"lyric":[{"startTime":1000,"endTime":2000,"words":[{"word":"a","startTime":1000,"endTime":1500},{"word":"b","startTime":1500,"endTime":2000}],"translatedLyric":"test"}]})",
        "JSON", 2, 1);
    check("<tt xmlns:ttm=\"http://www.w3.org/ns/ttml#metadata\"><body><p begin=\"00:01.0\" end=\"3s\"><span "
          "begin=\"1s\" end=\"2s\">One</span> <span begin=\"2s\">two</span><span "
          "ttm:role=\"x-translation\">Test</span></p></body></tt>",
          "TTML", 2, 1);
    check("[00:01]one", "LRC", 0, 0);
    check("[00:01]<00:01>one <00:02>two", "Enhanced LRC", 2, 0);
    check("[1000,500](1000,250,0)a(1250,250,0)b", "YRC", 2, 0);
    check("First line\nSecond line", "TXT", 0, 0);
    check(R"({"error":"unavailable"})", "", 0, 0);
    for (const auto url :
         {"file:///tmp/list", "http://{title}/", "https://example.org/{unknown}", "http://login:pw@host/"}) {
        lyrics.testSource({{"url", url}});
        QCOMPARE(results.size(), 1);
        QCOMPARE(results.takeFirst().first().toMap().value("error").toString(), QStringLiteral("url"));
    }
}

void LyricsTest::httpRetryAndFallback()
{
    QTemporaryDir temp;
    ScopedEnvironment cache("XDG_CACHE_HOME"), data("XDG_DATA_HOME"), local("CLAVIS_LYRICS_DIR");
    configureTemporaryPaths(temp.path(), cache, data, local);
    FixtureNetworkAccessManager manager;
    manager.autoFinish = false;
    Lyrics lyrics;
    lyrics.setNetworkAccessManager(&manager);
    lyrics.configureSource({{"url", "http://localhost/current"}, {"enabled", true}});
    lyrics.setTrack("artist", "first");
    waitForRequests(manager, 1);
    manager.replyAt(0)->complete(R"({"trackId":71,"lyrics":[{"time":1000,"text":"old"}]})");
    QCOMPARE(lyrics.timeForIndex(0), 1.0);
    lyrics.setTrack("artist", "second");
    waitForRequests(manager, 2);
    manager.replyAt(1)->complete(R"({"trackId":71,"lyrics":[{"time":1000,"text":"old"}]})");
    QVERIFY(!lyrics.hasLyrics());
    waitForRequests(manager, 3);
    manager.replyAt(2)->complete("[00:01]second");
    QCOMPARE(lyrics.provider(), QStringLiteral("HTTP"));
    lyrics.setTrack("artist", "third");
    waitForRequests(manager, 4);
    manager.replyAt(3)->complete({}, 503);
    waitForRequests(manager, 5);
    QCOMPARE(manager.requestAt(4).url().host(), QStringLiteral("lrclib.net"));
    manager.replyAt(4)->complete(lrclibResponse("120", "[00:01]fallback"));
    QCOMPARE(lyrics.provider(), QStringLiteral("LRCLIB"));
    lyrics.setTrack("artist", "fourth");
    waitForRequests(manager, 6);
    manager.replyAt(5)->complete(R"({"title":"another track","lyrics":"[00:01]bad"})");
    lyrics.setTrack("artist", "fifth");
    waitForRequests(manager, 7);
    manager.replyAt(6)->complete("[00:01]fifth");
    QTest::qWait(600);
    QCOMPARE(manager.requests, 7);
    QCOMPARE(lyrics.lyrics().first().toMap().value("text").toString(), QStringLiteral("fifth"));
}

void LyricsTest::delayedHttpTimingAndIsolation()
{
    QTemporaryDir temp;
    ScopedEnvironment cache("XDG_CACHE_HOME"), data("XDG_DATA_HOME"), local("CLAVIS_LYRICS_DIR");
    configureTemporaryPaths(temp.path(), cache, data, local);
    FixtureNetworkAccessManager manager;
    manager.autoFinish = false;
    Lyrics lyrics;
    lyrics.setNetworkAccessManager(&manager);
    const QVariantMap options{{"url", "http://localhost/current"}, {"enabled", true}, {"prefer", false}};
    lyrics.configureSource(options);
    lyrics.setTrack("artist", "title");
    waitForRequests(manager, 1);
    QCOMPARE(manager.requestAt(0).url().host(), QStringLiteral("lrclib.net"));
    manager.replyAt(0)->complete({}, 404);
    waitForRequests(manager, 2);
    manager.replyAt(1)->complete(R"({"result":{"songs":[]}})");
    waitForRequests(manager, 3);
    QCOMPARE(manager.requestAt(2).url().host(), QStringLiteral("localhost"));
    manager.replyAt(2)->complete("[00:01]Red blue");
    QCOMPARE(lyrics.provider(), QStringLiteral("HTTP"));
    QTRY_COMPARE_WITH_TIMEOUT(manager.requests, 4, 2500);
    manager.replyAt(3)->complete("[00:01]<00:01>Red <00:02>blue<00:03>");
    QCOMPARE(lyrics.lyrics().first().toMap().value("words").toList().size(), 2);
    lyrics.configureSource({{"enabled", false}});
    waitForRequests(manager, 5);
    QCOMPARE(manager.requestAt(4).url().host(), QStringLiteral("lrclib.net"));
    QVERIFY(!lyrics.hasLyrics());
}

void LyricsTest::preserveCachedLinesDuringUpgrade()
{
    QTemporaryDir temp;
    ScopedEnvironment cache("XDG_CACHE_HOME"), data("XDG_DATA_HOME"), local("CLAVIS_LYRICS_DIR");
    configureTemporaryPaths(temp.path(), cache, data, local);
    FixtureNetworkAccessManager manager;
    manager.autoFinish = false;
    Lyrics lyrics;
    lyrics.setNetworkAccessManager(&manager);
    lyrics.setTrack("artist", "title");
    waitForRequests(manager, 1);
    manager.replyAt(0)->complete(lrclibResponse("123", "[00:01]A quiet evening"));
    lyrics.clearTrack();
    lyrics.setTrack("artist", "title");
    QTRY_VERIFY_WITH_TIMEOUT(lyrics.hasLyrics(), 500);
    QCOMPARE(manager.requests, 1);
    waitForRequests(manager, 2);
    manager.replyAt(1)->complete(lrclibResponse("123", "[00:01]A quiet evening"));
    waitForRequests(manager, 3);
    manager.replyAt(2)->complete(
        R"({"result":{"songs":[{"id":1,"name":"title","artists":[{"name":"artist"}]}]}})");
    waitForRequests(manager, 4);
    manager.replyAt(3)->complete({}, 503);
    waitForRequests(manager, 5);
    QCOMPARE(manager.requestAt(4).url().path(), QStringLiteral("/api/song/lyric"));
    QCOMPARE(QUrlQuery(manager.requestAt(4).url()).queryItemValue("lv"), QStringLiteral("-1"));
    manager.replyAt(4)->complete(R"({"lrc":{"lyric":"[00:01]<00:01>Different <00:02>recording"}})");
    QCOMPARE(lyrics.provider(), QStringLiteral("LRCLIB"));
    QCOMPARE(lyrics.status(), QStringLiteral("ready"));
    QCOMPARE(lyrics.lyrics().first().toMap().value("text").toString(), QStringLiteral("A quiet evening"));
    lyrics.clearTrack();
    lyrics.setTrack("artist", "title");
    QTRY_VERIFY_WITH_TIMEOUT(lyrics.hasLyrics(), 500);
    QTest::qWait(750);
    QCOMPARE(manager.requests, 5);
}

void LyricsTest::upgradeAndSimulation()
{
    QTemporaryDir temp;
    ScopedEnvironment cache("XDG_CACHE_HOME"), data("XDG_DATA_HOME"), local("CLAVIS_LYRICS_DIR");
    configureTemporaryPaths(temp.path(), cache, data, local);
    FixtureNetworkAccessManager manager;
    manager.autoFinish = false;
    Lyrics lyrics;
    lyrics.setNetworkAccessManager(&manager);
    lyrics.setTrack("artist", "title", {}, 120);
    waitForRequests(manager, 1);
    manager.replyAt(0)->complete(lrclibResponse("42", QStringLiteral("[00:01]A🌤️\n[00:03]B")));
    QCOMPARE(lyrics.provider(), QStringLiteral("LRCLIB"));
    lyrics.configureSource({{"simulate", true}});
    const auto words = lyrics.lyrics().first().toMap().value("words").toList();
    QCOMPARE(words.size(), 2);
    QCOMPARE(words.last().toMap().value("start").toDouble(), 2.);
    lyrics.configureSource({{"simulate", false}});
    QVERIFY(!lyrics.lyrics().first().toMap().contains("words"));
    lyrics.configureSource({{"simulate", true}});
    waitForRequests(manager, 2);
    manager.replyAt(1)->complete(
        R"({"result":{"songs":[{"id":7,"name":"title","artists":[{"name":"artist"}],"dt":120000}]}})");
    waitForRequests(manager, 3);
    QCOMPARE(manager.requestAt(2).url().path(), QStringLiteral("/api/song/lyric/v1"));
    manager.replyAt(2)->complete(
        R"({"yrc":{"lyric":"[1000,2000](1000,250,0)A(1250,1750,0)B"},"ytlrc":{"lyric":"[00:01]Test"}})");
    QCOMPARE(lyrics.provider(), QStringLiteral("NetEase"));
    lyrics.configureSource({{"simulate", false}});
    const auto real = lyrics.lyrics().first().toMap().value("words").toList();
    QCOMPARE(real.size(), 2);
    QCOMPARE(real.last().toMap().value("start").toDouble(), 1.25);
    FixtureNetworkAccessManager offline;
    Lyrics restored;
    restored.setNetworkAccessManager(&offline);
    restored.setTrack("artist", "title", {}, 120);
    QTRY_COMPARE_WITH_TIMEOUT(restored.provider(), QStringLiteral("NetEase"), 1500);
    QCOMPARE(offline.requests, 0);
}

void LyricsTest::netEaseRequestUsesCompatibleContract()
{
    QTemporaryDir temporary;
    QVERIFY(temporary.isValid());
    ScopedEnvironment cacheHome("XDG_CACHE_HOME");
    ScopedEnvironment dataHome("XDG_DATA_HOME");
    ScopedEnvironment localDirectory("CLAVIS_LYRICS_DIR");
    configureTemporaryPaths(temporary.path(), cacheHome, dataHome, localDirectory);

    FixtureNetworkAccessManager manager;
    manager.autoFinish = false;
    auto *oldCookieJar = new QNetworkCookieJar(&manager);
    manager.setCookieJar(oldCookieJar);

    Lyrics lyrics;
    lyrics.setNetworkAccessManager(&manager);
    lyrics.setTrack(QStringLiteral("artist"), QStringLiteral("Title"));
    waitForRequests(manager, 1);
    manager.replyAt(0)->complete({}, 404);

    waitForRequests(manager, 2);
    QVERIFY(manager.cookieJar() != oldCookieJar);
    const QNetworkRequest searchRequest = manager.requestAt(1);
    QCOMPARE(searchRequest.url().path(), QStringLiteral("/api/search/get"));
    QUrlQuery searchQuery(searchRequest.url());
    QCOMPARE(searchQuery.queryItemValue(QStringLiteral("s")), QStringLiteral("Title artist"));
    QCOMPARE(searchQuery.queryItemValue(QStringLiteral("type")), QStringLiteral("1"));
    QCOMPARE(searchQuery.queryItemValue(QStringLiteral("limit")), QStringLiteral("5"));
    QVERIFY(searchQuery.queryItemValue(QStringLiteral("offset")).isEmpty());
    QVERIFY(searchRequest.rawHeader("User-Agent").startsWith("Mozilla/"));
    QCOMPARE(searchRequest.rawHeader("Referer"), QByteArrayLiteral("https://music.163.com/"));

    manager.replyAt(1)->complete(QByteArrayLiteral(R"JSON({"result":{"songs":[
        {"id":7,"name":"Title","artists":[{"name":"artist"}],"album":{"name":"album"},"dt":120000}
    ]}})JSON"));
    waitForRequests(manager, 3);
    const QNetworkRequest lyricRequest = manager.requestAt(2);
    QCOMPARE(lyricRequest.url().path(), QStringLiteral("/api/song/lyric/v1"));
    QUrlQuery lyricQuery(lyricRequest.url());
    QCOMPARE(lyricQuery.queryItemValue(QStringLiteral("id")), QStringLiteral("7"));
    for (const auto key : {"lv", "kv", "tv", "yv", "ytv", "yrv"})
        QCOMPARE(lyricQuery.queryItemValue(key), QStringLiteral("0"));
    QVERIFY(lyricRequest.rawHeader("User-Agent").startsWith("Mozilla/"));
    QCOMPARE(lyricRequest.rawHeader("Referer"), QByteArrayLiteral("https://music.163.com/"));

    manager.replyAt(2)->complete(QByteArrayLiteral(R"JSON({
        "lrc":{"version":1,"lyric":"[00:01.00]found it"},
        "yrc":{"lyric":"[1000,750](1000,500,0)found (1500,250,0)it"},
        "tlyric":{"lyric":"[00:01.00]找到了"}
    })JSON"));
    QTRY_VERIFY_WITH_TIMEOUT(lyrics.hasLyrics(), 1000);
    QCOMPARE(lyrics.provider(), QStringLiteral("NetEase"));
    QCOMPARE(lyrics.lyrics().first().toMap().value("translation").toString(), QStringLiteral("找到了"));
    const auto words = lyrics.lyrics().first().toMap().value("words").toList();
    QCOMPARE(words.size(), 2);
    QCOMPARE(words.last().toMap().value("start").toDouble(), 1.5);
    QCOMPARE(words.last().toMap().value("end").toDouble(), 1.75);
}

void LyricsTest::missingMetadataDoesNotRejectCandidates()
{
    const auto verify = [](const QString &artist, const QString &album, double duration,
                           const QString &candidateArtist, const QString &candidateAlbum,
                           double candidateDuration) {
        QTemporaryDir temporary;
        if (!temporary.isValid())
            return false;
        ScopedEnvironment cacheHome("XDG_CACHE_HOME");
        ScopedEnvironment dataHome("XDG_DATA_HOME");
        ScopedEnvironment localDirectory("CLAVIS_LYRICS_DIR");
        configureTemporaryPaths(temporary.path(), cacheHome, dataHome, localDirectory);

        FixtureNetworkAccessManager manager;
        manager.responder = [candidateArtist, candidateAlbum, candidateDuration](const QUrl &url, int) {
            if (url.host() == QStringLiteral("lrclib.net"))
                return QByteArrayLiteral(R"({"syncedLyrics":""})");

            if (url.path() == QStringLiteral("/api/search/get")) {
                QJsonArray artists;
                if (!candidateArtist.isEmpty())
                    artists.append(QJsonObject{{QStringLiteral("name"), candidateArtist}});
                QJsonObject song{
                    {QStringLiteral("id"), 1},
                    {QStringLiteral("name"), QStringLiteral("Title")},
                    {QStringLiteral("artists"), artists},
                };
                if (!candidateAlbum.isEmpty())
                    song.insert(QStringLiteral("album"),
                                QJsonObject{{QStringLiteral("name"), candidateAlbum}});
                if (candidateDuration > 0.0)
                    song.insert(QStringLiteral("dt"), candidateDuration * 1000.0);
                return QJsonDocument(QJsonObject{
                                         {QStringLiteral("result"),
                                          QJsonObject{
                                              {QStringLiteral("songs"), QJsonArray{song}},
                                          }},
                                     })
                    .toJson(QJsonDocument::Compact);
            }

            return QByteArrayLiteral(R"({"lrc":{"lyric":"[00:01.00]metadata match"}})");
        };

        Lyrics lyrics;
        lyrics.setNetworkAccessManager(&manager);
        lyrics.setTrack(artist, QStringLiteral("Title"), album, duration);
        QElapsedTimer waitTimer;
        waitTimer.start();
        while (!lyrics.hasLyrics() && waitTimer.elapsed() < 1000)
            QTest::qWait(10);
        return lyrics.provider() == QStringLiteral("NetEase");
    };

    QVERIFY(verify({}, {}, 0.0, {}, {}, 0.0));
    QVERIFY(verify(QStringLiteral("artist"), QStringLiteral("album"), 120.0, QStringLiteral("artist"), {},
                   120.0));
    QVERIFY(
        verify(QStringLiteral("artist"), {}, 120.0, QStringLiteral("artist"), QStringLiteral("album"), 0.0));
}

void LyricsTest::fallsBackToNetEaseWithScoring()
{
    QTemporaryDir temporary;
    QVERIFY(temporary.isValid());
    ScopedEnvironment cacheHome("XDG_CACHE_HOME");
    ScopedEnvironment dataHome("XDG_DATA_HOME");
    ScopedEnvironment localDirectory("CLAVIS_LYRICS_DIR");
    configureTemporaryPaths(temporary.path(), cacheHome, dataHome, localDirectory);

    FixtureNetworkAccessManager manager;
    manager.responder = [](const QUrl &url, int) {
        if (url.host() == QStringLiteral("lrclib.net"))
            return QByteArrayLiteral(R"({"syncedLyrics":""})");
        if (url.path() == QStringLiteral("/api/search/get")) {
            return QByteArray(R"JSON({"result":{"songs":[
                {"id":1,"name":"Title (Remix)","artists":[{"name":"artist"}],"album":{"name":"album"},"dt":120000},
                {"id":2,"name":"Title","artists":[{"name":"artist"}],"album":{"name":"album"},"dt":120000}
            ]}})JSON");
        }
        QUrlQuery query(url);
        if (query.queryItemValue(QStringLiteral("id")) == QStringLiteral("2"))
            return QByteArrayLiteral(R"({"lrc":{"lyric":"[00:02.00]best match"}})");
        return QByteArrayLiteral(R"({"lrc":{"lyric":""}})");
    };

    Lyrics lyrics;
    lyrics.setNetworkAccessManager(&manager);
    lyrics.setTrack(QStringLiteral("artist"), QStringLiteral("Title"), QStringLiteral("album"), 120.0);
    QTRY_VERIFY_WITH_TIMEOUT(lyrics.hasLyrics(), 1500);
    QCOMPARE(lyrics.provider(), QStringLiteral("NetEase"));
    QCOMPARE(lyrics.selectedCandidate().value(QStringLiteral("id")).toString(), QStringLiteral("2"));
    QVERIFY(lyrics.candidates().size() >= 2);
    QCOMPARE(lyrics.lyrics().first().toMap().value(QStringLiteral("text")).toString(),
             QStringLiteral("best match"));
}

void LyricsTest::lrclibNotFoundAndNetEaseNotFoundAreEmpty()
{
    QTemporaryDir temporary;
    QVERIFY(temporary.isValid());
    ScopedEnvironment cacheHome("XDG_CACHE_HOME");
    ScopedEnvironment dataHome("XDG_DATA_HOME");
    ScopedEnvironment localDirectory("CLAVIS_LYRICS_DIR");
    configureTemporaryPaths(temporary.path(), cacheHome, dataHome, localDirectory);

    FixtureNetworkAccessManager manager;
    manager.statusResponder = [](const QUrl &url, int) {
        return url.host() == QStringLiteral("lrclib.net") ? 404 : 200;
    };
    manager.responder = [](const QUrl &url, int) {
        if (url.path() == QStringLiteral("/api/search/get"))
            return QByteArrayLiteral(R"({"result":{"songs":[]}})");
        return QByteArrayLiteral("{}");
    };

    Lyrics lyrics;
    lyrics.setNetworkAccessManager(&manager);
    lyrics.setTrack(QStringLiteral("artist"), QStringLiteral("missing"));
    QTRY_COMPARE_WITH_TIMEOUT(lyrics.status(), QStringLiteral("empty"), 1500);
    QVERIFY(!lyrics.loading());
    QVERIFY(!lyrics.hasLyrics());
    QVERIFY(lyrics.error().isEmpty());
}

void LyricsTest::netEaseTransportFailureIsError()
{
    QTemporaryDir temporary;
    QVERIFY(temporary.isValid());
    ScopedEnvironment cacheHome("XDG_CACHE_HOME");
    ScopedEnvironment dataHome("XDG_DATA_HOME");
    ScopedEnvironment localDirectory("CLAVIS_LYRICS_DIR");
    configureTemporaryPaths(temporary.path(), cacheHome, dataHome, localDirectory);

    FixtureNetworkAccessManager manager;
    manager.errorResponder = [](const QUrl &, int) { return QNetworkReply::HostNotFoundError; };

    Lyrics lyrics;
    lyrics.setNetworkAccessManager(&manager);
    lyrics.setTrack(QStringLiteral("artist"), QStringLiteral("offline"));
    QTRY_COMPARE_WITH_TIMEOUT(lyrics.status(), QStringLiteral("error"), 1500);
    QVERIFY(!lyrics.loading());
    QVERIFY(!lyrics.error().isEmpty());
}

void LyricsTest::plainLyricsAreUnsynced()
{
    QTemporaryDir temporary;
    QVERIFY(temporary.isValid());
    ScopedEnvironment cacheHome("XDG_CACHE_HOME");
    ScopedEnvironment dataHome("XDG_DATA_HOME");
    ScopedEnvironment localDirectory("CLAVIS_LYRICS_DIR");
    configureTemporaryPaths(temporary.path(), cacheHome, dataHome, localDirectory);

    FixtureNetworkAccessManager manager;
    manager.responder = [](const QUrl &, int) {
        return QByteArrayLiteral(R"({"plainLyrics":"first line\nsecond line"})");
    };
    Lyrics lyrics;
    lyrics.setNetworkAccessManager(&manager);
    lyrics.setTrack(QStringLiteral("artist"), QStringLiteral("title"));
    QTRY_VERIFY_WITH_TIMEOUT(lyrics.hasLyrics(), 1000);
    QVERIFY(!lyrics.hasSynchronizedLyrics());
    QCOMPARE(lyrics.indexForTime(10.0), -1);
    QCOMPARE(lyrics.timeForIndex(0), -1.0);
    QCOMPARE(lyrics.status(), QStringLiteral("ready"));
}

void LyricsTest::reportsEmptyAndErrorStates()
{
    QTemporaryDir temporary;
    QVERIFY(temporary.isValid());
    ScopedEnvironment cacheHome("XDG_CACHE_HOME");
    ScopedEnvironment dataHome("XDG_DATA_HOME");
    ScopedEnvironment localDirectory("CLAVIS_LYRICS_DIR");
    configureTemporaryPaths(temporary.path(), cacheHome, dataHome, localDirectory);

    FixtureNetworkAccessManager emptyManager;
    emptyManager.responder = [](const QUrl &url, int) {
        if (url.host() == QStringLiteral("lrclib.net"))
            return QByteArrayLiteral(R"({"syncedLyrics":""})");
        return QByteArrayLiteral(R"({"result":{"songs":[]}})");
    };
    Lyrics emptyLyrics;
    emptyLyrics.setNetworkAccessManager(&emptyManager);
    emptyLyrics.setTrack(QStringLiteral("artist"), QStringLiteral("missing"));
    QTRY_COMPARE_WITH_TIMEOUT(emptyLyrics.status(), QStringLiteral("empty"), 1500);
    QVERIFY(!emptyLyrics.loading());
    QVERIFY(!emptyLyrics.hasLyrics());

    FixtureNetworkAccessManager errorManager;
    errorManager.responder = [](const QUrl &, int) { return QByteArrayLiteral("not json"); };
    Lyrics errorLyrics;
    errorLyrics.setNetworkAccessManager(&errorManager);
    errorLyrics.setTrack(QStringLiteral("artist"), QStringLiteral("broken"));
    QTRY_COMPARE_WITH_TIMEOUT(errorLyrics.status(), QStringLiteral("error"), 1500);
    QVERIFY(!errorLyrics.loading());
    QVERIFY(!errorLyrics.error().isEmpty());
}

void LyricsTest::deduplicatesSameTrackButRefreshes()
{
    QTemporaryDir temporary;
    QVERIFY(temporary.isValid());
    ScopedEnvironment cacheHome("XDG_CACHE_HOME");
    ScopedEnvironment dataHome("XDG_DATA_HOME");
    ScopedEnvironment localDirectory("CLAVIS_LYRICS_DIR");
    configureTemporaryPaths(temporary.path(), cacheHome, dataHome, localDirectory);

    FixtureNetworkAccessManager manager;
    manager.autoFinish = false;
    Lyrics lyrics;
    lyrics.setNetworkAccessManager(&manager);
    lyrics.setTrack(QStringLiteral("artist"), QStringLiteral("title"));
    waitForRequests(manager, 1);
    lyrics.setTrack(QStringLiteral("artist"), QStringLiteral("title"));
    QTest::qWait(120);
    QCOMPARE(manager.requests, 1);
    manager.replyAt(0)->complete(QByteArrayLiteral(R"({"syncedLyrics":"[00:01.00]first"})"));
    QTRY_VERIFY_WITH_TIMEOUT(lyrics.hasLyrics(), 1000);

    lyrics.refresh();
    waitForRequests(manager, 2);
    QVERIFY(lyrics.loading());
    manager.replyAt(1)->complete(QByteArrayLiteral(R"({"syncedLyrics":"[00:02.00]refreshed"})"));
    QTRY_VERIFY_WITH_TIMEOUT(lyrics.hasLyrics(), 1000);
    QCOMPARE(lyrics.lyrics().first().toMap().value(QStringLiteral("text")).toString(),
             QStringLiteral("refreshed"));
    QCOMPARE(manager.requests, 2);
}

void LyricsTest::staleReplyCannotReplaceTrack()
{
    QTemporaryDir temporary;
    QVERIFY(temporary.isValid());
    ScopedEnvironment cacheHome("XDG_CACHE_HOME");
    ScopedEnvironment dataHome("XDG_DATA_HOME");
    ScopedEnvironment localDirectory("CLAVIS_LYRICS_DIR");
    configureTemporaryPaths(temporary.path(), cacheHome, dataHome, localDirectory);

    FixtureNetworkAccessManager manager;
    manager.autoFinish = false;
    Lyrics lyrics;
    lyrics.setNetworkAccessManager(&manager);
    lyrics.setTrack(QStringLiteral("artist"), QStringLiteral("first"));
    waitForRequests(manager, 1);
    FixtureReply *firstReply = manager.replyAt(0);
    lyrics.setTrack(QStringLiteral("artist"), QStringLiteral("second"));
    firstReply->complete(QByteArrayLiteral(R"({"syncedLyrics":"[00:01.00]stale first"})"));
    waitForRequests(manager, 2);
    QVERIFY(manager.firstRequestAborted);
    manager.replyAt(1)->complete(QByteArrayLiteral(R"({"syncedLyrics":"[00:02.00]second"})"));
    QTRY_VERIFY_WITH_TIMEOUT(lyrics.hasLyrics(), 1000);
    QCOMPARE(lyrics.trackTitle(), QStringLiteral("second"));
    QCOMPARE(lyrics.lyrics().first().toMap().value(QStringLiteral("text")).toString(),
             QStringLiteral("second"));
}

void LyricsTest::rapidSwitchingAndClearTrackInvalidateReplies()
{
    QTemporaryDir temporary;
    QVERIFY(temporary.isValid());
    ScopedEnvironment cacheHome("XDG_CACHE_HOME");
    ScopedEnvironment dataHome("XDG_DATA_HOME");
    ScopedEnvironment localDirectory("CLAVIS_LYRICS_DIR");
    configureTemporaryPaths(temporary.path(), cacheHome, dataHome, localDirectory);

    FixtureNetworkAccessManager manager;
    manager.autoFinish = false;
    Lyrics lyrics;
    lyrics.setNetworkAccessManager(&manager);
    lyrics.setTrack(QStringLiteral("artist"), QStringLiteral("A"));
    waitForRequests(manager, 1);
    FixtureReply *firstReply = manager.replyAt(0);
    lyrics.setTrack(QStringLiteral("artist"), QStringLiteral("B"));
    firstReply->complete(QByteArrayLiteral(R"({"syncedLyrics":"[00:01.00]stale A"})"));
    waitForRequests(manager, 2);
    FixtureReply *secondReply = manager.replyAt(1);
    lyrics.setTrack(QStringLiteral("artist"), QStringLiteral("C"));
    secondReply->complete(QByteArrayLiteral(R"({"syncedLyrics":"[00:02.00]stale B"})"));
    waitForRequests(manager, 3);
    manager.replyAt(2)->complete(QByteArrayLiteral(R"({"syncedLyrics":"[00:03.00]C"})"));
    QTRY_VERIFY_WITH_TIMEOUT(lyrics.hasLyrics(), 1000);
    QCOMPARE(lyrics.trackTitle(), QStringLiteral("C"));
    QCOMPARE(lyrics.lyrics().first().toMap().value(QStringLiteral("text")).toString(), QStringLiteral("C"));

    lyrics.clearTrack();
    QCOMPARE(lyrics.status(), QStringLiteral("idle"));
    QVERIFY(!lyrics.loading());
    QVERIFY(!lyrics.hasLyrics());
    QVERIFY(lyrics.lyrics().isEmpty());
}

QTEST_MAIN(LyricsTest)

#include "lyrics_test.moc"
