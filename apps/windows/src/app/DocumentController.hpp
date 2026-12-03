#pragma once
// One open show (docs/WINDOWS_PLAN.md §10): its file, held so nothing else writes it while open;
// opening on a worker with progress; Save, Save As and Revert with atomic replacement; and a
// crash-recovery journal the core writes, guarded by a lock file so a running Fieldwork's
// journals are never offered for recovery.

#include "FileAccess.hpp"
#include "fw/core.hpp"
#include "models/EditorBridge.hpp"

#include <QDateTime>
#include <QLockFile>
#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QUrl>
#include <QtQml/qqmlregistration.h>

#include <memory>
#include <vector>

#include <QQuickWindow>

namespace fw::app {

struct OpenState;

class DocumentController : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Created by App")
    Q_PROPERTY(QString path READ path NOTIFY pathChanged)
    Q_PROPERTY(QString displayName READ displayName NOTIFY titleChanged)
    Q_PROPERTY(QString windowTitle READ windowTitle NOTIFY titleChanged)
    Q_PROPERTY(QString saveState READ saveState NOTIFY titleChanged)
    Q_PROPERTY(bool dirty READ dirty NOTIFY titleChanged)
    Q_PROPERTY(bool canRevert READ canRevert NOTIFY titleChanged)
    Q_PROPERTY(fw::models::EditorBridge *bridge READ bridge NOTIFY opened)
    Q_PROPERTY(int openStage READ openStage NOTIFY progressChanged)
    Q_PROPERTY(double openProgress READ openProgress NOTIFY progressChanged)
    Q_PROPERTY(QString openDetail READ openDetail NOTIFY progressChanged)

public:
    /// `recoveryRoot` holds every editor's journal directory and its lock file.
    explicit DocumentController(QString recoveryRoot, QObject *parent = nullptr);
    ~DocumentController() override;

    /// Opens `path` on a worker; emits opened() or failed().
    void beginOpen(const QString &path, const QString &preferencesJson);
    /// Takes an editor made elsewhere (a new show, the sample, a recovered show).
    void adopt(fw::Editor editor);
    /// Options for a new editor of this document: preferences, a fresh journal directory, the file.
    std::string editorOptions(const QString &preferencesJson, const char *extraJson = nullptr);

    QString path() const { return path_; }
    QString displayName() const;
    QString windowTitle() const;
    QString saveState() const;
    bool dirty() const { return bridge_ && bridge_->dirty(); }
    bool canRevert() const { return !path_.isEmpty() && dirty(); }
    models::EditorBridge *bridge() const { return bridge_; }
    int openStage() const { return stage_; }
    double openProgress() const;
    QString openDetail() const { return detail_; }
    bool isOpen() const { return bridge_ != nullptr; }

    QQuickWindow *window() const { return window_; }
    void setWindow(QQuickWindow *window) { window_ = window; }

    /// Saves to the file, or asks for one (saveAsRequested) when the show has none.
    Q_INVOKABLE void save();
    Q_INVOKABLE bool saveAs(const QUrl &file);
    /// Where Save As starts: beside the file, or in Documents under the show's name.
    Q_INVOKABLE QUrl suggestedSaveUrl() const;
    /// Where a recovered show came from, offered by Save As.
    void setSuggestedPath(const QString &path) { suggestedPath_ = path; }
    /// Discards unsaved changes by reading the file again.
    Q_INVOKABLE void revert();

signals:
    void pathChanged();
    void titleChanged();
    void progressChanged();
    void opened();
    void failed(const QString &title, const QString &message);
    void saveAsRequested();
    void saved();
    void problem(const QString &title, const QString &message);

private:
    bool writeTo(const QString &target);
    QString newJournal();
    void releaseJournals(size_t keep);
    void finishOpen();
    void setBridge(fw::Editor editor);

    QString recoveryRoot_, path_, preferences_, suggestedPath_;
    ExclusiveFile file_;
    QPointer<models::EditorBridge> bridge_;
    QPointer<QQuickWindow> window_;
    std::vector<std::unique_ptr<QLockFile>> journalLocks_;
    QString currentJournal_;
    QDateTime lastSaved_;
    std::shared_ptr<OpenState> opening_;
    QTimer poll_;
    int stage_ = FW_OPEN_READING;
    double fraction_ = 0;
    QString detail_;
};

} // namespace fw::app
