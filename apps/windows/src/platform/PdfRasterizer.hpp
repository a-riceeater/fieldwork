#pragma once
// PDF pages to images through Windows.Data.Pdf (docs/WINDOWS_PLAN.md §10; Qt PDF is GPLv3). The
// core writes the PDF; this only draws its pages for the export sheet's preview. The WinRT calls
// block, so call these off the GUI thread: the QML image loader and the thread pool are fine.

#include <QByteArray>
#include <QHash>
#include <QImage>
#include <QMutex>
#include <QQuickImageProvider>
#include <QString>

namespace fw::platform {

/// Pages in `pdf`; 0 when it cannot be read.
int pdfPageCount(const QByteArray &pdf);
/// Page `index` at `width` pixels wide (aspect kept); null when it cannot be drawn.
QImage renderPdfPage(const QByteArray &pdf, int index, int width);

/// Releases the WinRT factories the preview used; call once before the process exits.
void releasePdfRuntime();

/// PDFs the preview shows, by key. Thread-safe.
class PdfStore {
public:
    static PdfStore &shared();
    void put(const QString &key, const QByteArray &pdf);
    QByteArray get(const QString &key) const;
    void remove(const QString &key);

private:
    mutable QMutex mutex_;
    QHash<QString, QByteArray> pdfs_;
};

/// image://pdf/<key>/<page> for QML; load it with `asynchronous: true`.
class PdfImageProvider : public QQuickImageProvider {
public:
    PdfImageProvider() : QQuickImageProvider(QQuickImageProvider::Image) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;
};

} // namespace fw::platform
