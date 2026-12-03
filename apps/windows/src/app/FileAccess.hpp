#pragma once
// Windows file access for documents (docs/WINDOWS_PLAN.md §10): while a show is open its file is
// held with a handle that lets others read but not write or delete it, and saves replace the file
// atomically from a flushed temporary beside it.

#include <QByteArray>
#include <QString>

#include <functional>

namespace fw::app {

class ExclusiveFile {
public:
    ExclusiveFile() = default;
    ExclusiveFile(const ExclusiveFile &) = delete;
    ExclusiveFile &operator=(const ExclusiveFile &) = delete;
    ~ExclusiveFile() { close(); }

    /// Opens `path` for reading and keeps other writers out. On failure `error` says why, in words
    /// for the user (for example, that another app has the file open).
    bool open(const QString &path, QString *error);
    /// Reads the whole file from the start, reporting bytes read and the total as it goes.
    bool readAll(QByteArray *out, const std::function<void(qint64, qint64)> &progress, QString *error);
    void close();
    bool isOpen() const { return handle_ != nullptr; }
    QString path() const { return path_; }

private:
    void *handle_ = nullptr;
    QString path_;
};

/// Writes `bytes` to a flushed temporary beside `path`, then replaces `path` with it in one step
/// (ReplaceFileW, or MoveFileExW for a new file). The old file is untouched if anything fails.
bool writeAtomically(const QString &path, const QByteArray &bytes, QString *error);

} // namespace fw::app
