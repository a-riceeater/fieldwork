#include "DocumentController.hpp"

#include <QDir>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QSettings>
#include <QStandardPaths>
#include <QThreadPool>
#include <QUuid>

#include <atomic>
#include <mutex>

namespace fw::app {

/// Shared between the opening worker and the GUI thread.
struct OpenState {
    std::atomic<int> stage{FW_OPEN_READING};
    std::atomic<double> fraction{0};
    std::atomic<qint64> bytesDone{0}, bytesTotal{0};
    std::atomic<bool> done{false};
    std::mutex mutex;
    std::unique_ptr<fw::OpenJob> job; // set once the bytes are read
    QString error;                    // reading failed
};

namespace {

// Share of the whole bar, as the Mac's OpenStep.weight.
constexpr double kWeights[] = {0.15, 0.2, 0.35, 0.15, 0.15};

QString bytesText(qint64 bytes) { return QLocale().formattedDataSize(bytes, 1, QLocale::DataSizeTraditionalFormat); }

QString jsonString(const QString &text) {
    const QByteArray quoted = QJsonDocument(QJsonObject{{"v", text}}).toJson(QJsonDocument::Compact);
    return QString::fromUtf8(quoted.mid(5, quoted.size() - 6)); // {"v":<here>}
}

} // namespace

DocumentController::DocumentController(QString recoveryRoot, QObject *parent) : QObject(parent), recoveryRoot_(std::move(recoveryRoot)) {
    poll_.setInterval(33);
    connect(&poll_, &QTimer::timeout, this, [this] {
        const auto state = opening_;
        if (!state) return;
        {
            std::lock_guard lock(state->mutex);
            if (state->job) {
                try {
                    const auto p = state->job->progress();
                    stage_ = p.stage;
                    fraction_ = p.fraction;
                } catch (const fw::Error &) {
                }
                detail_.clear();
            } else {
                stage_ = FW_OPEN_READING;
                const qint64 total = state->bytesTotal;
                fraction_ = total > 0 ? double(state->bytesDone) / double(total) : 0;
                detail_ = total > 0 ? QStringLiteral("%1 of %2").arg(bytesText(state->bytesDone), bytesText(total)) : QString();
            }
        }
        emit progressChanged();
        if (state->done) finishOpen();
    });
}

DocumentController::~DocumentController() {
    poll_.stop();
    // Closing the editor deletes its journal: this was a clean close.
    delete bridge_.data();
    releaseJournals(0);
}

QString DocumentController::newJournal() {
    QDir().mkpath(recoveryRoot_);
    const QString id = QUuid::createUuid().toString(QUuid::WithoutBraces);
    auto lock = std::make_unique<QLockFile>(QDir(recoveryRoot_).filePath(id + QStringLiteral(".lock")));
    lock->setStaleLockTime(0);
    if (!lock->tryLock(0)) return {};
    journalLocks_.push_back(std::move(lock));
    currentJournal_ = QDir(recoveryRoot_).filePath(id);
    return currentJournal_;
}

void DocumentController::releaseJournals(size_t keep) {
    while (journalLocks_.size() > keep) journalLocks_.erase(journalLocks_.begin());
}

std::string DocumentController::editorOptions(const QString &preferencesJson, const char *extraJson) {
    preferences_ = preferencesJson;
    QString options = QStringLiteral("{\"preferences\":%1").arg(preferencesJson.isEmpty() ? QStringLiteral("{}") : preferencesJson);
    const QString journal = newJournal();
    if (!journal.isEmpty()) options += QStringLiteral(",\"recoveryDirectory\":") + jsonString(QDir::toNativeSeparators(journal));
    if (!path_.isEmpty()) options += QStringLiteral(",\"file\":") + jsonString(QDir::toNativeSeparators(path_));
    if (extraJson) options += QStringLiteral(",") + QString::fromUtf8(extraJson);
    options += QLatin1Char('}');
    return options.toStdString();
}

void DocumentController::beginOpen(const QString &path, const QString &preferencesJson) {
    path_ = QFileInfo(path).absoluteFilePath();
    emit pathChanged();
    QString error;
    if (!file_.open(path_, &error)) {
        QTimer::singleShot(0, this, [this, error] { emit failed(QStringLiteral("“%1” could not be opened.").arg(QFileInfo(path_).fileName()), error); });
        return;
    }
    const std::string options = editorOptions(preferencesJson);
    auto state = std::make_shared<OpenState>();
    opening_ = state;
    // The worker reads through the held handle and builds the editor; the GUI thread only polls.
    QThreadPool::globalInstance()->start([state, options, file = &file_] {
        QByteArray bytes;
        QString readError;
        const bool read = file->readAll(&bytes, [&state](qint64 done, qint64 total) {
            state->bytesDone = done;
            state->bytesTotal = total;
        }, &readError);
        if (!read) {
            std::lock_guard lock(state->mutex);
            state->error = readError;
            state->done = true;
            return;
        }
        fw::OpenJob *job = nullptr;
        try {
            std::lock_guard lock(state->mutex);
            state->job = std::make_unique<fw::OpenJob>(std::as_bytes(std::span(bytes.constData(), size_t(bytes.size()))), options);
            job = state->job.get();
        } catch (const fw::Error &e) {
            std::lock_guard lock(state->mutex);
            state->error = QString::fromUtf8(e.what());
        }
        bytes.clear();
        if (job) {
            try {
                job->run();
            } catch (const fw::Error &) {
            }
        }
        state->done = true;
    });
    poll_.start();
}

void DocumentController::finishOpen() {
    poll_.stop();
    auto state = std::move(opening_);
    QString error;
    try {
        std::lock_guard lock(state->mutex);
        if (!state->error.isEmpty()) {
            error = state->error;
        } else {
            setBridge(state->job->finish());
            state->job.reset();
        }
    } catch (const fw::Error &e) {
        // The core's message follows "FieldworkCore status N: ".
        error = QString::fromUtf8(e.what()).section(QStringLiteral(": "), 1);
    }
    if (!error.isEmpty()) {
        file_.close();
        emit failed(QStringLiteral("“%1” could not be opened.").arg(QFileInfo(path_).fileName()), error);
        return;
    }
    stage_ = FW_OPEN_PREPARING;
    fraction_ = 1;
    emit progressChanged();
    emit opened();
}

void DocumentController::adopt(fw::Editor editor) {
    setBridge(std::move(editor));
    emit opened();
}

void DocumentController::setBridge(fw::Editor editor) {
    bridge_ = new models::EditorBridge(std::move(editor), this);
    connect(bridge_, &models::EditorBridge::editorStateChanged, this, &DocumentController::titleChanged);
    connect(bridge_, &models::EditorBridge::documentChanged, this, &DocumentController::titleChanged);
    emit titleChanged();
}

double DocumentController::openProgress() const {
    double done = 0;
    for (int i = 0; i < stage_ && i < 5; ++i) done += kWeights[i];
    return std::min(1.0, done + kWeights[std::clamp(stage_, 0, 4)] * std::clamp(fraction_, 0.0, 1.0));
}

QString DocumentController::displayName() const {
    if (!path_.isEmpty()) return QFileInfo(path_).completeBaseName();
    return bridge_ && !bridge_->title().isEmpty() ? bridge_->title() : QStringLiteral("Untitled");
}

QString DocumentController::windowTitle() const {
    return (dirty() ? QStringLiteral("*") : QString()) + displayName() + QStringLiteral(" — Fieldwork");
}

QString DocumentController::saveState() const {
    if (!bridge_) return {};
    if (!bridge_->readOnlyReason().isEmpty()) return QStringLiteral("Read-only");
    if (!bridge_->recoveredBanner().isEmpty()) return QStringLiteral("Recovered · not saved");
    if (dirty()) return QStringLiteral("Edited");
    if (lastSaved_.isValid()) return QStringLiteral("Saved ") + QLocale().toString(lastSaved_.time(), QLocale::ShortFormat);
    return path_.isEmpty() ? QStringLiteral("Not saved") : QStringLiteral("Saved");
}

void DocumentController::save() {
    if (path_.isEmpty()) {
        emit saveAsRequested();
        return;
    }
    if (writeTo(path_)) emit saved();
}

bool DocumentController::saveAs(const QUrl &file) {
    QString target = file.toLocalFile();
    if (target.isEmpty()) return false;
    if (!target.endsWith(QStringLiteral(".fieldwork"), Qt::CaseInsensitive)) target += QStringLiteral(".fieldwork");
    if (!writeTo(QFileInfo(target).absoluteFilePath())) return false;
    emit saved();
    return true;
}

QUrl DocumentController::suggestedSaveUrl() const {
    if (!path_.isEmpty()) return QUrl::fromLocalFile(path_);
    if (!suggestedPath_.isEmpty()) return QUrl::fromLocalFile(suggestedPath_);
    QString name = displayName();
    for (const QChar c : QStringLiteral("<>:\"/\\|?*")) name.replace(c, QLatin1Char('-'));
    const QDir documents(QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation));
    return QUrl::fromLocalFile(documents.filePath(name + QStringLiteral(".fieldwork")));
}

bool DocumentController::writeTo(const QString &target) {
    if (!bridge_) return false;
    std::vector<std::byte> bytes;
    try {
        bytes = bridge_->editor().encode(false);
    } catch (const fw::Error &e) {
        emit problem(QStringLiteral("The show could not be saved. Your previous file was not changed."), QString::fromUtf8(e.what()).section(QStringLiteral(": "), 1));
        return false;
    }
    const bool samePath = !path_.isEmpty() && QFileInfo(path_) == QFileInfo(target);
    // Replacing the file needs it free of our own read handle for a moment.
    if (samePath) file_.close();
    QString error;
    const bool ok = writeAtomically(target, QByteArray::fromRawData(reinterpret_cast<const char *>(bytes.data()), qsizetype(bytes.size())), &error);
    if (ok || samePath) {
        QString reopenError;
        file_.open(ok ? target : path_, &reopenError);
    }
    if (!ok) {
        emit problem(QStringLiteral("The show could not be saved. Your previous file was not changed."), error);
        return false;
    }
    if (!samePath) {
        path_ = target;
        emit pathChanged();
        bridge_->intent({{"type", "documentFile"}, {"path", QDir::toNativeSeparators(target)}});
    }
    bridge_->intent({{"type", "markSaved"}});
    lastSaved_ = QDateTime::currentDateTime();
    emit titleChanged();
    return true;
}

void DocumentController::revert() {
    if (!canRevert()) return;
    QByteArray bytes;
    QString error;
    if (!file_.isOpen() && !file_.open(path_, &error)) {
        emit problem(QStringLiteral("“%1” could not be read again.").arg(QFileInfo(path_).fileName()), error);
        return;
    }
    if (!file_.readAll(&bytes, {}, &error)) {
        emit problem(QStringLiteral("“%1” could not be read again.").arg(QFileInfo(path_).fileName()), error);
        return;
    }
    try {
        const size_t oldLocks = journalLocks_.size();
        // Today's preferences, not those from when the file was opened: a tour closed since then stays closed.
        const QString preferences = QSettings().value(QStringLiteral("editor/preferences"), preferences_).toString();
        auto editor = fw::Editor::open(std::as_bytes(std::span(bytes.constData(), size_t(bytes.size()))), editorOptions(preferences));
        bridge_->reset(std::move(editor));
        // The replaced editor deleted its journal; release that journal's lock.
        journalLocks_.erase(journalLocks_.begin(), journalLocks_.begin() + qsizetype(oldLocks));
        lastSaved_ = {};
        emit titleChanged();
    } catch (const fw::Error &e) {
        emit problem(QStringLiteral("“%1” could not be read again.").arg(QFileInfo(path_).fileName()), QString::fromUtf8(e.what()).section(QStringLiteral(": "), 1));
    }
}

} // namespace fw::app
