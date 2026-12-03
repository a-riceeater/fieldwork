// W0 prototype entry point. Command line:
//   --open FILE               open a .fieldwork show instead of the fixture
//   --size WxH                initial window size in device-independent pixels
//   --performers N --sets M   profiling fixture size (default 350 × 150)
//   --screenshot FILE         save the window after it settles, then quit
//   --crop X,Y,W,H            crop the screenshot (device pixels), to inspect high-DPI output 1:1
//   --benchmark SECONDS       play from the start, print canvas timings each second, then quit
//   --light                   light appearance
//   --field 0|1|2|3           default, grass, paper or textured grass field (Qt reserves --style)
//   --labels                  always show performer labels
//   --report FILE             append startup and benchmark lines to FILE (a GUI-subsystem
//                             process has no reliable stdout)

#include "fw/core.hpp"
#include "models/EditorBridge.hpp"

#include <QCommandLineParser>
#include <QElapsedTimer>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTimer>

#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QSettings>
#include <QFontDatabase>
#include <QTextStream>

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <span>
#include <memory>

namespace {
QString reportPath;

void report(const QString &line) {
    std::printf("%s\n", qPrintable(line));
    std::fflush(stdout);
    if (reportPath.isEmpty()) return;
    QFile file(reportPath);
    if (file.open(QIODevice::Append | QIODevice::Text)) QTextStream(&file) << line << '\n';
}
} // namespace

int main(int argc, char *argv[]) {
    QElapsedTimer startup;
    startup.start();
    QGuiApplication::setHighDpiScaleFactorRoundingPolicy(Qt::HighDpiScaleFactorRoundingPolicy::PassThrough);
    QQuickWindow::setGraphicsApi(QSGRendererInterface::Direct3D11);
    QGuiApplication app(argc, argv);
    QGuiApplication::setApplicationName(QStringLiteral("Fieldwork"));
    QGuiApplication::setOrganizationName(QStringLiteral("Fieldwork"));

    QCommandLineParser parser;
    parser.addHelpOption();
    QCommandLineOption performers("performers", "Fixture performers.", "N", "350");
    QCommandLineOption sets("sets", "Fixture sets.", "M", "150");
    QCommandLineOption screenshot("screenshot", "Save the window to FILE and quit.", "FILE");
    QCommandLineOption benchmark("benchmark", "Play for SECONDS, print timings and quit.", "SECONDS");
    QCommandLineOption light("light", "Light appearance.");
    QCommandLineOption reportFile("report", "Append measurements to FILE.", "FILE");
    QCommandLineOption style("field", "Field style: 0 default, 1 grass, 2 paper, 3 textured grass.", "N", "0");
    QCommandLineOption labels("labels", "Always show performer labels.");
    QCommandLineOption crop("crop", "Crop the screenshot to X,Y,W,H device pixels.", "RECT");
    QCommandLineOption openFile("open", "Open a .fieldwork show.", "FILE");
    QCommandLineOption size("size", "Initial window size, WxH.", "SIZE");
    parser.addOptions({performers, sets, screenshot, benchmark, light, reportFile, style, labels, crop, openFile, size});
    parser.process(app);
    reportPath = parser.value(reportFile);

    QDirIterator fonts(QStringLiteral(":/fonts"), {QStringLiteral("*.ttf")});
    while (fonts.hasNext()) QFontDatabase::addApplicationFont(fonts.next());
    QFont font(QStringLiteral("Inter"));
    font.setPixelSize(12);
    font.setHintingPreference(QFont::PreferNoHinting);
    QGuiApplication::setFont(font);

    fw::requireAbi();
    // Per-user editor preferences (labels, field style, ...) round-trip through the core as JSON.
    const QString preferences = QSettings().value(QStringLiteral("editor/preferences"), QStringLiteral("{}")).toString();
    const std::string options = "{\"preferences\":" + preferences.toStdString() + "}";
    QString documentPath;
    fw::Editor editor = [&] {
        if (parser.isSet(openFile)) {
            QFile file(parser.value(openFile));
            if (!file.open(QIODevice::ReadOnly)) {
                report(QStringLiteral("cannot read %1").arg(file.fileName()));
                std::exit(1);
            }
            documentPath = QFileInfo(file).absoluteFilePath();
            const QByteArray bytes = file.readAll();
            return fw::Editor::open(std::as_bytes(std::span(bytes.constData(), size_t(bytes.size()))), options);
        }
        return fw::Editor::fixture(parser.value(performers).toInt(), parser.value(sets).toInt());
    }();
    auto *bridge = new fw::models::EditorBridge(std::move(editor), documentPath, &app);

    QQmlApplicationEngine engine;
    // Explicit view flags (screenshots, benchmarks) set the editor's preferences.
    if (parser.isSet(style)) {
        static const char *const styles[] = {"dark", "grass", "paper", "texturedGrass"};
        bridge->intent({{"type", "fieldStyle"}, {"style", styles[std::clamp(parser.value(style).toInt(), 0, 3)]}});
    }
    if (parser.isSet(labels)) bridge->intent({{"type", "preference"}, {"key", "alwaysShowLabels"}, {"value", true}});
    engine.setInitialProperties({{"bridge", QVariant::fromValue(bridge)}, {"dark", !parser.isSet(light)}});
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app, [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.loadFromModule("Fieldwork", "Main");
    if (engine.rootObjects().isEmpty()) return 1;
    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
    if (const QStringList wh = parser.value(size).split(QLatin1Char('x')); wh.size() == 2) window->resize(wh[0].toInt(), wh[1].toInt());

    QObject::connect(window, &QQuickWindow::frameSwapped, window, [&startup, window] {
        static bool first = true;
        if (!first) return;
        first = false;
        const bool d3d11 = window->rendererInterface()->graphicsApi() == QSGRendererInterface::Direct3D11;
        report(QStringLiteral("first frame after %1 ms (%2, dpr %3)")
                   .arg(startup.elapsed())
                   .arg(d3d11 ? QStringLiteral("Direct3D 11") : QStringLiteral("other"))
                   .arg(window->effectiveDevicePixelRatio(), 0, 'f', 2));
    });

    if (parser.isSet(screenshot)) {
        const QString file = parser.value(screenshot);
        const QStringList r = parser.value(crop).split(QLatin1Char(','));
        const QRect cropRect = r.size() == 4 ? QRect(r[0].toInt(), r[1].toInt(), r[2].toInt(), r[3].toInt()) : QRect();
        QTimer::singleShot(1500, window, [window, file, cropRect] {
            QImage image = window->grabWindow();
            if (cropRect.isValid()) image = image.copy(cropRect);
            image.save(file);
            QCoreApplication::quit();
        });
    }
    if (parser.isSet(benchmark)) {
        const int seconds = parser.value(benchmark).toInt();
        bridge->setPlaying(true);
        auto *canvas = window->property("canvasItem").value<QObject *>();
        if (!canvas) return 1;
        // When the window is not exposed (display asleep, remote session without a desktop), the
        // render loop stops; frames are then driven synchronously through grabWindow(), which runs
        // the same polish, sync and render steps plus a readback.
        auto *driver = new QTimer(window);
        auto grabs = std::make_shared<std::pair<int, double>>(0, 0.0);
        QObject::connect(driver, &QTimer::timeout, window, [window, bridge, grabs] {
            if (window->isExposed()) return;
            QElapsedTimer timer;
            timer.start();
            bridge->tick();
            window->grabWindow();
            grabs->first += 1;
            grabs->second += timer.nsecsElapsed() / 1e6;
        });
        driver->start(16);
        auto *ticker = new QTimer(window);
        auto *timeline = window->property("timelineItem").value<QObject *>();
        QObject::connect(ticker, &QTimer::timeout, window, [canvas, timeline, window, grabs] {
            QString line = canvas->property("stats").toString();
            if (timeline) line += QStringLiteral(" · ") + timeline->property("stats").toString();
            if (!window->isExposed() && grabs->first > 0)
                line += QStringLiteral(" · offscreen: %1 grabs, %2 ms each").arg(grabs->first).arg(grabs->second / grabs->first, 0, 'f', 2);
            *grabs = {0, 0.0};
            report(line);
        });
        ticker->start(1000);
        QTimer::singleShot(seconds * 1000 + 200, window, [] { QCoreApplication::quit(); });
    }
    return app.exec();
}
