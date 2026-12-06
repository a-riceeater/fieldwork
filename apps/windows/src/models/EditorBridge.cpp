#include "EditorBridge.hpp"

#include "AudioDecoder.hpp"
#include "AudioPlayer.hpp"
#include "platform/PdfRasterizer.hpp"

#include <objbase.h>

#include <QAccessible>
#include <QCoreApplication>
#include <QGuiApplication>
#include <QWindow>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPointer>
#include <QSaveFile>
#include <QSettings>
#include <QThreadPool>

#include <algorithm>
#include <array>
#include <cmath>
#include <memory>
#include <span>

namespace fw::models {

namespace {

constexpr uint32_t kStateParts = FW_PART_INSPECTOR | FW_PART_STATUS | FW_PART_TOOLBAR | FW_PART_ALERTS | FW_PART_TOUR | FW_PART_CONTEXT;

QJsonObject parse(const std::string &json) { return QJsonDocument::fromJson(QByteArray::fromStdString(json)).object(); }

QString preferencesKey() { return QStringLiteral("editor/preferences"); }

} // namespace

EditorBridge::EditorBridge(fw::Editor editor, QObject *parent) : QObject(parent), editor_(std::move(editor)) {
    calibration_ = QSettings().value(QStringLiteral("FieldworkOutputLatencyCalibration"), 0.0).toDouble();
    reloadAll();
    syncAudio();
}

EditorBridge::~EditorBridge() {
    if (!pdfKey_.isEmpty()) platform::PdfStore::shared().remove(pdfKey_);
}

void EditorBridge::reset(fw::Editor editor) {
    editor_ = std::move(editor);
    waveformLoaded_ = false;
    waveform_.clear();
    // A new editor counts its audio generations from the start again.
    if (player_) player_->unload();
    audioGeneration_ = -1;
    segment_ = 0;
    reloadAll();
    syncAudio();
    invalidateFrame();
    // The new editor starts unsized and fitted: give it the canvas size it replaces.
    view_ = {};
    if (!canvasSize_.isEmpty()) canvasResize(canvasSize_);
}

void EditorBridge::reloadAll() {
    const auto all = parse(editor_.state(FW_PART_DOCUMENT | FW_PART_PLAYBACK | kStateParts));
    reloadInfo(all.value("document").toObject());
    reloadEditorState(all);
    const auto playback = all.value("playback").toObject();
    setPulse(playback.value("pulse").toDouble(), playback.value("seconds").toDouble());
}

void EditorBridge::announce() {
    QJsonArray texts;
    try {
        texts = QJsonDocument::fromJson(QByteArray::fromStdString(editor_.announcements())).object().value(QStringLiteral("announcements")).toArray();
    } catch (const fw::Error &) {
        return;
    }
    if (texts.isEmpty() || !QAccessible::isActive()) return;
    // Narrator reads UI Automation notifications raised on the focused window.
    QObject *target = QGuiApplication::focusWindow();
    if (!target && !QGuiApplication::topLevelWindows().isEmpty()) target = QGuiApplication::topLevelWindows().first();
    if (!target) return;
    for (const QJsonValue &text : texts) {
        QAccessibleAnnouncementEvent event(target, text.toString());
        event.setPoliteness(QAccessible::AnnouncementPoliteness::Assertive);
        QAccessible::updateAccessibility(&event);
    }
}

void EditorBridge::apply(uint32_t changes) {
    if (!changes) return;
    constexpr uint32_t canvasOnly = FW_CHANGED_DRAG | FW_CHANGED_CANVAS_VIEW | FW_CHANGED_OVERLAY | FW_CHANGED_CURSOR;
    if (changes & (FW_CHANGED_CANVAS_VIEW | FW_CHANGED_OVERLAY | FW_CHANGED_CURSOR)) readCanvasView(changes);
    if (changes & FW_CHANGED_OVERLAY) {
        overlayDirty_ = true;
        emit overlayChanged();
    }
    uint32_t parts = 0;
    if (changes & (FW_CHANGED_DOCUMENT | FW_CHANGED_AUDIO)) parts |= FW_PART_DOCUMENT;
    if (changes & ~uint32_t(FW_CHANGED_PLAYHEAD | canvasOnly)) parts |= kStateParts;
    if (changes & (FW_CHANGED_PLAYBACK | FW_CHANGED_PLAYHEAD | FW_CHANGED_CURRENT_SET | FW_CHANGED_DOCUMENT)) parts |= FW_PART_PLAYBACK;
    if (changes & (FW_CHANGED_TOOL | FW_CHANGED_VIEW | FW_CHANGED_TOUR)) parts |= FW_PART_PREFERENCES;
    if (parts) {
        QJsonObject state;
        try {
            state = parse(editor_.state(parts));
        } catch (const fw::Error &) {
            return;
        }
        if (changes & FW_CHANGED_AUDIO) {
            waveformLoaded_ = false;
            waveform_.clear();
        }
        if (state.contains("document")) reloadInfo(state.value("document").toObject());
        if (state.contains("toolbar")) reloadEditorState(state);
        if (state.contains("playback")) {
            const auto playback = state.value("playback").toObject();
            const bool playing = playback.value("playing").toBool();
            const double rate = playback.value("rate").toDouble(1);
            setPulse(playback.value("pulse").toDouble(), playback.value("seconds").toDouble());
            if (playing != playing_) {
                playing_ = playing;
                emit playingChanged();
            }
            if (rate != rate_) {
                rate_ = rate;
                emit rateChanged();
            }
        }
        if (state.contains("preferences")) {
            QSettings settings;
            settings.setValue(preferencesKey(), QString::fromUtf8(QJsonDocument(state.value("preferences").toObject()).toJson(QJsonDocument::Compact)));
        }
    }
    if (changes & ~uint32_t(FW_CHANGED_STATUS | FW_CHANGED_ALERT | FW_CHANGED_TOUR | FW_CHANGED_CANVAS_VIEW | FW_CHANGED_OVERLAY | FW_CHANGED_CURSOR))
        invalidateFrame();
    if (changes & FW_CHANGED_JOB) runJobs();
    if (changes & ~canvasOnly) {
        syncAudio();
        announce();
    }
}

void EditorBridge::syncAudio() {
    if (syncingAudio_) return;
    syncingAudio_ = true;
    fw_transport_state t{};
    try {
        t = editor_.transport();
    } catch (const fw::Error &) {
        syncingAudio_ = false;
        return;
    }
    if (t.audio_generation != audioGeneration_) {
        audioGeneration_ = t.audio_generation;
        if (player_) player_->unload();
        decodeAudio(t.audio_generation, t.needs_decode != 0);
    }
    if (t.serial != segment_) {
        segment_ = t.serial;
        if (player_ && player_->hasAudio()) {
            if (t.playing) player_->play(t.origin_seconds, t.rate);
            else player_->stop();
        }
    }
    syncingAudio_ = false;
}

void EditorBridge::decodeAudio(int64_t generation, bool needsDecode) {
    std::vector<std::byte> bytes;
    try {
        bytes = editor_.audio(nullptr);
    } catch (const fw::Error &) {
        return;
    }
    if (bytes.empty()) return;
    if (!playerOpened_) {
        playerOpened_ = true;
        auto player = std::make_unique<audio::AudioPlayer>();
        std::string error;
        if (player->open(&error)) player_ = std::move(player);
    }
    // Decode at the device's rate so the stream needs no conversion; 48 kHz stereo without one.
    const uint32_t rate = player_ ? player_->sampleRate() : 48000, channels = player_ ? player_->channels() : 2;
    auto data = std::make_shared<std::vector<std::byte>>(std::move(bytes));
    QPointer<EditorBridge> self(this);
    QThreadPool::globalInstance()->start([self, data, generation, needsDecode, rate, channels] {
        CoInitializeEx(nullptr, COINIT_MULTITHREADED);
        auto decoded = std::make_shared<audio::DecodedAudio>();
        QString error;
        try {
            *decoded = audio::decodeMemory(*data, rate, channels);
        } catch (const std::exception &e) {
            error = QString::fromUtf8(e.what());
        }
        CoUninitialize();
        QMetaObject::invokeMethod(qApp, [self, decoded, generation, needsDecode, error] {
            if (!self || generation != self->audioGeneration_) return;
            try {
                if (!error.isEmpty()) {
                    const auto message = QStringLiteral("This audio could not be decoded for playback. It may be damaged or in a format Windows cannot read.");
                    self->apply(self->editor_.audioFailed(generation, message.toStdString()));
                    return;
                }
                if (needsDecode) {
                    const auto mono = audio::monoMix(*decoded);
                    self->apply(self->editor_.audioDecoded(generation, mono, decoded->sampleRate, int32_t(decoded->nativeChannels)));
                }
            } catch (const fw::Error &) {
                return;
            }
            if (!self->player_) {
                self->apply(self->editor_.audioFailed(generation, "No audio output device: playback runs silently."));
                return;
            }
            self->player_->load(std::move(decoded->samples));
            // Already playing: start a segment at the playhead so the music joins in.
            if (self->playing_) self->intent({{"type", "seek"}, {"seconds", self->seconds_}});
        }, Qt::QueuedConnection);
    });
}

void EditorBridge::makeCoordinatePdf(const QVariantMap &options) {
    const auto json = QJsonDocument(QJsonObject::fromVariantMap(options)).toJson(QJsonDocument::Compact).toStdString();
    QByteArray pdf;
    QString error;
    uint32_t changes = 0;
    try {
        const auto bytes = editor_.coordinatePdf(json, &changes);
        pdf = QByteArray(reinterpret_cast<const char *>(bytes.data()), qsizetype(bytes.size()));
    } catch (const fw::Error &e) {
        error = QString::fromUtf8(e.what());
        if (const int colon = error.indexOf(QStringLiteral(": ")); colon >= 0) error = error.mid(colon + 2);
    }
    apply(changes);
    if (!pdfKey_.isEmpty()) platform::PdfStore::shared().remove(pdfKey_);
    pdfKey_ = QStringLiteral("export%1-%2").arg(quintptr(this)).arg(++pdfSerial_);
    const QString key = pdfKey_;
    if (!error.isEmpty()) {
        emit coordinatePdfReady(key, 0, error);
        return;
    }
    platform::PdfStore::shared().put(key, pdf);
    QPointer<EditorBridge> self(this);
    QThreadPool::globalInstance()->start([self, key, pdf] {
        const int pages = platform::pdfPageCount(pdf);
        QMetaObject::invokeMethod(qApp, [self, key, pages] {
            if (!self || key != self->pdfKey_) return;
            emit self->coordinatePdfReady(key, pages, pages > 0 ? QString() : QStringLiteral("The preview could not be drawn."));
        }, Qt::QueuedConnection);
    });
}

bool EditorBridge::writePdf(const QUrl &url, const QString &key) {
    const QByteArray pdf = platform::PdfStore::shared().get(key);
    QSaveFile file(url.toLocalFile());
    if (!pdf.isEmpty() && file.open(QIODevice::WriteOnly) && file.write(pdf) == pdf.size() && file.commit()) return true;
    intent({{"type", "showAlert"}, {"title", QStringLiteral("Export failed")},
            {"message", QStringLiteral("Could not write %1: %2").arg(url.fileName(), file.errorString())}});
    return false;
}

void EditorBridge::report(const QString &message) { intent({{"type", "report"}, {"message", message}}); }

void EditorBridge::reloadEditorState(const QJsonObject &state) {
    toolbar_ = state.value("toolbar").toObject().toVariantMap();
    inspector_ = state.value("inspector").toObject().toVariantMap();
    context_ = state.value("context").toObject().toVariantMap();
    alerts_ = state.value("alerts").toObject().toVariantMap();
    tour_ = state.value("tour").toObject().toVariantMap();
    const auto status = state.value("status").toObject();
    selection_ = inspector_.value("selection").toList();
    editable_ = inspector_.value("editable").toBool();
    statusMessage_ = status.value("message").toString();
    readOnlyReason_ = status.value("readOnly").toString();
    recoveredBanner_ = status.value("recovered").toString();
    arranging_ = status.value("arranging").toBool();
    dirty_ = status.value("dirty").toBool();
    audioStatus_ = status.value("audio").toString();
    const int current = inspector_.value("currentSet").toInt();
    if (current != currentSet_) {
        currentSet_ = current;
        emit currentSetChanged();
    }
    emit editorStateChanged();
}

void EditorBridge::runJobs() {
    while (true) {
        fw::Job taken;
        try {
            taken = editor_.takeJob();
        } catch (const fw::Error &) {
            return;
        }
        if (!taken) return;
        auto job = std::make_shared<fw::Job>(std::move(taken));
        QPointer<EditorBridge> self(this);
        QThreadPool::globalInstance()->start([job, self] {
            try {
                job->run();
            } catch (const fw::Error &) {
            }
            QMetaObject::invokeMethod(qApp, [job, self] {
                if (!self) return;
                try {
                    self->apply(self->editor_.commit(*job));
                } catch (const fw::Error &) {
                }
            }, Qt::QueuedConnection);
        });
    }
}

bool EditorBridge::intent(const QVariantMap &intent) {
    const auto json = QJsonDocument(QJsonObject::fromVariantMap(intent)).toJson(QJsonDocument::Compact).toStdString();
    uint32_t changes = 0;
    bool ok = true;
    try {
        editor_.intent(json, &changes);
    } catch (const fw::Error &) {
        ok = false;
    }
    apply(changes);
    return ok;
}

void EditorBridge::importAudio(const QUrl &url) {
    QFile file(url.toLocalFile());
    if (!file.open(QIODevice::ReadOnly)) {
        report(QStringLiteral("%1 could not be read: %2").arg(url.fileName(), file.errorString()));
        return;
    }
    const QByteArray bytes = file.readAll();
    const QByteArray name = url.fileName().toUtf8();
    const auto span = std::as_bytes(std::span(bytes.constData(), size_t(bytes.size())));
    const std::string_view filename(name.constData(), size_t(name.size()));
    const bool wav = bytes.startsWith("RIFF") && bytes.mid(8, 4) == "WAVE";
    try {
        if (wav) {
            apply(editor_.importAudio(span, filename).changes);
            return;
        }
        // MP3 and anything else: Media Foundation finds the format; the core keeps the file as is.
        audio::DecodedAudio decoded;
        try {
            decoded = audio::decodeMemory(span);
        } catch (const std::exception &) {
            report(QStringLiteral("%1 could not be decoded. Choose a WAV or MP3 file.").arg(url.fileName()));
            return;
        }
        if (decoded.frames() == 0) {
            report(QStringLiteral("%1 has no audio in it.").arg(url.fileName()));
            return;
        }
        apply(editor_.importDecodedAudio(span, filename, decoded.nativeSampleRate, int64_t(decoded.frames()), int32_t(decoded.nativeChannels)).changes);
    } catch (const fw::Error &e) {
        report(QString::fromUtf8(e.what()));
    }
}

QColor EditorBridge::sectionColor(int index) {
    // design/tokens.json sectionPalette; generated into Tokens.qml and C++ in W3.
    static const std::array<QColor, 10> palette = {
        QColor(0x82A7FF), QColor(0xFFC46A), QColor(0x7FD6B4), QColor(0xF29CC6), QColor(0xB8A6FF),
        QColor(0xFF9F7A), QColor(0x9FD4FF), QColor(0xE4E07C), QColor(0xC3C8D4), QColor(0x8EE08E)};
    return palette[size_t(((index % 10) + 10) % 10)];
}

void EditorBridge::reloadInfo(const QJsonObject &json) {
    title_ = json.value("title").toString();
    revision_ = qulonglong(json.value("revision").toDouble());
    undo_ = json.value("undo").toString();
    redo_ = json.value("redo").toString();
    duration_ = json.value("durationSeconds").toDouble();
    totalPulses_ = json.value("totalPulses").toDouble();

    const auto field = json.value("field").toObject();
    fieldInfo_ = field.toVariantMap();
    fieldInfo_.remove(QStringLiteral("checkpoints"));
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
    for (size_t i = 0; i < performers_.size(); ++i) {
        const auto &p = performers_[i];
        performerList_.append(QVariantMap{{"index", int(i)}, {"label", p.label}, {"colorIndex", p.colorIndex}, {"symbol", p.symbol}, {"section", p.section}});
    }

    movement_ = json.value("movement").toString();
    fitMode_ = json.value("fitMode").toString();
    countsMode_ = json.value("countingMode").toString() == QLatin1String("counts");
    audioPins_ = json.value("audioPins").toInt();
    warnings_ = json.value("warnings").toInt();
    const auto audio = json.value("audio");
    hasAudio_ = audio.isObject();
    audioSeconds_ = hasAudio_ ? audio.toObject().value("seconds").toDouble() : 0;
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
    for (const auto &value : json.value("sets").toArray()) {
        const auto o = value.toObject();
        const bool preset = setPulses_.empty();
        setPulses_.push_back(o.value("pulse").toDouble());
        setSeconds_.push_back(o.value("seconds").toDouble());
        setLabels_.push_back(o.value("label").toString());
        const QString music = o.value("music").toString();
        const double moveCounts = o.value("moveCounts").toDouble();
        const QString detail = o.value("detail").toString(); // the Mac navigator's SetRow.detail, from Swift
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
    intent({{"type", "selectSet"}, {"index", index}});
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
        frame_ = editor_.frame(FW_FRAME_EDITOR, 0, storage_);
        int selected = 0;
        for (const auto &p : frame_->performers) selected += (p.flags & FW_PERFORMER_SELECTED) ? 1 : 0;
        selectionCount_ = selected;
    }
    return *frame_;
}

fw::FrameView EditorBridge::frameAt(double pulse, int slot) { return editor_.frame(FW_FRAME_PULSE, pulse, slots_[slot & 1]); }

void EditorBridge::setPlaying(bool playing) {
    if (playing == playing_) return;
    intent({{"type", playing ? "play" : "pause"}});
}

void EditorBridge::tick() {
    if (!playing_) return;
    try {
        // The device clock is the playhead: report what has been heard before sampling.
        if (player_ && player_->playing()) editor_.clock(segment_, player_->heardSeconds(calibration_));
        apply(editor_.tick());
    } catch (const fw::Error &) {
    }
}

void EditorBridge::seekSeconds(double seconds) { intent({{"type", "seek"}, {"seconds", std::clamp(seconds, 0.0, duration_)}}); }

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

void EditorBridge::stepSet(int delta) { intent({{"type", "stepSet"}, {"delta", delta}}); }

void EditorBridge::setRate(double rate) {
    if (rate == rate_ || rate <= 0) return;
    intent({{"type", "rate"}, {"rate", rate}});
}

const std::vector<float> &EditorBridge::waveform() {
    if (!waveformLoaded_) {
        waveformLoaded_ = true;
        try {
            waveform_ = editor_.waveform(8192);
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

uint32_t EditorBridge::canvasInput(const fw_canvas_event &event, bool *handled) {
    uint32_t changes = 0;
    try {
        changes = editor_.canvasInput(event, handled);
    } catch (const fw::Error &) {
        if (handled) *handled = false;
        return 0;
    }
    apply(changes);
    return changes;
}

void EditorBridge::canvasResize(QSizeF size) {
    canvasSize_ = size;
    try {
        apply(editor_.canvasResize(size.width(), size.height()));
    } catch (const fw::Error &) {
    }
}

void EditorBridge::canvasCommand(const QString &command) {
    static const QStringList names = {"fitField", "fitSelection", "zoomIn", "zoomOut", "finishCurve", "cancelCurve"};
    const auto index = names.indexOf(command);
    if (index < 0) return;
    try {
        apply(editor_.canvasCommand(uint32_t(index)));
    } catch (const fw::Error &) {
    }
}

const std::vector<std::byte> &EditorBridge::overlay() {
    if (overlayDirty_) {
        overlayDirty_ = false;
        try {
            editor_.canvasOverlay(overlay_);
        } catch (const fw::Error &) {
            overlay_.clear();
        }
    }
    return overlay_;
}

void EditorBridge::readCanvasView(uint32_t changes) {
    fw_canvas_view_state view{};
    try {
        view = editor_.canvasView();
    } catch (const fw::Error &) {
        return;
    }
    const bool moved = view.scale != view_.scale || view.center_x != view_.center_x || view.center_y != view_.center_y
                       || view.flags != view_.flags || view.curve_points != view_.curve_points;
    const bool cursor = view.cursor != view_.cursor;
    view_ = view;
    if (moved || (changes & FW_CHANGED_CANVAS_VIEW)) emit canvasViewChanged();
    if (cursor) emit cursorChanged();
}

void EditorBridge::undo() { intent({{"type", "undo"}}); }

void EditorBridge::redo() { intent({{"type", "redo"}}); }

} // namespace fw::models
