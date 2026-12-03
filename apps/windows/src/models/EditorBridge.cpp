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
        performers_.push_back({o.value("label").toString(), o.value("colorIndex").toInt(), o.value("symbol").toInt()});
        const int section = o.value("section").toInt();
        if (section >= 0 && size_t(section) < counts.size()) ++counts[size_t(section)];
    }
    sections_.clear();
    int index = 0;
    for (const auto &value : json.value("sections").toArray()) {
        const auto o = value.toObject();
        sections_.append(QVariantMap{{"name", o.value("name").toString()}, {"prefix", o.value("prefix").toString()},
                                     {"colorIndex", o.value("colorIndex").toInt()}, {"count", counts[size_t(index++)]}});
    }

    setPulses_.clear();
    setSeconds_.clear();
    sets_.clear();
    for (const auto &value : json.value("sets").toArray()) {
        const auto o = value.toObject();
        setPulses_.push_back(o.value("pulse").toDouble());
        setSeconds_.push_back(o.value("seconds").toDouble());
        sets_.append(QVariantMap{{"label", o.value("label").toString()}, {"pulse", setPulses_.back()}, {"seconds", setSeconds_.back()}});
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
    double seconds = playStartSeconds_ + clock_.nsecsElapsed() / 1e9;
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
