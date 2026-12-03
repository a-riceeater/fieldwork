// W0 prototype entry point. Command line:
//   --performers N --sets M   profiling fixture size (default 350 × 150)
//   --screenshot FILE         save the window after it settles, then quit
//   --benchmark SECONDS       play from the start, print canvas timings each second, then quit
//   --light                   light appearance

#include "fw/core.hpp"
#include "models/EditorBridge.hpp"

#include <QCommandLineParser>
#include <QElapsedTimer>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQuickWindow>
#include <QTimer>

#include <cstdio>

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
    parser.addOptions({performers, sets, screenshot, benchmark, light});
    parser.process(app);

    fw::requireAbi();
    auto *bridge = new fw::models::EditorBridge(
        fw::Session::fixture(parser.value(performers).toInt(), parser.value(sets).toInt()), &app);

    QQmlApplicationEngine engine;
    engine.setInitialProperties({{"bridge", QVariant::fromValue(bridge)}, {"dark", !parser.isSet(light)}});
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app, [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    engine.loadFromModule("Fieldwork", "Main");
    if (engine.rootObjects().isEmpty()) return 1;
    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());

    QObject::connect(window, &QQuickWindow::frameSwapped, window, [&startup, window] {
        static bool first = true;
        if (!first) return;
        first = false;
        std::printf("first frame after %lld ms (%s, dpr %.2f)\n", startup.elapsed(),
                    qPrintable(window->rendererInterface()->graphicsApi() == QSGRendererInterface::Direct3D11 ? QStringLiteral("Direct3D 11")
                                                                                                             : QStringLiteral("other")),
                    window->effectiveDevicePixelRatio());
        std::fflush(stdout);
    });

    if (parser.isSet(screenshot)) {
        const QString file = parser.value(screenshot);
        QTimer::singleShot(1500, window, [window, file] {
            window->grabWindow().save(file);
            QCoreApplication::quit();
        });
    }
    if (parser.isSet(benchmark)) {
        const int seconds = parser.value(benchmark).toInt();
        bridge->setPlaying(true);
        auto *canvas = window->findChild<QObject *>(QStringLiteral("canvas"));
        auto *report = new QTimer(window);
        QObject::connect(report, &QTimer::timeout, window, [canvas] {
            std::printf("%s\n", qPrintable(canvas->property("stats").toString()));
            std::fflush(stdout);
        });
        report->start(1000);
        QTimer::singleShot(seconds * 1000 + 200, window, [] { QCoreApplication::quit(); });
    }
    return app.exec();
}
