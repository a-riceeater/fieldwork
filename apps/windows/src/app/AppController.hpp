#pragma once
// The application (docs/WINDOWS_PLAN.md §10–§11): one Welcome window and one window per document
// in one process; New Show, the sample, Open and Open Recent; crash recovery offered at launch;
// the app-wide appearance; per-user settings; and quitting with a prompt for each unsaved show.

#include "DocumentController.hpp"
#include "platform/SystemPreferences.hpp"

#include <QObject>

#include <algorithm>
#include <QPointer>
#include <QSettings>
#include <QStringList>
#include <QUrl>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;
#include <QQuickWindow>

namespace fw::app {

class AppController : public QObject {
    Q_OBJECT
    QML_NAMED_ELEMENT(App)
    QML_SINGLETON
    Q_PROPERTY(QStringList recentFiles READ recentFiles NOTIFY recentFilesChanged)
    Q_PROPERTY(int appearance READ appearance WRITE setAppearance NOTIFY appearanceChanged)
    Q_PROPERTY(bool dark READ dark NOTIFY appearanceChanged)
    Q_PROPERTY(QVariantList recoveries READ recoveries NOTIFY recoveriesChanged)
    Q_PROPERTY(QVariantMap catalog READ catalog CONSTANT)
    Q_PROPERTY(int documentCount READ documentCount NOTIFY documentsChanged)
    // Windows accessibility settings (SystemPreferences); --reduce-motion and --high-contrast force them.
    Q_PROPERTY(bool reduceMotion READ reduceMotion NOTIFY systemPreferencesChanged)
    Q_PROPERTY(bool reduceTransparency READ reduceTransparency NOTIFY systemPreferencesChanged)
    Q_PROPERTY(bool highContrast READ highContrast NOTIFY systemPreferencesChanged)
    Q_PROPERTY(QVariantMap contrastColors READ contrastColors NOTIFY systemPreferencesChanged)

public:
    explicit AppController(QQmlEngine *engine, QObject *parent = nullptr);
    ~AppController() override;
    static AppController *instance() { return instance_; }
    static AppController *create(QQmlEngine *, QJSEngine *);

    QStringList recentFiles() const { return recent_; }
    /// 0 follows Windows, 1 light, 2 dark (the Mac's FieldworkAppearance: system, light, dark).
    int appearance() const { return appearance_; }
    void setAppearance(int mode);
    /// Overrides the appearance for this run without saving it (--light).
    void setSessionAppearance(int mode) { appearance_ = std::clamp(mode, 0, 2); emit appearanceChanged(); }
    QQuickWindow *welcomeWindow() const { return welcome_; }
    bool dark() const;
    QVariantList recoveries() const { return recoveries_; }
    QVariantMap catalog() const { return catalog_; }
    int documentCount() const { return int(documents_.size()); }
    bool reduceMotion() const;
    bool reduceTransparency() const;
    bool highContrast() const;
    QVariantMap contrastColors() const;
    /// Overrides the system for this run (screenshots): reduced motion, and a contrast theme.
    void forceAccessibility(bool reduceMotion, bool highContrast);

    /// Finds journals left by sessions that did not close cleanly (not those of a running Fieldwork).
    void scanRecovery();

    Q_INVOKABLE void showWelcome(bool newShow = false);
    /// Another launch asked for `files`: opens each (an open show comes forward), or with none
    /// brings the most recent window forward.
    void activate(const QStringList &files);
    /// Shows the New Show flow at `step` (screenshots).
    void showNewShow(int step);
    /// Builds a show from the New Show flow's choices; `audio` is imported once it opens.
    Q_INVOKABLE void createShow(const QVariantMap &choices, const QUrl &audio);
    Q_INVOKABLE void openSample();
    Q_INVOKABLE void open(const QUrl &file);
    Q_INVOKABLE DocumentController *openPath(const QString &path);
    /// The Import Drill window for a `.3du` file; File › Open sends drills here.
    Q_INVOKABLE QQuickWindow *importDrill(const QString &path);
    /// The W0 profiling show, for benchmarks.
    DocumentController *openFixture(int performers, int sets);
    Q_INVOKABLE void clearRecentFiles();
    Q_INVOKABLE void recover(const QString &directory);
    Q_INVOKABLE void discardRecovery(const QString &directory);
    Q_INVOKABLE void postponeRecovery(const QString &directory);
    /// Closes every window, asking about each unsaved show; stops if one is cancelled.
    Q_INVOKABLE void quit();
    Q_INVOKABLE void cancelQuit() { quitting_ = false; }
    /// Called by a window once it has really closed.
    Q_INVOKABLE void windowClosed(QObject *window);
    Q_INVOKABLE QVariant setting(const QString &key, const QVariant &fallback = {}) const;
    Q_INVOKABLE void setSetting(const QString &key, const QVariant &value);
    Q_INVOKABLE QString folderOf(const QString &path) const;
    Q_INVOKABLE QString baseNameOf(const QString &path) const;
    /// A message window when no editor window can show it.
    Q_INVOKABLE void alert(const QString &title, const QString &message);

    QString preferencesJson() const;

signals:
    void recentFilesChanged();
    void appearanceChanged();
    void recoveriesChanged();
    void documentsChanged();
    void newShowRequested(int step);
    void systemPreferencesChanged();
    /// An imported show opened and its report is showing (scripted imports wait for this).
    void importOpened(DocumentController *document);

private:
    DocumentController *makeDocument();
    void showEditor(DocumentController *document);
    /// Opens a converted show, adds its recording and shows the import report over it.
    void openImported(class DrillImportController *importer, const QString &show, const QVariantMap &report);
    void addRecent(const QString &path);
    QQuickWindow *createWindow(const char *type, const QVariantMap &properties);
    void continueQuit();
    void maybeQuit();

    static AppController *instance_;
    QQmlEngine *engine_;
    mutable QSettings settings_;
    QStringList recent_;
    int appearance_ = 0;
    QVariantList recoveries_;
    QVariantMap catalog_;
    QString recoveryRoot_;
    std::vector<QPointer<DocumentController>> documents_;
    QPointer<QQuickWindow> welcome_;
    bool quitting_ = false;
    platform::SystemPreferences *system_ = nullptr;
    bool forceReduceMotion_ = false;
    bool forceHighContrast_ = false;
};

} // namespace fw::app
