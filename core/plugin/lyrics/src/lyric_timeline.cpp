#include "lyrics.h"

#include <QRegularExpression>
#include <QTextBoundaryFinder>
#include <algorithm>
#include <cmath>
#include <yaml-cpp/yaml.h>

namespace {

double fractionalSeconds(const QString &fraction)
{
    if (fraction.isEmpty())
        return 0.0;

    bool ok = false;
    const int value = fraction.toInt(&ok);
    if (!ok)
        return 0.0;
    if (fraction.size() == 1)
        return value / 10.0;
    if (fraction.size() == 2)
        return value / 100.0;
    return value / 1000.0;
}

bool isMetadataLine(const QString &line)
{
    static const QRegularExpression metadata(QStringLiteral(R"(^\[(?:ar|ti|al|by|re|ve|offset)\s*:)"),
                                             QRegularExpression::CaseInsensitiveOption);
    return metadata.match(line.trimmed()).hasMatch();
}

bool looksLikeMalformedTimestamp(const QString &line)
{
    static const QRegularExpression malformed(QStringLiteral(R"(^\[\d+\s*:[^\]]+\])"));
    return malformed.match(line.trimmed()).hasMatch();
}

double timestamp(const QRegularExpressionMatch &match)
{
    return match.captured(1).toDouble() * 60.0 + match.captured(2).toDouble() +
           fractionalSeconds(match.captured(3));
}

struct Word {
    QString text;
    double start;
    double end = -1.0;
};

// Both formats use absolute positions. Never invent evenly spaced words for a line.
QVariantList timedWords(const QList<Word> &words, double shift, double lineEnd)
{
    QVariantList result;
    for (qsizetype i = 0; i < words.size(); ++i) {
        const Word &word = words[i];
        if (word.start < 0 || !std::isfinite(word.start) || (i && words[i - 1].start > word.start))
            return {};
        double end = word.end;
        if (end < 0)
            end = i + 1 < words.size() ? words[i + 1].start : lineEnd;
        if (end >= 0 && end < word.start)
            return {};
        result.append(QVariantMap{{QStringLiteral("text"), word.text},
                                  {QStringLiteral("start"), word.start + shift},
                                  {QStringLiteral("end"), std::max(end, word.start) + shift}});
    }
    return result;
}

QList<Word> enhancedWords(const QString &line, double start)
{
    static const QRegularExpression tag(QStringLiteral(R"(<(\d+):(\d{1,2})(?:[\.:](\d{1,3}))?>)"));
    QList<Word> words;
    auto tags = tag.globalMatch(line);
    qsizetype cursor = 0;
    while (tags.hasNext()) {
        const auto match = tags.next();
        const double next = timestamp(match);
        if (match.capturedStart() > cursor)
            words.append({line.mid(cursor, match.capturedStart() - cursor), start, next});
        cursor = match.capturedEnd();
        start = next;
    }
    if (cursor && cursor < line.size())
        words.append({line.mid(cursor), start});
    return words;
}

QVariantList parseYrc(const QString &source, double shift)
{
    // YRC stores line and syllable starts in absolute milliseconds, followed by durations.
    static const QRegularExpression header(QStringLiteral(R"(^\[(\d+),\d+\])"));
    static const QRegularExpression token(QStringLiteral(R"(\((\d+),(\d+),\d+\))"));
    QVariantList lines;
    for (const QString &line : source.split(QLatin1Char('\n'), Qt::SkipEmptyParts)) {
        const auto time = header.match(line);
        if (!time.hasMatch())
            continue;
        auto tokens = token.globalMatch(line, time.capturedEnd());
        QList<Word> words;
        QString text;
        while (tokens.hasNext()) {
            const auto match = tokens.next();
            const auto end = tokens.hasNext() ? tokens.peekNext().capturedStart() : line.size();
            const auto part = line.mid(match.capturedEnd(), end - match.capturedEnd());
            const double start = match.captured(1).toDouble() / 1000.0;
            text += part;
            words.append({part, start, start + match.captured(2).toDouble() / 1000.0});
        }
        if (text.trimmed().isEmpty())
            continue;
        const double start = time.captured(1).toDouble() / 1000.0 + shift;
        lines.append(QVariantMap{{QStringLiteral("time"), std::max(0.0, start)},
                                 {QStringLiteral("text"), text.trimmed()},
                                 {QStringLiteral("words"), timedWords(words, shift, -1)}});
    }
    return lines;
}

QVariantList parseLyricsfile(const QString &source, double shift)
{
    if (source.isEmpty() || source.size() > 1024 * 1024)
        return {};

    QVariantList result;
    try {
        const auto document = YAML::Load(source.toStdString());
        const auto lines = document["lines"];
        if (!lines.IsSequence() || lines.size() > 10000)
            return {};
        for (const auto &line : lines) {
            const int start = line["start_ms"].as<int>(-1);
            const QString text = QString::fromStdString(line["text"].as<std::string>(""));
            if (start < 0)
                return {};
            if (text.trimmed().isEmpty())
                continue;
            QVariantMap entry{{QStringLiteral("time"), std::max(0.0, start / 1000.0 + shift)},
                              {QStringLiteral("text"), text}};
            const auto segments = line["words"];
            if (segments && segments.IsSequence() && segments.size() <= 512) {
                QList<Word> words;
                QString joined;
                for (const auto &segment : segments) {
                    const QString part = QString::fromStdString(segment["text"].as<std::string>(""));
                    joined += part;
                    words.append({part, segment["start_ms"].as<int>(-1) / 1000.0,
                                  segment["end_ms"].as<int>(-1) / 1000.0});
                }
                if (joined == text) {
                    const auto timing = timedWords(words, shift, line["end_ms"].as<int>(-1) / 1000.0);
                    if (!timing.isEmpty())
                        entry.insert(QStringLiteral("words"), timing);
                }
            }
            result.append(entry);
        }
    } catch (const YAML::Exception &) {
        // The ordinary syncedLyrics in the same response remains usable.
        return {};
    }
    return result;
}

double lineTime(const QVariant &line) { return line.toMap().value(QStringLiteral("time"), -1.0).toDouble(); }

void sortLines(QVariantList &lines)
{
    std::stable_sort(lines.begin(), lines.end(), [](const QVariant &left, const QVariant &right) {
        const double a = lineTime(left);
        const double b = lineTime(right);
        return a >= 0.0 && (b < 0.0 || a < b);
    });
}

} // namespace

QVariantList Lyrics::parseLrc(const QString &text, double offsetMs) const
{
    QVariantList result;
    if (text.trimmed().isEmpty())
        return result;

    double fileOffsetMs = 0.0;
    static const QRegularExpression offsetExpression(
        QStringLiteral(R"(\[offset\s*:\s*([+-]?\d+(?:\.\d+)?)\])"),
        QRegularExpression::CaseInsensitiveOption);
    const QRegularExpressionMatch offsetMatch = offsetExpression.match(text);
    if (offsetMatch.hasMatch())
        fileOffsetMs = offsetMatch.captured(1).toDouble();

    static const QRegularExpression timestampExpression(
        QStringLiteral(R"(\[(\d+):(\d{1,2})(?:[\.:](\d{1,3}))?\])"));
    const QStringList lines = text.split(QRegularExpression(QStringLiteral("\\r?\\n")));
    for (const QString &line : lines) {
        QList<double> timestamps;
        QRegularExpressionMatchIterator iterator = timestampExpression.globalMatch(line);
        while (iterator.hasNext()) {
            const QRegularExpressionMatch match = iterator.next();
            timestamps.append(timestamp(match));
        }

        // Remove every timestamp from the original line in one operation.
        // This keeps match offsets valid for multi-timestamp lines.
        QString lyricText = line;
        lyricText.replace(timestampExpression, QString());
        lyricText = lyricText.trimmed();

        if (!timestamps.isEmpty()) {
            if (lyricText.isEmpty())
                continue;
            const auto words = enhancedWords(lyricText, timestamps.first());
            if (!words.isEmpty()) {
                lyricText.clear();
                for (const Word &word : words)
                    lyricText += word.text;
                lyricText = lyricText.trimmed();
                if (lyricText.isEmpty())
                    continue;
            }
            const double offset = (fileOffsetMs + offsetMs) / 1000.0;
            for (const double time : timestamps) {
                QVariantMap entry{{QStringLiteral("time"), std::max(0.0, time + offset)},
                                  {QStringLiteral("text"), lyricText}};
                const auto timing = timedWords(words, offset + time - timestamps.first(), -1);
                if (!timing.isEmpty())
                    entry.insert(QStringLiteral("words"), timing);
                result.append(entry);
            }
            continue;
        }

        const QString trimmed = line.trimmed();
        if (lyricText.isEmpty() || isMetadataLine(trimmed) || looksLikeMalformedTimestamp(trimmed))
            continue;
        result.append(QVariantMap{{QStringLiteral("time"), -1.0}, {QStringLiteral("text"), lyricText}});
    }

    sortLines(result);
    return result;
}

QVariantList Lyrics::parseTimeline(const QString &raw, const QVariantMap &candidate) const
{
    const double shift = 0;
    const QString yrc = candidate.value(QStringLiteral("yrc")).toString();
    auto lines = yrc.isEmpty()
                     ? parseLyricsfile(candidate.value(QStringLiteral("lyricsfile")).toString(), shift)
                     : parseYrc(yrc, shift);
    if (lines.isEmpty())
        lines = parseLrc(raw);
    else
        sortLines(lines);

    const auto translations = parseLrc(candidate.value(QStringLiteral("translatedLyrics")).toString());
    if (translations.isEmpty())
        return lines;

    // Translations can omit whole lines. Match nearby timestamps once, never by row number.
    constexpr double tolerance = 0.25;
    qsizetype index = 0;
    for (auto &line : lines) {
        const double time = lineTime(line);
        if (time < 0 || index == translations.size())
            break;
        while (index + 1 < translations.size() && std::abs(lineTime(translations[index + 1]) - time) <
                                                      std::abs(lineTime(translations[index]) - time))
            ++index;
        if (std::abs(lineTime(translations[index]) - time) > tolerance)
            continue;
        const auto translation = translations[index++].toMap().value(QStringLiteral("text")).toString();
        auto entry = line.toMap();
        if (translation != entry.value(QStringLiteral("text")).toString()) {
            entry.insert(QStringLiteral("translation"), translation);
            line = entry;
        }
    }
    return lines;
}

int Lyrics::quality(const QVariantList &lines)
{
    int rank = 0;
    for (const auto &value : lines) {
        const auto line = value.toMap();
        if (line.value("time", -1).toDouble() < 0) {
            rank = std::max(rank, 1);
            continue;
        }
        rank = 2;
        if (!line.value("words").toList().isEmpty())
            return 3;
    }
    return rank;
}

namespace {
QVariantList simulateWords(const QString &text, double start, double end)
{
    // Grapheme boundaries preserve combining characters, emoji and surrogate pairs.
    QTextBoundaryFinder finder(QTextBoundaryFinder::Grapheme, text);
    QList<qsizetype> boundaries{0};
    for (auto pos = finder.toNextBoundary(); pos >= 0; pos = finder.toNextBoundary()) {
        boundaries.append(pos);
        if (boundaries.size() > 513)
            return {};
    }
    QVariantList result;
    const int count = boundaries.size() - 1;
    for (int i = 0; i < count; ++i) {
        result.append(QVariantMap{{"text", text.mid(boundaries[i], boundaries[i + 1] - boundaries[i])},
                                  {"start", start + (end - start) * i / count},
                                  {"end", start + (end - start) * (i + 1) / count}});
    }
    return result;
}
} // namespace

void Lyrics::rebuildTimelineFromSource()
{
    const bool simulate = m_http.value("simulate").toBool();
    const double shift = m_offsetMs / 1000.0;
    m_lyrics = m_original;
    m_syncedCount = 0;
    for (qsizetype i = 0; i < m_original.size(); ++i) {
        const double start = lineTime(m_original[i]);
        if (start < 0)
            break;
        ++m_syncedCount;
        if (!simulate && shift == 0)
            continue;
        auto line = m_original[i].toMap();
        line["time"] = std::max(0.0, start + shift);
        auto words = line.value("words").toList();
        if (words.isEmpty() && simulate) {
            double end = line.value("end", -1).toDouble();
            if (end <= start && i + 1 < m_original.size())
                end = lineTime(m_original[i + 1]);
            if (end < 0)
                end = m_duration;
            if (end > start)
                words = simulateWords(line.value("text").toString(), start, end);
        }
        if (shift != 0) {
            for (auto &value : words) {
                auto word = value.toMap();
                word["start"] = word.value("start").toDouble() + shift;
                word["end"] = word.value("end").toDouble() + shift;
                value = word;
            }
            if (line.contains("end"))
                line["end"] = line.value("end").toDouble() + shift;
        }
        if (!words.isEmpty())
            line["words"] = words;
        m_lyrics[i] = line;
    }
    setHasLyrics(!m_lyrics.isEmpty());
    setHasSynchronizedLyrics(m_syncedCount > 0);
    emit lyricsChanged();
}
