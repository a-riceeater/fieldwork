#pragma once
// One Fieldwork per user session and settings profile (docs/WINDOWS_PLAN.md §11), as on the Mac,
// where Launch Services hands every Open to the running app. The first process owns a named
// mutex and a message-only window; a later launch (Explorer's Open on a .fieldwork, a pinned
// taskbar icon) sends its files to that window with WM_COPYDATA, lets it take the foreground and
// exits. The running app opens them, or brings an already open show forward, so one file never
// has two writers.

#include <QObject>
#include <QStringList>

namespace fw::platform {

class SingleInstance : public QObject {
    Q_OBJECT

public:
    /// `scope` separates instances that keep different settings (FIELDWORK_PROFILE).
    explicit SingleInstance(const QString &scope, QObject *parent = nullptr);
    ~SingleInstance() override;

    /// No other Fieldwork runs in this session with this scope.
    bool isPrimary() const { return mutex_ != nullptr && primary_; }
    /// From a later launch: hands `files` (absolute paths; none to just bring Fieldwork forward)
    /// to the running instance. False when it could not be reached within a few seconds.
    bool forward(const QStringList &files) const;

signals:
    /// In the running instance: a later launch asked for these files (possibly none).
    void received(const QStringList &files);

private:
    static qintptr __stdcall windowProc(void *window, unsigned message, quintptr wParam, qintptr lParam);

    QString name_;
    void *mutex_ = nullptr;
    void *window_ = nullptr;
    bool primary_ = false;
};

} // namespace fw::platform
