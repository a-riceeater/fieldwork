#include "SingleInstance.hpp"

#include <QCryptographicHash>
#include <QElapsedTimer>
#include <QThread>

#include <windows.h>

namespace fw::platform {

namespace {

constexpr ULONG_PTR kOpenFiles = 0x46574B31; // "FWK1"
const wchar_t kWindowClass[] = L"FieldworkSingleInstance";

std::wstring wide(const QString &text) { return text.toStdWString(); }

} // namespace

SingleInstance::SingleInstance(const QString &scope, QObject *parent) : QObject(parent) {
    // The scope (a settings directory) becomes a short hash: object names cannot hold backslashes.
    const QByteArray digest = QCryptographicHash::hash(scope.toLower().toUtf8(), QCryptographicHash::Sha256).toHex().left(16);
    name_ = QStringLiteral("Fieldwork-") + QString::fromLatin1(digest);
    // Local\ keeps the mutex to this logon session; message-only windows are per desktop already.
    mutex_ = CreateMutexW(nullptr, TRUE, wide(QStringLiteral("Local\\") + name_).c_str());
    if (!mutex_) return;
    primary_ = GetLastError() != ERROR_ALREADY_EXISTS;
    if (!primary_) return;

    WNDCLASSEXW type{};
    type.cbSize = sizeof(type);
    type.lpfnWndProc = reinterpret_cast<WNDPROC>(&SingleInstance::windowProc);
    type.hInstance = GetModuleHandleW(nullptr);
    type.lpszClassName = kWindowClass;
    RegisterClassExW(&type);
    window_ = CreateWindowExW(0, kWindowClass, wide(name_).c_str(), 0, 0, 0, 0, 0, HWND_MESSAGE, nullptr, type.hInstance, nullptr);
    if (window_) SetWindowLongPtrW(static_cast<HWND>(window_), GWLP_USERDATA, reinterpret_cast<LONG_PTR>(this));
}

SingleInstance::~SingleInstance() {
    if (window_) DestroyWindow(static_cast<HWND>(window_));
    if (mutex_) {
        if (primary_) ReleaseMutex(mutex_);
        CloseHandle(mutex_);
    }
}

bool SingleInstance::forward(const QStringList &files) const {
    // The running instance may still be starting: its window appears after the mutex.
    QElapsedTimer waited;
    waited.start();
    HWND target = nullptr;
    while (!(target = FindWindowExW(HWND_MESSAGE, nullptr, kWindowClass, wide(name_).c_str())) && waited.elapsed() < 5000)
        QThread::msleep(50);
    if (!target) return false;
    // This launch came from the user, so it may hand the foreground to the window that opens.
    DWORD process = 0;
    GetWindowThreadProcessId(target, &process);
    AllowSetForegroundWindow(process);
    const std::wstring text = wide(files.join(QLatin1Char('\n')));
    COPYDATASTRUCT data{kOpenFiles, static_cast<DWORD>((text.size() + 1) * sizeof(wchar_t)), const_cast<wchar_t *>(text.c_str())};
    DWORD_PTR answer = 0;
    return SendMessageTimeoutW(target, WM_COPYDATA, 0, reinterpret_cast<LPARAM>(&data), SMTO_ABORTIFHUNG, 10000, &answer) && answer == 1;
}

qintptr __stdcall SingleInstance::windowProc(void *window, unsigned message, quintptr wParam, qintptr lParam) {
    const HWND hwnd = static_cast<HWND>(window);
    if (message == WM_COPYDATA) {
        auto *self = reinterpret_cast<SingleInstance *>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
        const auto *data = reinterpret_cast<const COPYDATASTRUCT *>(lParam);
        if (!self || !data || data->dwData != kOpenFiles || data->cbData % sizeof(wchar_t) != 0) return 0;
        QString text = QString::fromWCharArray(static_cast<const wchar_t *>(data->lpData), int(data->cbData / sizeof(wchar_t)));
        while (text.endsWith(QChar(0))) text.chop(1);
        const QStringList files = text.isEmpty() ? QStringList() : text.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        // The sender waits on this call: answer now, open the files once it returns.
        QMetaObject::invokeMethod(self, [self, files] { emit self->received(files); }, Qt::QueuedConnection);
        return 1;
    }
    return DefWindowProcW(hwnd, message, static_cast<WPARAM>(wParam), static_cast<LPARAM>(lParam));
}

} // namespace fw::platform
