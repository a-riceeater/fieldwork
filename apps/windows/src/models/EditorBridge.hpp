#pragma once
// Adapter between QML and one ABI v2 editor (docs/WINDOWS_PLAN.md §6). It holds no editing rules:
// QML sends intents, the shared Swift editor applies them, and the returned change masks say which
// state parts to re-read. Frames go to the renderers; arrangement jobs run on the thread pool.

#include "fw/core.hpp"

#include <QColor>
#include <QObject>
#include <QPointF>
#include <QSizeF>
#include <QString>
#include <QUrl>
#include <QVariantList>
#include <QJsonObject>
#include <QtQml/qqmlregistration.h>

#include <memory>
#include <optional>
#include <vector>

namespace fw::audio {
class AudioPlayer;
}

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
    /// The show's field: name, preset, length, width, stepSize (Project Settings).
    Q_PROPERTY(QVariantMap fieldInfo READ fieldInfo NOTIFY documentChanged)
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
    Q_PROPERTY(QString audioStatus READ audioStatus NOTIFY editorStateChanged)
    Q_PROPERTY(int audioPins READ audioPins NOTIFY documentChanged)
    Q_PROPERTY(int warningCount READ warningCount NOTIFY documentChanged)
    Q_PROPERTY(double rate READ rate WRITE setRate NOTIFY rateChanged)
    // Editor state (toolbar, inspector, status and alert parts).
    Q_PROPERTY(QVariantMap toolbar READ toolbar NOTIFY editorStateChanged)
    Q_PROPERTY(QVariantMap inspector READ inspector NOTIFY editorStateChanged)
    /// Inspector contexts (FW_PART_CONTEXT): note, performer, group, forms, path, timing, issues.
    Q_PROPERTY(QVariantMap context READ context NOTIFY editorStateChanged)
    Q_PROPERTY(QVariantList selection READ selection NOTIFY editorStateChanged)
    Q_PROPERTY(bool editable READ editable NOTIFY editorStateChanged)
    Q_PROPERTY(QString statusMessage READ statusMessage NOTIFY editorStateChanged)
    Q_PROPERTY(bool arranging READ arranging NOTIFY editorStateChanged)
    Q_PROPERTY(bool dirty READ dirty NOTIFY editorStateChanged)
    Q_PROPERTY(QVariantMap alerts READ alerts NOTIFY editorStateChanged)
    Q_PROPERTY(QVariantMap tour READ tour NOTIFY editorStateChanged)
    Q_PROPERTY(QString readOnlyReason READ readOnlyReason NOTIFY editorStateChanged)
    Q_PROPERTY(QString recoveredBanner READ recoveredBanner NOTIFY editorStateChanged)
    Q_PROPERTY(QString fitMode READ fitMode NOTIFY documentChanged)
    // The canvas (shared CanvasInteraction): the curve tool's Finish / Cancel controls.
    Q_PROPERTY(bool curveControls READ curveControls NOTIFY canvasViewChanged)
    Q_PROPERTY(int curvePoints READ curvePoints NOTIFY canvasViewChanged)

public:
    explicit EditorBridge(fw::Editor editor, QObject *parent = nullptr);
    ~EditorBridge() override;

    /// The editor, for the document controller (encoding for save).
    fw::Editor &editor() { return editor_; }
    /// Replaces the editor (Revert) and re-reads everything.
    void reset(fw::Editor editor);

    QString title() const { return title_; }
    int performerCount() const { return int(performers_.size()); }
    QVariantList sets() const { return sets_; }
    QVariantList sections() const { return sections_; }
    QVariantMap fieldInfo() const { return fieldInfo_; }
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
    QVariantMap toolbar() const { return toolbar_; }
    QVariantMap inspector() const { return inspector_; }
    QVariantMap context() const { return context_; }
    QVariantList selection() const { return selection_; }
    bool editable() const { return editable_; }
    QString statusMessage() const { return statusMessage_; }
    bool arranging() const { return arranging_; }
    bool dirty() const { return dirty_; }
    QVariantMap alerts() const { return alerts_; }
    QVariantMap tour() const { return tour_; }
    QString readOnlyReason() const { return readOnlyReason_; }
    QString recoveredBanner() const { return recoveredBanner_; }
    QString fitMode() const { return fitMode_; }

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

    /// Evaluated scene the canvas shows (current set, or the playhead while playing); re-evaluated
    /// only when something changed.
    const fw::FrameView &frame();
    /// Scene at an arbitrary pulse in separate storage (paths, ghosts). Valid until the next call
    /// with the same slot.
    fw::FrameView frameAt(double pulse, int slot);
    quint64 frameSerial() const { return frameSerial_; }

    /// Samples the playback clock; called once per rendered frame while playing.
    void tick();

    /// Canvas input in view points; applies and returns the change bits. `handled` is false for
    /// keys the canvas leaves to the window.
    uint32_t canvasInput(const fw_canvas_event &event, bool *handled = nullptr);
    void canvasResize(QSizeF size);
    /// The transform and cursor, re-read after FW_CHANGED_CANVAS_VIEW or FW_CHANGED_CURSOR.
    const fw_canvas_view_state &canvasView() const { return view_; }
    /// Overlay bytes (fw_overlay_header, then items), re-read after FW_CHANGED_OVERLAY.
    const std::vector<std::byte> &overlay();
    bool curveControls() const { return view_.flags & FW_VIEW_CURVE_CONTROLS; }
    int curvePoints() const { return int(view_.curve_points); }
    /// "fitField", "fitSelection", "zoomIn", "zoomOut", "finishCurve" or "cancelCurve".
    Q_INVOKABLE void canvasCommand(const QString &command);

    /// Sends one intent to the editor, e.g. {"type": "addSet", "counts": 16}; see fieldwork_core.h.
    /// Returns false when the core rejected it as malformed.
    Q_INVOKABLE bool intent(const QVariantMap &intent);
    /// Reads an audio file and embeds it in the current movement.
    Q_INVOKABLE void importAudio(const QUrl &file);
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
    /// Makes the coordinate sheets ({rounding, includeNames, includeSetCharts}) and counts their
    /// pages off the GUI thread; `coordinatePdfReady` gives the key for image://pdf/<key>/<page>.
    Q_INVOKABLE void makeCoordinatePdf(const QVariantMap &options);
    /// Writes the PDF under `key` to `file`; a failure becomes an alert. Returns true on success.
    Q_INVOKABLE bool writePdf(const QUrl &file, const QString &key);

signals:
    void documentChanged();
    void currentSetChanged();
    void pulseChanged();
    void playingChanged();
    void frameChanged();
    void rateChanged();
    void editorStateChanged();
    void canvasViewChanged();
    void cursorChanged();
    void overlayChanged();
    void coordinatePdfReady(const QString &key, int pages, const QString &error);

private:
    /// Re-reads the state parts `changes` names and emits the matching signals.
    void apply(uint32_t changes);
    void reloadInfo(const QJsonObject &json);
    void reloadEditorState(const QJsonObject &state);
    void setPulse(double pulse, double seconds);
    void invalidateFrame();
    void runJobs();

    void reloadAll();
    void readCanvasView(uint32_t changes);
    /// Follows the editor's transport: reloads the audio when its generation changes and starts or
    /// stops the player when the segment changes.
    void syncAudio();
    /// Posts what the editor asked screen readers to say (errors, important status changes).
    void announce();
    void decodeAudio(int64_t generation, bool needsDecode);
    /// Shows and announces a failure through the editor's status.
    void report(const QString &message);

    fw::Editor editor_;
    QString readOnlyReason_, recoveredBanner_;
    QString title_, undo_, redo_;
    qulonglong revision_ = 0;
    double duration_ = 0, totalPulses_ = 0;
    FieldInfo field_;
    std::vector<PerformerInfo> performers_;
    std::vector<double> setPulses_, setSeconds_;
    QVariantList sets_, sections_, performerList_;
    QVariantMap fieldInfo_;
    std::vector<QString> setLabels_;
    QString movement_, audioStatus_, fitMode_;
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
    QVariantMap toolbar_, inspector_, alerts_, context_, tour_;
    QVariantList selection_;
    bool editable_ = true, arranging_ = false, dirty_ = false;
    QString statusMessage_;

    fw_canvas_view_state view_{};
    QSizeF canvasSize_;
    std::vector<std::byte> overlay_;
    bool overlayDirty_ = true;

    std::unique_ptr<audio::AudioPlayer> player_;
    bool playerOpened_ = false;
    int64_t audioGeneration_ = -1;
    uint64_t segment_ = 0;
    bool syncingAudio_ = false;
    int pdfSerial_ = 0;
    QString pdfKey_;
    /// Per-user output latency calibration in seconds (the Mac's FieldworkOutputLatencyCalibration).
    double calibration_ = 0;

    std::vector<std::byte> storage_;
    std::vector<std::byte> slots_[2];
    std::optional<fw::FrameView> frame_;
    quint64 frameSerial_ = 0;
};

} // namespace fw::models
