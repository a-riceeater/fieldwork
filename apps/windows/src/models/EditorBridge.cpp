#include "EditorBridge.hpp"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>

#include <algorithm>
#include <array>
#include <cmath>

namespace fw::models {

EditorBridge::EditorBridge(fw::Session session, QObject *parent) : QObject(parent), session_(std::move(session)) {
    reloadInfo();
    setCurrentSet(0);
}

QColor EditorBridge::sectionColor(int index) {
    // design/tokens.json sectionPalette; generated into Tokens.qml and C++ in W3.
    static const std::array<QColor, 10> palette = {
        QColor(0x82A7FF), QColor(0xFFC46A), QColor(0x7FD6B4), QColor(0xF29CC6), QColor(0xB8A6FF),
        QColor(0xFF9F7A), QColor(0x9FD4FF), QColor(0xE4E07C), QColor(0xC3C8D4), QColor(0x8EE08E)};
    return palette[size_t(((index % 10) + 10) % 10)];
}

void EditorBridge::reloadInfo() {
    const auto json = QJsonDocument::fromJson(QByteArray::fromStdString(session_.info())).object();
    title_ = json.value("title").toString();
    revision_ = qulonglong(json.value("revision").toDouble());
    undo_ = json.value("undo").toString();
    redo_ = json.value("redo").toString();
    duration_ = json.value("durationSeconds").toDouble();
    totalPulses_ = json.value("totalPulses").toDouble();

    const auto field = json.value("field").toObject();
    field_.name = field.value("name").toString();
    field_.length = field.value("length").toDouble();
    field_.width = field.value("width").toDouble();
    field_.stepSize = field.value("stepSize").toDouble();
    field_.football = field_.name.contains("football", Qt::CaseInsensitive);
    field_.checkpoints.clear();
    for (const auto &value : field.value("checkpoints").toArray()) {
        const auto o = value.toObject();
        const auto prominence = o.value("prominence").toString();
        field_.checkpoints.push_back({o.value("axis").toString() == "x", o.value("position").toDouble(), o.value("label").toString(),
                                      prominence == "major" ? 0 : prominence == "minor" ? 1 : 2});
    }

    performers_.clear();
    std::vector<int> counts(size_t(json.value("sections").toArray().size()), 0);
    for (const auto &value : json.value("performers").toArray()) {
        const auto o = value.toObject();
        const int section = o.value("section").toInt();
        performers_.push_back({o.value("label").toString(), o.value("colorIndex").toInt(), o.value("symbol").toInt(), section});
        if (section >= 0 && size_t(section) < counts.size()) ++counts[size_t(section)];
    }
    sections_.clear();
    int index = 0;
    for (const auto &value : json.value("sections").toArray()) {
        const auto o = value.toObject();
        sections_.append(QVariantMap{{"name", o.value("name").toString()}, {"prefix", o.value("prefix").toString()},
                                     {"colorIndex", o.value("colorIndex").toInt()}, {"count", counts[size_t(index++)]}});
    }

    performerList_.clear();
    for (const auto &p : performers_)
        performerList_.append(QVariantMap{{"label", p.label}, {"colorIndex", p.colorIndex}, {"symbol", p.symbol}, {"section", p.section}});

    movement_ = json.value("movement").toString();
    countsMode_ = json.value("countingMode").toString() == QLatin1String("counts");
    audioPins_ = json.value("audioPins").toInt();
    warnings_ = json.value("warnings").toInt();
    const auto audio = json.value("audio");
    hasAudio_ = audio.isObject();
    if (hasAudio_) {
        const auto a = audio.toObject();
        audioSeconds_ = a.value("seconds").toDouble();
        audioStatus_ = a.value("embedded").toBool()
            ? QStringLiteral("%1 · %2 · %3 Hz").arg(a.value("name").toString(), clockLabel(audioSeconds_)).arg(qint64(a.value("sampleRate").toDouble()))
            : QStringLiteral("Audio missing");
    } else {
        audioSeconds_ = 0;
        audioStatus_ = QStringLiteral("No audio");
    }
    rulerMarks_.clear();
    for (const auto &value : json.value("rulerMarks").toArray()) {
        const auto pair = value.toArray();
        rulerMarks_.push_back({pair.at(0).toDouble(), pair.at(1).toString()});
    }
    anchors_.clear();
    for (const auto &value : json.value("anchors").toArray()) {
        const auto pair = value.toArray();
        anchors_.push_back({pair.at(0).toDouble(), pair.at(1).toString()});
    }
    beats_.clear();
    for (const auto &value : json.value("beats").toArray()) {
        const auto b = value.toArray();
        beats_.push_back({b.at(0).toDouble(), b.at(1).toInt(), b.at(2).toInt()});
    }

    setPulses_.clear();
    setSeconds_.clear();
    setLabels_.clear();
    sets_.clear();
    const auto number = [](double v) {
        return std::abs(v - std::round(v)) < 1e-9 ? QString::number(qint64(std::llround(v))) : QString::number(v, 'f', 2);
    };
    for (const auto &value : json.value("sets").toArray()) {
        const auto o = value.toObject();
        const bool preset = setPulses_.empty();
        setPulses_.push_back(o.value("pulse").toDouble());
        setSeconds_.push_back(o.value("seconds").toDouble());
        setLabels_.push_back(o.value("label").toString());
        const QString music = o.value("music").toString();
        const double moveCounts = o.value("moveCounts").toDouble();
        // The Mac navigator's detail line (SetRow.detail).
        QString detail;
        const QString move = number(moveCounts) + QStringLiteral(" counts");
        if (countsMode_) {
            QStringList parts = preset ? QStringList{QStringLiteral("Preset"), music}
                                       : QStringList{QStringLiteral("Count ") + number(o.value("arrivalCount").toDouble()), move, music};
            parts.removeAll(QString());
            detail = parts.join(QStringLiteral(" · "));
        } else if (preset) {
            detail = music.isEmpty() ? QStringLiteral("Preset · count 0") : QStringLiteral("Preset · count 0 · ") + music;
        } else {
            detail = music.isEmpty() ? QStringLiteral("Move ") + move : QStringLiteral("Arrival %1 · move %2").arg(music, move);
        }
        QVariantMap row{{"label", setLabels_.back()}, {"pulse", setPulses_.back()}, {"seconds", setSeconds_.back()},
                        {"rehearsalMark", o.value("rehearsalMark").toString()}, {"measureMarker", o.value("measureMarker").toString()},
                        {"music", music}, {"moveCounts", moveCounts}, {"arrivalCount", o.value("arrivalCount").toDouble()},
                        {"hasNotes", o.value("hasNotes").toBool()}, {"detail", detail}, {"preset", preset},
                        {"clock", clockLabel(setSeconds_.back())}};
        if (o.contains("tempoLow")) {
            row.insert("tempoLow", o.value("tempoLow").toDouble());
            row.insert("tempoHigh", o.value("tempoHigh").toDouble());
        }
        sets_.append(row);
    }
    emit documentChanged();
}

void EditorBridge::setCurrentSet(int index) {
    if (index < 0 || index >= int(setPulses_.size())) return;
    const double pulse = session_.setCurrent(index);
    const bool changed = index != currentSet_;
    currentSet_ = index;
    setPulse(pulse, setSeconds_[size_t(index)]);
    if (changed) emit currentSetChanged();
}

void EditorBridge::setPulse(double pulse, double seconds) {
    if (pulse == pulse_ && seconds == seconds_) return;
    pulse_ = pulse;
    seconds_ = seconds;
    invalidateFrame();
    emit pulseChanged();
}

void EditorBridge::invalidateFrame() {
    frame_.reset();
    ++frameSerial_;
    emit frameChanged();
}

const fw::FrameView &EditorBridge::frame() {
    if (!frame_) {
        frame_ = session_.frame(pulse_, storage_);
        int selected = 0;
        for (const auto &p : frame_->performers) selected += (p.flags & FWX_PERFORMER_SELECTED) ? 1 : 0;
        selectionCount_ = selected;
    }
    return *frame_;
}

fw::FrameView EditorBridge::frameAt(double pulse, int slot) { return session_.frame(pulse, slots_[slot & 1]); }

void EditorBridge::setPlaying(bool playing) {
    if (playing == playing_) return;
    playing_ = playing;
    if (playing_) {
        if (seconds_ >= duration_ - 1e-6) seconds_ = 0;
        playStartSeconds_ = seconds_;
        clock_.start();
    } else {
        // Pointer edits apply to the set at or before the playhead.
        const auto it = std::upper_bound(setPulses_.begin(), setPulses_.end(), pulse_ + 1e-9);
        const int index = int(std::max<ptrdiff_t>(0, (it - setPulses_.begin()) - 1));
        if (index != currentSet_) {
            currentSet_ = index;
            session_.setCurrent(index);
            emit currentSetChanged();
        }
    }
    emit playingChanged();
}

void EditorBridge::tick() {
    if (!playing_) return;
    double seconds = playStartSeconds_ + rate_ * clock_.nsecsElapsed() / 1e9;
    if (seconds >= duration_) {
        seconds = duration_;
        setPulse(session_.locate(seconds), seconds);
        setPlaying(false);
        return;
    }
    setPulse(session_.locate(seconds), seconds);
}

void EditorBridge::seekSeconds(double seconds) {
    seconds = std::clamp(seconds, 0.0, duration_);
    if (playing_) {
        playStartSeconds_ = seconds;
        clock_.restart();
    }
    setPulse(session_.locate(seconds), seconds);
}

QString EditorBridge::clockLabel(double seconds) const {
    const qint64 millis = std::llround(std::abs(seconds) * 1000);
    return QStringLiteral("%1%2:%3.%4")
        .arg(seconds < 0 ? QStringLiteral("-") : QString())
        .arg(millis / 60000, 2, 10, QLatin1Char('0'))
        .arg((millis / 1000) % 60, 2, 10, QLatin1Char('0'))
        .arg(millis % 1000, 3, 10, QLatin1Char('0'));
}

QString EditorBridge::musicLabel(double seconds) const {
    if (beats_.empty()) return {};
    if (seconds < beats_.front().seconds - 1e-6) return QStringLiteral("pre-roll");
    const auto it = std::upper_bound(beats_.begin(), beats_.end(), seconds + 1e-6, [](double t, const BeatMark &b) { return t < b.seconds; });
    const auto &b = *(it - 1);
    return QStringLiteral("m%1 b%2").arg(b.measure).arg(b.beat);
}

QString EditorBridge::moveCountLabel(double pulse, int places) const {
    if (setPulses_.empty()) return {};
    const auto it = std::upper_bound(setPulses_.begin(), setPulses_.end(), pulse + 1e-9);
    const size_t index = size_t(std::max<ptrdiff_t>(0, (it - setPulses_.begin()) - 1));
    const QString from = setLabels_[index];
    if (index + 1 >= setPulses_.size() || pulse <= setPulses_[index] + 1e-9) return QStringLiteral("Set ") + from;
    const double count = std::min(std::max(0.0, pulse - setPulses_[index]) + 1, setPulses_[index + 1] - setPulses_[index]);
    QString text = QString::number(count, 'f', places);
    if (text.contains(QLatin1Char('.'))) {
        while (text.endsWith(QLatin1Char('0'))) text.chop(1);
        if (text.endsWith(QLatin1Char('.'))) text.chop(1);
    }
    return QStringLiteral("%1 %2 · Set %3 → %4").arg(text, text == QLatin1String("1") ? QStringLiteral("count") : QStringLiteral("counts"), from,
                                                     setLabels_[index + 1]);
}

void EditorBridge::stepSet(int delta) {
    if (playing_) setPlaying(false);
    setCurrentSet(std::clamp(currentSet_ + delta, 0, int(setPulses_.size()) - 1));
}

void EditorBridge::setRate(double rate) {
    if (rate == rate_ || rate <= 0) return;
    if (playing_) {
        playStartSeconds_ = seconds_;
        clock_.restart();
    }
    rate_ = rate;
    emit rateChanged();
}

const std::vector<float> &EditorBridge::waveform() {
    if (!waveformLoaded_) {
        waveformLoaded_ = true;
        try {
            waveform_ = session_.waveform(8192);
        } catch (const fw::Error &) {
            waveform_.clear();
        }
    }
    return waveform_;
}

QString EditorBridge::secondsLabel(double seconds) const {
    const int tenths = int(std::floor(seconds * 10 + 1e-6));
    return QStringLiteral("%1:%2.%3").arg(tenths / 600).arg((tenths / 10) % 60, 2, 10, QLatin1Char('0')).arg(tenths % 10);
}

uint32_t EditorBridge::pointer(uint32_t phase, QPointF world, uint32_t modifiers, double pickRadius) {
    if (playing_) return 0;
    uint32_t changes = 0;
    try {
        changes = session_.pointer(phase, world.x(), world.y(), modifiers, pickRadius);
    } catch (const fw::Error &) {
        return 0;
    }
    if (changes & FWX_CHANGED_DOCUMENT) reloadInfo();
    if (changes) invalidateFrame();
    return changes;
}

void EditorBridge::undo() {
    try {
        session_.dispatch(R"({"type":"undo"})");
    } catch (const fw::Error &) {
        return;
    }
    reloadInfo();
    invalidateFrame();
}

void EditorBridge::redo() {
    try {
        session_.dispatch(R"({"type":"redo"})");
    } catch (const fw::Error &) {
        return;
    }
    reloadInfo();
    invalidateFrame();
}

} // namespace fw::models
