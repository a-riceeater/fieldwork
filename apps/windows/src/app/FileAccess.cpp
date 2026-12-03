#include "FileAccess.hpp"

#include <QDir>
#include <QFileInfo>

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>

namespace fw::app {

namespace {

std::wstring native(const QString &path) { return QDir::toNativeSeparators(path).toStdWString(); }

QString describe(DWORD code, const QString &path) {
    const QString name = QFileInfo(path).fileName();
    switch (code) {
    case ERROR_SHARING_VIOLATION:
    case ERROR_LOCK_VIOLATION:
        return QStringLiteral("“%1” is open in another window or app. Close it there and try again.").arg(name);
    case ERROR_FILE_NOT_FOUND:
    case ERROR_PATH_NOT_FOUND:
        return QStringLiteral("“%1” could not be found.").arg(name);
    case ERROR_ACCESS_DENIED:
        return QStringLiteral("You don't have permission to use “%1”.").arg(name);
    case ERROR_DISK_FULL:
    case ERROR_HANDLE_DISK_FULL:
        return QStringLiteral("There is not enough disk space to save “%1”.").arg(name);
    default: {
        wchar_t *buffer = nullptr;
        FormatMessageW(FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS, nullptr, code, 0,
                       reinterpret_cast<wchar_t *>(&buffer), 0, nullptr);
        QString text = buffer ? QString::fromWCharArray(buffer).trimmed() : QStringLiteral("Error %1").arg(code);
        if (buffer) LocalFree(buffer);
        return QStringLiteral("“%1”: %2").arg(name, text);
    }
    }
}

} // namespace

bool ExclusiveFile::open(const QString &path, QString *error) {
    close();
    HANDLE h = CreateFileW(native(path).c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING,
                           FILE_ATTRIBUTE_NORMAL | FILE_FLAG_SEQUENTIAL_SCAN, nullptr);
    if (h == INVALID_HANDLE_VALUE) {
        if (error) *error = describe(GetLastError(), path);
        return false;
    }
    handle_ = h;
    path_ = path;
    return true;
}

bool ExclusiveFile::readAll(QByteArray *out, const std::function<void(qint64, qint64)> &progress, QString *error) {
    auto h = static_cast<HANDLE>(handle_);
    LARGE_INTEGER size{};
    if (!GetFileSizeEx(h, &size) || size.QuadPart > (qint64(1) << 31)) {
        if (error) *error = describe(GetLastError(), path_);
        return false;
    }
    LARGE_INTEGER zero{};
    SetFilePointerEx(h, zero, nullptr, FILE_BEGIN);
    out->resize(qsizetype(size.QuadPart));
    qint64 done = 0;
    if (progress) progress(0, size.QuadPart);
    while (done < size.QuadPart) {
        const DWORD chunk = DWORD(std::min<qint64>(size.QuadPart - done, 4 << 20));
        DWORD read = 0;
        if (!ReadFile(h, out->data() + done, chunk, &read, nullptr) || read == 0) {
            if (error) *error = describe(GetLastError(), path_);
            return false;
        }
        done += read;
        if (progress) progress(done, size.QuadPart);
    }
    return true;
}

void ExclusiveFile::close() {
    if (handle_) CloseHandle(static_cast<HANDLE>(handle_));
    handle_ = nullptr;
}

bool writeAtomically(const QString &path, const QByteArray &bytes, QString *error) {
    const QFileInfo info(path);
    const QString temporary = info.absoluteDir().filePath(QStringLiteral(".~%1.saving").arg(info.fileName()));
    HANDLE h = CreateFileW(native(temporary).c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_HIDDEN, nullptr);
    if (h == INVALID_HANDLE_VALUE) {
        if (error) *error = describe(GetLastError(), path);
        return false;
    }
    qint64 written = 0;
    bool ok = true;
    while (ok && written < bytes.size()) {
        DWORD n = 0;
        ok = WriteFile(h, bytes.constData() + written, DWORD(std::min<qint64>(bytes.size() - written, 16 << 20)), &n, nullptr) && n > 0;
        written += n;
    }
    ok = ok && FlushFileBuffers(h);
    DWORD code = ok ? 0 : GetLastError();
    CloseHandle(h);
    if (ok) {
        SetFileAttributesW(native(temporary).c_str(), FILE_ATTRIBUTE_NORMAL);
        if (info.exists())
            ok = ReplaceFileW(native(path).c_str(), native(temporary).c_str(), nullptr, REPLACEFILE_IGNORE_MERGE_ERRORS, nullptr, nullptr);
        else
            ok = MoveFileExW(native(temporary).c_str(), native(path).c_str(), MOVEFILE_WRITE_THROUGH);
        if (!ok) code = GetLastError();
    }
    if (!ok) {
        DeleteFileW(native(temporary).c_str());
        if (error) *error = describe(code, path);
    }
    return ok;
}

} // namespace fw::app
