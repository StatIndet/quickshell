#include "lyrics.h"

#include <QJsonArray>
#include <QRegularExpression>
#include <QXmlStreamReader>
#include <algorithm>
#include <cmath>

namespace {
// Mapping paths are data only: dotted keys or numeric array indices.
QJsonValue lookup(QJsonValue value, const QString &path)
{
    for (const auto &part : path.split('.', Qt::SkipEmptyParts)) {
        if (value.isArray()) {
            bool ok = false;
            int index = part.toInt(&ok);
            if (!ok || index < 0 || index >= value.toArray().size())
                return {};
            value = value.toArray().at(index);
        } else {
            value = value.toObject().value(part);
        }
    }
    return value;
}

QJsonValue field(const QJsonValue &object, const QVariantMap &settings, const QString &key,
                 const QStringList &defaults)
{
    const auto path = settings.value(key).toString().trimmed();
    if (!path.isEmpty())
        return lookup(object, path);
    for (const auto &name : defaults) {
        auto value = lookup(object, name);
        if (!value.isUndefined() && !value.isNull())
            return value;
    }
    return {};
}

double number(const QJsonValue &v, double factor)
{
    bool ok = false;
    const double n = v.toVariant().toDouble(&ok);
    return ok && std::isfinite(n) && n >= 0 && n * factor <= 2147483647 ? n * factor : -1;
}

QVariantList parseStructured(const QJsonArray &rows, const QVariantMap &settings, double shift)
{
    const double factor = settings.value("unit").toString() == "s" ? 1.0 : 0.001;
    const auto startOf = [&](const QJsonValue &v) {
        return number(field(v, settings, "start", {"startTime", "start", "time", "start_ms"}), factor);
    };
    const auto endOf = [&](const QJsonValue &v) {
        return number(field(v, settings, "end", {"endTime", "end", "end_ms"}), factor);
    };
    QVariantList result;
    if (rows.size() > 10000)
        return {};
    for (const auto &row : rows) {
        if (row.toObject().value("isBG").toBool())
            continue;
        double start = startOf(row);
        const double end = endOf(row);
        QString text = row.isString()
                           ? row.toString()
                           : field(row, settings, "text", {"text", "line", "lyric", "content"}).toString();
        const auto trans =
            field(row, settings, "translation", {"translation", "translatedLyric", "translatedText", "trans"})
                .toString();
        const auto parts = field(row, settings, "words", {"words", "segments", "syllables"}).toArray();
        QString joined;
        QVariantList words;
        bool valid = parts.size() <= 512;
        double previous = -1;
        for (qsizetype i = 0; i < parts.size(); ++i) {
            const auto part = parts.at(i);
            const QString word = field(part, settings, "word", {"word", "text", "content"}).toString();
            joined += word;
            const double begin = startOf(part);
            double finish = endOf(part);
            if (finish < 0)
                finish = i + 1 < parts.size() ? startOf(parts.at(i + 1)) : end;
            if (word.isEmpty() || begin < 0 || begin < previous || (finish >= 0 && finish < begin))
                valid = false;
            if (!valid)
                continue;
            previous = begin;
            if (start < 0 && i == 0)
                start = begin;
            words.append(QVariantMap{
                {"text", word}, {"start", begin + shift}, {"end", std::max(begin, finish) + shift}});
        }
        if (text.trimmed().isEmpty())
            text = joined;
        if (text.trimmed().isEmpty())
            continue;
        QVariantMap line{{"text", text.trimmed()}, {"time", start < 0 ? -1.0 : std::max(0.0, start + shift)}};
        if (end > start && start >= 0)
            line.insert("end", end + shift);
        if (!trans.trimmed().isEmpty())
            line.insert("translation", trans.trimmed());
        if (valid && words.size() > 1)
            line.insert("words", words);
        result.append(line);
    }
    return result;
}

double clockSeconds(QString value)
{
    if (value.isEmpty())
        return -1;
    if (value.endsWith("ms")) {
        value.chop(2);
        return number(value, 0.001);
    }
    if (value.endsWith('s'))
        value.chop(1);
    double seconds = 0;
    const auto parts = value.split(':');
    if (parts.size() > 3)
        return -1;
    for (const auto &part : parts) {
        double partTime = number(part, 1);
        if (partTime < 0)
            return -1;
        seconds = seconds * 60 + partTime;
    }
    return seconds;
}

// Read timed paragraphs and spans without resolving external XML resources.
QVariantList parseTtml(const QString &source)
{
    QXmlStreamReader xml(source);
    QJsonArray rows;
    while (!xml.atEnd()) {
        xml.readNext();
        if (xml.isDTD())
            return {};
        if (!xml.isStartElement() || xml.name() != u"p")
            continue;
        const auto attrs = xml.attributes();
        QJsonObject row{{"start", clockSeconds(attrs.value("begin").toString())},
                        {"end", clockSeconds(attrs.value("end").toString())}};
        QString text, translation;
        QJsonArray words;
        while (!xml.atEnd()) {
            xml.readNext();
            if (xml.isEndElement() && xml.name() == u"p")
                break;
            if (xml.isCharacters()) {
                const auto space = xml.text().toString();
                text += space;
                if (!words.isEmpty() && space.trimmed().isEmpty()) {
                    auto word = words.last().toObject();
                    word["word"] = word.value("word").toString() + space;
                    words[words.size() - 1] = word;
                }
            } else if (xml.isStartElement() && xml.name() == u"span") {
                const auto span = xml.attributes();
                QString role;
                for (const auto &a : span)
                    if (a.name() == u"role")
                        role = a.value().toString();
                const double start = clockSeconds(span.value("begin").toString());
                if (role.contains("translation")) {
                    translation += xml.readElementText(QXmlStreamReader::IncludeChildElements);
                } else if (role.contains("roman") || role == "x-bg") {
                    xml.skipCurrentElement();
                } else if (start >= 0) {
                    const auto word = xml.readElementText(QXmlStreamReader::IncludeChildElements);
                    text += word;
                    words.append(QJsonObject{{"word", word},
                                             {"start", start},
                                             {"end", clockSeconds(span.value("end").toString())}});
                }
            }
        }
        row["text"] = text;
        row["translation"] = translation;
        row["words"] = words;
        rows.append(row);
    }
    if (xml.hasError())
        return {};
    return parseStructured(rows, {{"unit", "s"}}, 0);
}
} // namespace

QVariantList Lyrics::parseHttp(const QByteArray &body, const QVariantMap &settings, QVariantMap &result) const
{
    QString text = QString::fromUtf8(body).trimmed();
    const QString requested = settings.value("format", "auto").toString();
    QString format = requested;
    QVariantList lines;
    if (text.isEmpty() || text.contains(QChar::Null))
        return {};
    static const QRegularExpression yrcHeader(QStringLiteral(R"((?:^|\n)\[\d+,\d+\]\(\d+,\d+,\d+\))"));
    const bool json =
        requested == "json" || (requested == "auto" && (text.startsWith('{') || text.startsWith('[')) &&
                                !yrcHeader.match(text).hasMatch() &&
                                !text.contains(QRegularExpression(R"(^\[(?:\d+:|[a-zA-Z]+:))")));
    if (json) {
        const auto document = QJsonDocument::fromJson(body);
        if (document.isNull())
            return {};
        const auto obj = document.object();
        const auto title = field(obj, {}, "", {"track.title", "title", "trackName"}).toString().trimmed();
        const auto artist = field(obj, {}, "", {"track.artist", "artist", "artistName"}).toString().trimmed();
        if ((!title.isEmpty() && !m_title.isEmpty() && title.compare(m_title, Qt::CaseInsensitive) != 0) ||
            (!artist.isEmpty() && !m_artist.isEmpty() && !m_artist.contains(artist, Qt::CaseInsensitive) &&
             !artist.contains(m_artist, Qt::CaseInsensitive))) {
            result["error"] = "mismatch";
            return {};
        }
        result["id"] = field(obj, {}, "", {"trackId", "track.id"}).toVariant().toString();
        const auto value = document.isArray()
                               ? QJsonValue(document.array())
                               : field(obj, settings, "path",
                                       {"syncedLyrics", "lyric", "lyrics", "lines", "data.lyrics",
                                        "data.lyric", "data.lines", "data", "plainLyrics"});
        if (value.isArray()) {
            const auto offset = field(obj, settings, "offset", {"lyricOffsetMs", "offsetMs", "offset"})
                                    .toVariant()
                                    .toDouble();
            const double factor = settings.value("unit").toString() == "s" &&
                                          (!settings.value("offset").toString().isEmpty() ||
                                           (!obj.contains("lyricOffsetMs") && !obj.contains("offsetMs")))
                                      ? 1
                                      : 0.001;
            lines = parseStructured(value.toArray(), settings, std::isfinite(offset) ? -offset * factor : 0);
            format = "JSON";
        } else if (value.isString()) {
            text = value.toString().trimmed();
            format = "auto";
        } else {
            return {};
        }
    }
    if (format != "JSON") {
        if (format == "auto") {
            if (text.startsWith('<'))
                format = "ttml";
            else if (yrcHeader.match(text).hasMatch())
                format = "yrc";
            else
                format = "lrc";
        }
        if (format == "ttml") {
            lines = parseTtml(text);
            format = "TTML";
        } else if (format == "yrc") {
            lines = parseTimeline({}, {{"yrc", text}});
            format = "YRC";
        } else if (format == "lrc" || format == "plain") {
            if (format == "plain") {
                for (const auto &line : text.split('\n', Qt::SkipEmptyParts))
                    if (!line.trimmed().isEmpty())
                        lines.append(QVariantMap{{"text", line.trimmed()}, {"time", -1.0}});
            } else {
                lines = parseLrc(text);
            }
            if (requested == "lrc" && quality(lines) < 2)
                return {};
            format = quality(lines) == 3 ? "Enhanced LRC" : quality(lines) == 2 ? "LRC" : "TXT";
        }
    }
    std::stable_sort(lines.begin(), lines.end(), [](const QVariant &left, const QVariant &right) {
        double a = left.toMap().value("time").toDouble(), b = right.toMap().value("time").toDouble();
        return a >= 0 && (b < 0 || a < b);
    });
    int words = 0, translations = 0;
    for (const auto &v : lines) {
        const auto line = v.toMap();
        words += line.value("words").toList().size();
        translations += !line.value("translation").toString().isEmpty();
    }
    result["format"] = format;
    result["timing"] = quality(lines);
    result["lines"] = lines.size();
    result["words"] = words;
    result["translations"] = translations;
    return lines;
}
