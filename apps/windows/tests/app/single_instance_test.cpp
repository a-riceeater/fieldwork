// One Fieldwork per session and profile (docs/WINDOWS_PLAN.md §11): with a show open, launching
// Fieldwork.exe again with another show opens it in the running process and exits; with the same
// show it exits without a second window (one writer); with no file it exits. Observes only window
// titles (EnumWindows); it sends no input. Opens windows, so it carries the gui label.
//
//   fw_single_instance_test Fieldwork.exe REPO_ROOT

#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QProcess>
#include <QTemporaryDir>
#include <QThread>

#include <cstdio>
#include <functional>

#include <windows.h>

namespace {

int failures = 0;

void check(bool ok, const char *what) {
    std::printf("%s  %s\n", ok ? "PASS" : "FAIL", what);
    std::fflush(stdout);
    if (!ok) ++failures;
}

/// Titles of the visible top-level windows of `pid`.
QStringList titles(qint64 pid) {
    struct Search {
        DWORD pid;
        QStringList titles;
    } search{static_cast<DWORD>(pid), {}};
    EnumWindows(
        [](HWND window, LPARAM context) -> BOOL {
            auto *s = reinterpret_cast<Search *>(context);
            DWORD owner = 0;
            GetWindowThreadProcessId(window, &owner);
            wchar_t text[512];
            if (owner == s->pid && IsWindowVisible(window) && GetWindowTextW(window, text, 512) > 0)
                s->titles << QString::fromWCharArray(text);
            return TRUE;
        },
        reinterpret_cast<LPARAM>(&search));
    return search.titles;
}

int count(const QStringList &list, const QString &prefix) {
    int n = 0;
    for (const QString &title : list) n += title.startsWith(prefix) ? 1 : 0;
    return n;
}

bool waitFor(const std::function<bool()> &condition, int ms) {
    QElapsedTimer timer;
    timer.start();
    while (!condition()) {
        if (timer.elapsed() > ms) return false;
        QThread::msleep(100);
    }
    return true;
}

} // namespace

int main(int argc, char *argv[]) {
    QCoreApplication app(argc, argv);
    if (argc < 3) {
        std::fprintf(stderr, "usage: fw_single_instance_test Fieldwork.exe REPO_ROOT\n");
        return 2;
    }
    const QString exe = QString::fromLocal8Bit(argv[1]);
    const QDir repo(QString::fromLocal8Bit(argv[2]));
    QTemporaryDir scratch;
    const QString profile = QDir(scratch.path()).filePath(QStringLiteral("profile"));
    QDir().mkpath(profile);
    const QString first = QDir(scratch.path()).filePath(QStringLiteral("First Light.fieldwork"));
    const QString second = QDir(scratch.path()).filePath(QStringLiteral("Paths.fieldwork"));
    if (!QFile::copy(repo.filePath(QStringLiteral("examples/first-light.fieldwork")), first) ||
        !QFile::copy(repo.filePath(QStringLiteral("spec/fixtures/paths.fieldwork")), second)) {
        std::fprintf(stderr, "could not copy the shows into %s\n", qPrintable(scratch.path()));
        return 2;
    }

    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert(QStringLiteral("FIELDWORK_PROFILE"), profile);
    env.insert(QStringLiteral("QSG_RHI_PREFER_SOFTWARE_RENDERER"), QStringLiteral("1"));
    const auto launch = [&](const QStringList &args) {
        auto *process = new QProcess(&app);
        process->setProcessEnvironment(env);
        process->setWorkingDirectory(scratch.path());
        process->start(exe, args);
        process->waitForStarted();
        return process;
    };
    const auto exitsAtOnce = [](QProcess *process) {
        return process->waitForFinished(20000) && process->exitStatus() == QProcess::NormalExit && process->exitCode() == 0;
    };

    QProcess *running = launch({first});
    const qint64 pid = running->processId();
    check(waitFor([&] { return count(titles(pid), QStringLiteral("First Light")) == 1; }, 60000), "the first launch opens its show");

    check(exitsAtOnce(launch({second})), "a launch with another show exits");
    check(waitFor([&] { return count(titles(pid), QStringLiteral("Paths")) == 1; }, 30000), "the running Fieldwork opens that show");

    check(exitsAtOnce(launch({first})), "a launch with an open show exits");
    QThread::msleep(2000);
    check(count(titles(pid), QStringLiteral("First Light")) == 1, "the open show keeps one window");

    check(exitsAtOnce(launch({})), "a launch with no show exits");
    check(running->state() == QProcess::Running, "the running Fieldwork keeps running");

    // Another profile is another Fieldwork (automated runs use their own).
    QTemporaryDir otherProfile;
    env.insert(QStringLiteral("FIELDWORK_PROFILE"), otherProfile.path());
    QProcess *separate = launch({second});
    check(!separate->waitForFinished(3000), "another settings profile runs on its own");
    separate->kill();
    separate->waitForFinished();

    running->kill();
    running->waitForFinished();
    std::printf("%d failure(s)\n", failures);
    return failures == 0 ? 0 : 1;
}
