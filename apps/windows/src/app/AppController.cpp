#include "AppController.hpp"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLockFile>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickWindow>
#include <QStandardPaths>
#include <QStyleHints>
#include <QTimer>

namespace fw::app {

AppController *AppController::instance_ = nullptr;

namespace {
constexpr int kRecentLimit = 10;
const char *const kAppearance[] = {"system", "light", "dark"};
} // namespace

AppController::AppController(QQmlEngine *engine, QObject *parent) : QObject(parent), engine_(engine) {
    instance_ = this;
    recent_ = settings_.value(QStringLiteral("recentFiles")).toStringList();
    const QString mode = settings_.value(QStringLiteral("FieldworkAppearance"), QStringLiteral("system")).toString();
    for (int i = 0; i < 3; ++i)
        if (mode == QLatin1String(kAppearance[i])) appearance_ = i;
    const QString profile = qEnvironmentVariable("FIELDWORK_PROFILE");
    const QString data = profile.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) : profile;
    recoveryRoot_ = QDir(data).filePath(QStringLiteral("Recovery"));
    try {
        catalog_ = QJsonDocument::fromJson(QByteArray::fromStdString(fw::catalog())).object().toVariantMap();
    } catch (const fw::Error &) {
    }
    connect(QGuiApplication::styleHints(), &QStyleHints::colorSchemeChanged, this, [this] {
        if (appearance_ == 0) emit appearanceChanged();
    });
}

AppController::~AppController() {
    for (auto &document : documents_) delete document.data();
    instance_ = nullptr;
}

AppController *AppController::create(QQmlEngine *, QJSEngine *) {
    QJSEngine::setObjectOwnership(instance_, QJSEngine::CppOwnership);
    return instance_;
}

void AppController::setAppearance(int mode) {
    mode = std::clamp(mode, 0, 2);
    if (mode == appearance_) return;
    appearance_ = mode;
    settings_.setValue(QStringLiteral("FieldworkAppearance"), QString::fromLatin1(kAppearance[mode]));
    emit appearanceChanged();
}

bool AppController::dark() const {
    if (appearance_ == 0) return QGuiApplication::styleHints()->colorScheme() != Qt::ColorScheme::Light;
    return appearance_ == 2;
}

QString AppController::preferencesJson() const {
    return settings_.value(QStringLiteral("editor/preferences"), QStringLiteral("{}")).toString();
}

QVariant AppController::setting(const QString &key, const QVariant &fallback) const { return settings_.value(key, fallback); }

void AppController::setSetting(const QString &key, const QVariant &value) { settings_.setValue(key, value); }

QString AppController::folderOf(const QString &path) const {
    QString folder = QDir::toNativeSeparators(QFileInfo(path).absolutePath());
    const QString home = QDir::toNativeSeparators(QDir::homePath());
    if (folder.startsWith(home, Qt::CaseInsensitive)) folder = QStringLiteral("~") + folder.mid(home.size());
    return folder;
}

QString AppController::baseNameOf(const QString &path) const { return QFileInfo(path).completeBaseName(); }

QQuickWindow *AppController::createWindow(const char *type, const QVariantMap &properties) {
    QQmlComponent component(engine_, QStringLiteral("Fieldwork"), QString::fromLatin1(type));
    QObject *object = component.createWithInitialProperties(properties);
    auto *window = qobject_cast<QQuickWindow *>(object);
    if (!window) {
        qWarning("%s", qPrintable(component.errorString()));
        delete object;
        return nullptr;
    }
    return window;
}

void AppController::alert(const QString &title, const QString &message) {
    if (auto *window = createWindow("MessageWindow", {{"heading", title}, {"message", message}})) window->show();
}

// MARK: Welcome and documents

void AppController::showWelcome(bool newShow) {
    if (!welcome_) welcome_ = createWindow("WelcomeWindow", {});
    if (!welcome_) return;
    welcome_->show();
    welcome_->raise();
    welcome_->requestActivate();
    if (newShow) emit newShowRequested(0);
}

void AppController::showNewShow(int step) {
    showWelcome();
    emit newShowRequested(step);
}

DocumentController *AppController::makeDocument() {
    auto *document = new DocumentController(recoveryRoot_, this);
    documents_.push_back(document);
    connect(document, &DocumentController::problem, this, [document](const QString &title, const QString &message) {
        if (document->window()) QMetaObject::invokeMethod(document->window(), "showProblem", Q_ARG(QVariant, title), Q_ARG(QVariant, message));
    });
    connect(document, &DocumentController::saved, this, [this, document] { addRecent(document->path()); });
    emit documentsChanged();
    return document;
}

void AppController::showEditor(DocumentController *document) {
    auto *window = createWindow("Main", {{"document", QVariant::fromValue(document)}, {"bridge", QVariant::fromValue(document->bridge())}});
    if (!window) return;
    document->setWindow(window);
    window->show();
    window->requestActivate();
    if (welcome_) welcome_->close();
}

DocumentController *AppController::openPath(const QString &path) {
    const QFileInfo info(path);
    for (const auto &document : documents_) {
        if (document && !document->path().isEmpty() && QFileInfo(document->path()) == info) {
            if (auto *window = document->window()) {
                window->raise();
                window->requestActivate();
            }
            return document;
        }
    }
    auto *document = makeDocument();
    // Small shows open before the progress window would be worth showing.
    QTimer::singleShot(250, document, [this, document] {
        if (document->isOpen()) return;
        if (auto *progress = createWindow("OpenProgressWindow", {{"document", QVariant::fromValue(document)}})) {
            progress->show();
            document->setProperty("progressWindow", QVariant::fromValue<QObject *>(progress));
        }
    });
    connect(document, &DocumentController::opened, this, [this, document] {
        if (auto *window = document->property("progressWindow").value<QObject *>()) window->deleteLater();
        addRecent(document->path());
        showEditor(document);
    });
    connect(document, &DocumentController::failed, this, [this, document](const QString &title, const QString &message) {
        if (auto *window = document->property("progressWindow").value<QObject *>()) window->deleteLater();
        std::erase(documents_, QPointer<DocumentController>(document));
        document->deleteLater();
        emit documentsChanged();
        alert(title, message);
        if (documents_.empty()) showWelcome();
    });
    document->beginOpen(info.absoluteFilePath(), preferencesJson());
    return document;
}

void AppController::open(const QUrl &file) {
    if (!file.isLocalFile()) return;
    openPath(file.toLocalFile());
}

void AppController::createShow(const QVariantMap &choices, const QUrl &audio) {
    auto *document = makeDocument();
    const QByteArray request = QJsonDocument(QJsonObject::fromVariantMap(choices)).toJson(QJsonDocument::Compact);
    const std::string extra = "\"newShow\":" + request.toStdString();
    try {
        document->adopt(fw::Editor::open({}, document->editorOptions(preferencesJson(), extra.c_str())));
    } catch (const fw::Error &e) {
        std::erase(documents_, QPointer<DocumentController>(document));
        delete document;
        alert(QStringLiteral("The show could not be created."), QString::fromUtf8(e.what()).section(QStringLiteral(": "), 1));
        return;
    }
    showEditor(document);
    if (audio.isLocalFile()) document->bridge()->importAudio(audio);
}

void AppController::openSample() {
    auto *document = makeDocument();
    try {
        document->adopt(fw::Editor::open({}, document->editorOptions(preferencesJson(), "\"sample\":true")));
    } catch (const fw::Error &e) {
        std::erase(documents_, QPointer<DocumentController>(document));
        delete document;
        alert(QStringLiteral("The sample could not be opened."), QString::fromUtf8(e.what()));
        return;
    }
    showEditor(document);
}

DocumentController *AppController::openFixture(int performers, int sets) {
    auto *document = makeDocument();
    document->adopt(fw::Editor::fixture(performers, sets));
    showEditor(document);
    return document;
}

void AppController::addRecent(const QString &path) {
    if (path.isEmpty()) return;
    const QString native = QDir::toNativeSeparators(QFileInfo(path).absoluteFilePath());
    recent_.removeAll(native);
    recent_.prepend(native);
    while (recent_.size() > kRecentLimit) recent_.removeLast();
    settings_.setValue(QStringLiteral("recentFiles"), recent_);
    emit recentFilesChanged();
}

void AppController::clearRecentFiles() {
    recent_.clear();
    settings_.remove(QStringLiteral("recentFiles"));
    emit recentFilesChanged();
}

// MARK: Crash recovery

void AppController::scanRecovery() {
    recoveries_.clear();
    const QDir root(recoveryRoot_);
    for (const QFileInfo &entry : root.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot)) {
        // A journal whose lock is held belongs to a Fieldwork that is still running.
        QLockFile lock(root.filePath(entry.fileName() + QStringLiteral(".lock")));
        if (!lock.tryLock(0)) continue;
        lock.unlock();
        try {
            const auto info = QJsonDocument::fromJson(QByteArray::fromStdString(fw::inspectRecovery(entry.absoluteFilePath().toStdString()))).object();
            if (info.value("empty").toBool()) {
                QDir(entry.absoluteFilePath()).removeRecursively();
                continue;
            }
            QVariantMap item = info.toVariantMap();
            item.insert(QStringLiteral("directory"), entry.absoluteFilePath());
            recoveries_.append(item);
        } catch (const fw::Error &e) {
            recoveries_.append(QVariantMap{{"directory", entry.absoluteFilePath()}, {"unreadable", true},
                                           {"error", QString::fromUtf8(e.what())}});
        }
    }
    emit recoveriesChanged();
}

void AppController::postponeRecovery(const QString &directory) {
    recoveries_.erase(std::remove_if(recoveries_.begin(), recoveries_.end(),
                                     [&](const QVariant &v) { return v.toMap().value("directory").toString() == directory; }),
                      recoveries_.end());
    emit recoveriesChanged();
}

void AppController::discardRecovery(const QString &directory) {
    QDir(directory).removeRecursively();
    postponeRecovery(directory);
}

void AppController::recover(const QString &directory) {
    auto *document = makeDocument();
    try {
        const std::string options = document->editorOptions(preferencesJson());
        std::string result;
        auto editor = fw::restoreRecovery(directory.toStdString(), options, &result);
        document->setSuggestedPath(QJsonDocument::fromJson(QByteArray::fromStdString(result)).object().value("file").toString());
        document->adopt(std::move(editor));
    } catch (const fw::Error &e) {
        std::erase(documents_, QPointer<DocumentController>(document));
        delete document;
        postponeRecovery(directory);
        alert(QStringLiteral("Recovery failed."), QString::fromUtf8(e.what()).section(QStringLiteral(": "), 1));
        return;
    }
    discardRecovery(directory);
    showEditor(document);
}

// MARK: Closing and quitting

void AppController::windowClosed(QObject *object) {
    auto *window = qobject_cast<QQuickWindow *>(object);
    if (window && window == welcome_) {
        welcome_->deleteLater();
        welcome_ = nullptr;
        maybeQuit();
        return;
    }
    for (auto it = documents_.begin(); it != documents_.end(); ++it) {
        if (*it && (*it)->window() == window) {
            DocumentController *document = *it;
            documents_.erase(it);
            if (window) window->deleteLater();
            document->deleteLater();
            emit documentsChanged();
            break;
        }
    }
    if (quitting_) {
        continueQuit();
        return;
    }
    if (documents_.empty() && !welcome_) showWelcome();
}

void AppController::quit() {
    quitting_ = true;
    continueQuit();
}

void AppController::continueQuit() {
    // Close one window at a time: each may ask about unsaved changes and be cancelled.
    for (const auto &document : documents_) {
        if (document && document->window()) {
            QTimer::singleShot(0, document->window(), [window = document->window()] { window->close(); });
            return;
        }
    }
    if (welcome_) welcome_->close();
    QCoreApplication::quit();
}

void AppController::maybeQuit() {
    if (documents_.empty()) QCoreApplication::quit();
}

} // namespace fw::app
