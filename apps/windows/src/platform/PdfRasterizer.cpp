#include "PdfRasterizer.hpp"

#include <objbase.h>
#include <winrt/Windows.Data.Pdf.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Storage.Streams.h>

#include <vector>

namespace fw::platform {

namespace {

using winrt::Windows::Data::Pdf::PdfDocument;
using winrt::Windows::Data::Pdf::PdfPageRenderOptions;
using winrt::Windows::Storage::Streams::DataReader;
using winrt::Windows::Storage::Streams::DataWriter;
using winrt::Windows::Storage::Streams::InMemoryRandomAccessStream;

/// WinRT on this thread, in the multithreaded apartment so blocking waits are allowed.
void enterApartment() {
    thread_local const bool entered = [] {
        CoInitializeEx(nullptr, COINIT_MULTITHREADED);
        return true;
    }();
    (void)entered;
}

PdfDocument load(const QByteArray &pdf) {
    InMemoryRandomAccessStream stream;
    DataWriter writer(stream);
    const auto *data = reinterpret_cast<const uint8_t *>(pdf.constData());
    writer.WriteBytes(winrt::array_view<const uint8_t>(data, data + pdf.size()));
    writer.StoreAsync().get();
    writer.FlushAsync().get();
    writer.DetachStream();
    stream.Seek(0);
    return PdfDocument::LoadFromStreamAsync(stream).get();
}

} // namespace

int pdfPageCount(const QByteArray &pdf) {
    if (pdf.isEmpty()) return 0;
    enterApartment();
    try {
        return int(load(pdf).PageCount());
    } catch (const winrt::hresult_error &) {
        return 0;
    }
}

QImage renderPdfPage(const QByteArray &pdf, int index, int width) {
    if (pdf.isEmpty() || index < 0 || width <= 0) return {};
    enterApartment();
    try {
        const auto document = load(pdf);
        if (uint32_t(index) >= document.PageCount()) return {};
        const auto page = document.GetPage(uint32_t(index));
        PdfPageRenderOptions options;
        options.DestinationWidth(uint32_t(width));
        InMemoryRandomAccessStream out;
        page.RenderToStreamAsync(out, options).get(); // PNG
        const auto size = uint32_t(out.Size());
        DataReader reader(out.GetInputStreamAt(0));
        reader.LoadAsync(size).get();
        std::vector<uint8_t> png(size);
        reader.ReadBytes(png);
        return QImage::fromData(png.data(), int(png.size()), "PNG");
    } catch (const winrt::hresult_error &) {
        return {};
    }
}

PdfStore &PdfStore::shared() {
    static PdfStore store;
    return store;
}

void PdfStore::put(const QString &key, const QByteArray &pdf) {
    QMutexLocker lock(&mutex_);
    pdfs_.insert(key, pdf);
}

QByteArray PdfStore::get(const QString &key) const {
    QMutexLocker lock(&mutex_);
    return pdfs_.value(key);
}

void PdfStore::remove(const QString &key) {
    QMutexLocker lock(&mutex_);
    pdfs_.remove(key);
}

QImage PdfImageProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize) {
    const int slash = id.lastIndexOf(QLatin1Char('/'));
    const QString key = id.left(slash);
    const int page = id.mid(slash + 1).toInt();
    QImage image = renderPdfPage(PdfStore::shared().get(key), page, requestedSize.width() > 0 ? requestedSize.width() : 1200);
    if (size) *size = image.size();
    return image;
}

} // namespace fw::platform
