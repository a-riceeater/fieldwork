#pragma once
// W0 adapter between QML and the core session: exposes infrequent data as properties and frames
// to the renderers. It holds no editing rules; selection, drag and commands live in Swift. In W2
// it is replaced by the generated adapters over ABI v2 (docs/WINDOWS_PLAN.md §6).

#include "fw/core.hpp"

#include <QColor>
#include <QElapsedTimer>
#include <QObject>
#include <QPointF>
#include <QString>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

#include <optional>
#include <vector>

namespace fw::models {

struct Checkpoint {
    bool xAxis;
    double position;
    QString label;
    int prominence; // 0 major, 1 minor, 2 hash
};

struct FieldInfo {
    QString name;
    double length = 0, width = 0, stepSize = 0.5715;
    bool football = false;
    std::vector<Checkpoint> checkpoints;
};

struct PerformerInfo {
    QString label;
    int colorIndex = 0;
    int symbol = 0;
    int section = 0;
};

struct RulerMark {
    double seconds;
    QString label;
};

struct BeatMark {
    double seconds;
    int measure, beat;
};

class EditorBridge : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Created by the application")
    Q_PROPERTY(QString title READ title NOTIFY documentChanged)
    Q_PROPERTY(int performerCount READ performerCount NOTIFY documentChanged)
    Q_PROPERTY(QVariantList sets READ sets NOTIFY documentChanged)
    Q_PROPERTY(QVariantList sections READ sections NOTIFY documentChanged)
    Q_PROPERTY(QString undoName READ undoName NOTIFY documentChanged)
    Q_PROPERTY(QString redoName READ redoName NOTIFY documentChanged)
    Q_PROPERTY(qulonglong revision READ revision NOTIFY documentChanged)
    Q_PROPERTY(double durationSeconds READ durationSeconds NOTIFY documentChanged)
    Q_PROPERTY(double totalPulses READ totalPulses NOTIFY documentChanged)
    Q_PROPERTY(int currentSet READ currentSet WRITE setCurrentSet NOTIFY currentSetChanged)
    Q_PROPERTY(double pulse READ pulse NOTIFY pulseChanged)
    Q_PROPERTY(double seconds READ seconds NOTIFY pulseChanged)
    Q_PROPERTY(int selectionCount READ selectionCount NOTIFY frameChanged)
    Q_PROPERTY(bool playing READ playing WRITE setPlaying NOTIFY playingChanged)
    Q_PROPERTY(QVariantList performers READ performerList NOTIFY documentChanged)
    Q_PROPERTY(QString movementName READ movementName NOTIFY documentChanged)
    Q_PROPERTY(bool countsMode READ countsMode NOTIFY documentChanged)
    Q_PROPERTY(bool hasAudio READ hasAudio NOTIFY documentChanged)
    Q_PROPERTY(QString audioStatus READ audioStatus NOTIFY documentChanged)
    Q_PROPERTY(int audioPins READ audioPins NOTIFY documentChanged)
    Q_PROPERTY(int warningCount READ warningCount NOTIFY documentChanged)
    Q_PROPERTY(double rate READ rate WRITE setRate NOTIFY rateChanged)

public:
    explicit EditorBridge(fw::Session session, QObject *parent = nullptr);

    QString title() const { return title_; }
    int performerCount() const { return int(performers_.size()); }
    QVariantList sets() const { return sets_; }
    QVariantList sections() const { return sections_; }
    QString undoName() const { return undo_; }
    QString redoName() const { return redo_; }
    qulonglong revision() const { return revision_; }
    double durationSeconds() const { return duration_; }
    double totalPulses() const { return totalPulses_; }
    int currentSet() const { return currentSet_; }
    void setCurrentSet(int index);
    double pulse() const { return pulse_; }
    double seconds() const { return seconds_; }
    int selectionCount() { frame(); return selectionCount_; }
    bool playing() const { return playing_; }
    void setPlaying(bool playing);
    QVariantList performerList() const { return performerList_; }
    QString movementName() const { return movement_; }
    bool countsMode() const { return countsMode_; }
    bool hasAudio() const { return hasAudio_; }
    QString audioStatus() const { return audioStatus_; }
    int audioPins() const { return audioPins_; }
    int warningCount() const { return warnings_; }
    double rate() const { return rate_; }
    void setRate(double rate);

    const std::vector<RulerMark> &rulerMarks() const { return rulerMarks_; }
    const std::vector<BeatMark> &beats() const { return beats_; }
    /// Audio pins on the movement's recording: seconds and their "m12 b1" position.
    const std::vector<RulerMark> &anchors() const { return anchors_; }
    /// Min/max pairs over the audio's length (decoded once), and that length in seconds.
    const std::vector<float> &waveform();
    double audioSeconds() const { return audioSeconds_; }

    const FieldInfo &field() const { return field_; }
    const std::vector<PerformerInfo> &performers() const { return performers_; }
    const std::vector<double> &setPulses() const { return setPulses_; }
    static QColor sectionColor(int index);

    /// Evaluated scene at the current pulse; re-evaluated only when something changed.
    const fw::FrameView &frame();
    /// Scene at an arbitrary pulse in separate storage (paths, ghosts). Valid until the next call
    /// with the same slot.
    fw::FrameView frameAt(double pulse, int slot);
    quint64 frameSerial() const { return frameSerial_; }

    /// Samples the playback clock; called once per rendered frame while playing.
    void tick();

    /// Pointer at world coordinates on the current set (FWX_POINTER_*); returns change bits.
    uint32_t pointer(uint32_t phase, QPointF world, uint32_t modifiers, double pickRadius);

    Q_INVOKABLE void undo();
    Q_INVOKABLE void redo();
    Q_INVOKABLE void seekSeconds(double seconds);
    Q_INVOKABLE QString secondsLabel(double seconds) const;
    /// "02:12.445", as the Mac's TimeFormat.clock.
    Q_INVOKABLE QString clockLabel(double seconds) const;
    /// "m178 b1" at a time, or "pre-roll" before the first beat.
    Q_INVOKABLE QString musicLabel(double seconds) const;
    /// "Set 61", or "6 counts · Set 80 → 81" partway through a move.
    Q_INVOKABLE QString moveCountLabel(double pulse, int places) const;
    Q_INVOKABLE void stepSet(int delta);

signals:
    void documentChanged();
    void currentSetChanged();
    void pulseChanged();
    void playingChanged();
    void frameChanged();
    void rateChanged();

private:
    void reloadInfo();
    void setPulse(double pulse, double seconds);
    void invalidateFrame();

    fw::Session session_;
    QString title_, undo_, redo_;
    qulonglong revision_ = 0;
    double duration_ = 0, totalPulses_ = 0;
    FieldInfo field_;
    std::vector<PerformerInfo> performers_;
    std::vector<double> setPulses_, setSeconds_;
    QVariantList sets_, sections_, performerList_;
    std::vector<QString> setLabels_;
    QString movement_, audioStatus_;
    bool countsMode_ = false, hasAudio_ = false, waveformLoaded_ = false;
    int audioPins_ = 0, warnings_ = 0;
    double rate_ = 1, audioSeconds_ = 0;
    std::vector<RulerMark> rulerMarks_;
    std::vector<BeatMark> beats_;
    std::vector<RulerMark> anchors_;
    std::vector<float> waveform_;
    int currentSet_ = 0;
    double pulse_ = 0, seconds_ = 0;
    int selectionCount_ = 0;

    bool playing_ = false;
    QElapsedTimer clock_; // W0 stand-in; the audio clock prototype replaces it
    double playStartSeconds_ = 0;

    std::vector<std::byte> storage_;
    std::vector<std::byte> slots_[2];
    std::optional<fw::FrameView> frame_;
    quint64 frameSerial_ = 0;
};

} // namespace fw::models
