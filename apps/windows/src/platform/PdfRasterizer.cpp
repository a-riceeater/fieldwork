#include "PdfRasterizer.hpp"

#include <objbase.h>
#include <d2d1_1.h>
#include <d3d11.h>
#include <dxgi.h>
#include <windows.data.pdf.interop.h>
#include <wrl/client.h>
#include <winrt/Windows.Data.Pdf.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Storage.Streams.h>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <vector>

namespace fw::platform {

namespace {

using winrt::Windows::Data::Pdf::PdfDocument;
using winrt::Windows::Storage::Streams::DataWriter;
using winrt::Windows::Storage::Streams::InMemoryRandomAccessStream;

/// WinRT for the length of one call, in the multithreaded apartment so blocking waits are allowed.
struct Apartment {
    HRESULT hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    ~Apartment() {
        if (SUCCEEDED(hr)) CoUninitialize();
    }
};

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
    Apartment apartment;
    try {
        return int(load(pdf).PageCount());
    } catch (const winrt::hresult_error &) {
        return 0;
    }
}

QImage renderPdfPage(const QByteArray &pdf, int index, int width) {
    using Microsoft::WRL::ComPtr;
    if (pdf.isEmpty() || index < 0 || width <= 0) return {};
    Apartment apartment;
    try {
        const auto document = load(pdf);
        if (uint32_t(index) >= document.PageCount()) return {};
        const auto page = document.GetPage(uint32_t(index));
        const auto size = page.Size();
        if (size.Width <= 0 || size.Height <= 0) return {};
        const UINT32 w = UINT32(width);
        const UINT32 h = UINT32(std::max(1.0, std::round(double(width) * size.Height / size.Width)));

        // A software (WARP) device this call owns: RenderToStreamAsync keeps its own GPU device
        // alive until process exit, and some display drivers fail while that device is torn down.
        ComPtr<ID3D11Device> d3d;
        if (FAILED(D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr, D3D11_CREATE_DEVICE_BGRA_SUPPORT, nullptr, 0,
                                     D3D11_SDK_VERSION, &d3d, nullptr, nullptr))) return {};
        ComPtr<IDXGIDevice> dxgi;
        if (FAILED(d3d.As(&dxgi))) return {};
        const D2D1_CREATION_PROPERTIES creation{D2D1_THREADING_MODE_SINGLE_THREADED, D2D1_DEBUG_LEVEL_NONE,
                                                D2D1_DEVICE_CONTEXT_OPTIONS_NONE};
        ComPtr<ID2D1Device> d2d;
        ComPtr<ID2D1DeviceContext> context;
        ComPtr<IPdfRendererNative> renderer;
        if (FAILED(D2D1CreateDevice(dxgi.Get(), creation, &d2d)) ||
            FAILED(d2d->CreateDeviceContext(D2D1_DEVICE_CONTEXT_OPTIONS_NONE, &context)) ||
            FAILED(PdfCreateRenderer(dxgi.Get(), &renderer))) return {};

        const D2D1_PIXEL_FORMAT format{DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED};
        const D2D1_BITMAP_PROPERTIES1 targetProps{format, 96, 96, D2D1_BITMAP_OPTIONS_TARGET, nullptr};
        const D2D1_BITMAP_PROPERTIES1 readProps{format, 96, 96, D2D1_BITMAP_OPTIONS_CPU_READ | D2D1_BITMAP_OPTIONS_CANNOT_DRAW,
                                                nullptr};
        ComPtr<ID2D1Bitmap1> target, readable;
        if (FAILED(context->CreateBitmap(D2D1::SizeU(w, h), nullptr, 0, targetProps, &target)) ||
            FAILED(context->CreateBitmap(D2D1::SizeU(w, h), nullptr, 0, readProps, &readable))) return {};
        context->SetTarget(target.Get());
        context->BeginDraw();
        context->Clear(D2D1::ColorF(D2D1::ColorF::White));
        PDF_RENDER_PARAMS params{};
        params.DestinationWidth = w;
        params.DestinationHeight = h;
        params.BackgroundColor = D2D1::ColorF(D2D1::ColorF::White);
        params.IgnoreHighContrast = TRUE; // the preview shows the printed page
        const HRESULT drawn = renderer->RenderPageToDeviceContext(winrt::get_unknown(page), context.Get(), &params);
        if (FAILED(context->EndDraw()) || FAILED(drawn)) return {};
        context->SetTarget(nullptr);
        if (FAILED(readable->CopyFromBitmap(nullptr, target.Get(), nullptr))) return {};
        D2D1_MAPPED_RECT mapped{};
        if (FAILED(readable->Map(D2D1_MAP_OPTIONS_READ, &mapped))) return {};
        QImage image(int(w), int(h), QImage::Format_ARGB32_Premultiplied);
        for (UINT32 y = 0; y < h; ++y)
            std::memcpy(image.scanLine(int(y)), mapped.bits + size_t(y) * mapped.pitch, size_t(w) * 4);
        readable->Unmap();
        return image;
    } catch (const winrt::hresult_error &) {
        return {};
    }
}

void releasePdfRuntime() { winrt::clear_factory_cache(); }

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
