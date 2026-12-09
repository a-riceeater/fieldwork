// Fieldwork for Windows. With no arguments it offers crash recovery and shows the Welcome window;
// a file argument (Explorer's Open) opens that show. FIELDWORK_PROFILE=DIR keeps settings and
// crash recovery in DIR instead of %APPDATA%. Development options:
//   --open FILE               open a .fieldwork show (screenshots and benchmarks use it)
//   --size WxH                initial window size in device-independent pixels
//   --performers N --sets M   profiling fixture size (default 350 × 150), used without --open
//   --screenshot FILE         save the window after it settles, then quit
//   --crop X,Y,W,H            crop the screenshot (device pixels), to inspect high-DPI output 1:1
//   --benchmark SECONDS       play from the start, print canvas timings each second, then quit
//   --light                   light appearance for this run
//   --field 0|1|2|3           default, grass, paper or textured grass field (Qt reserves --style)
//   --labels                  always show performer labels
//   --welcome                 screenshot the Welcome window instead of an editor
//   --new-show STEP           screenshot the New Show flow at step 0–3
//   --report FILE             append startup and benchmark lines to FILE (a GUI-subsystem
//                             process has no reliable stdout)

#include "AppController.hpp"
#include "AudioDecoder.hpp"
#include "DrillImportController.hpp"
#include "fw/core.hpp"
#include "models/EditorBridge.hpp"
#include "platform/CanvasAccessibility.hpp"
#include "platform/PdfRasterizer.hpp"
#include "platform/SingleInstance.hpp"

#include <QAccessible>
#include <QMetaEnum>
#include <QCommandLineParser>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QThreadPool>
#include <QTimer>
#include <QFileInfo>
#include <QUrl>

#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFontDatabase>
#include <QSettings>
#include <QStandardPaths>
#include <QTextStream>

#include <algorithm>
#include <cstdio>
#include <cstdlib>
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

/// What a screen reader would walk: role, name and description of every element, indented by depth.
/// Read in process through QAccessible, so checking it never drives the desktop.
void writeAccessibilityTree(QQuickWindow *window, const QString &path) {
    QFile file(path);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Text)) return;
    QTextStream out(&file);
    const auto walk = [&](const auto &self, QAccessibleInterface *node, int depth) -> void {
        if (!node || !node->isValid() || node->state().invisible || depth > 40) return;
        const QString role = QString::fromLatin1(QMetaEnum::fromType<QAccessible::Role>().valueToKey(node->role()));
        const QString name = node->text(QAccessible::Name), description = node->text(QAccessible::Description);
        const bool ignored = name.isEmpty() && description.isEmpty() && node->childCount() == 0;
        if (!ignored) {
            out << QString(depth * 2, QLatin1Char(' ')) << role << QStringLiteral(" \"") << name << QLatin1Char('"');
            if (!description.isEmpty()) out << QStringLiteral(" - ") << description;
            if (node->state().selected) out << QStringLiteral(" [selected]");
            out << Qt::endl;
        }
        for (int i = 0; i < node->childCount(); ++i) self(self, node->child(i), depth + 1);
    };
    walk(walk, QAccessible::queryAccessibleInterface(window), 0);
}

int main(int argc, char *argv[]) {
    QElapsedTimer startup;
    startup.start();
    QGuiApplication::setHighDpiScaleFactorRoundingPolicy(Qt::HighDpiScaleFactorRoundingPolicy::PassThrough);
    QQuickWindow::setGraphicsApi(QSGRendererInterface::Direct3D11);
    QGuiApplication app(argc, argv);
    QGuiApplication::setApplicationName(QStringLiteral("Fieldwork"));
    QGuiApplication::setOrganizationName(QStringLiteral("Fieldwork"));
    // Media Foundation decodes MP3 imports and every show's audio for playback.
    std::unique_ptr<fw::audio::MediaFoundation> mediaFoundation;
    try {
        mediaFoundation = std::make_unique<fw::audio::MediaFoundation>();
    } catch (const std::exception &) {
    }
    // Settings live in %APPDATA%\Fieldwork\Fieldwork.ini (docs/WINDOWS_PLAN.md §10). FIELDWORK_PROFILE
    // points settings and crash recovery elsewhere, for automated runs.
    QSettings::setDefaultFormat(QSettings::IniFormat);
    if (const QString profile = qEnvironmentVariable("FIELDWORK_PROFILE"); !profile.isEmpty())
        QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, profile);

    QCommandLineParser parser;
    parser.addHelpOption();
    QCommandLineOption performers("performers", "Fixture performers.", "N", "350");
    QCommandLineOption sets("sets", "Fixture sets.", "M", "150");
    QCommandLineOption screenshot("screenshot", "Save the window to FILE and quit.", "FILE");
    QCommandLineOption benchmark("benchmark", "Play for SECONDS, print timings and quit.", "SECONDS");
    QCommandLineOption light("light", "Light appearance.");
    QCommandLineOption dark("dark", "Dark appearance, whatever the Windows theme.");
    QCommandLineOption reportFile("report", "Append measurements to FILE.", "FILE");
    QCommandLineOption style("field", "Field style: 0 default, 1 grass, 2 paper, 3 textured grass.", "N", "0");
    QCommandLineOption labels("labels", "Always show performer labels.");
    QCommandLineOption crop("crop", "Crop the screenshot to X,Y,W,H device pixels, or to the field canvas with \"canvas\".", "RECT");
    QCommandLineOption openFile("open", "Open a .fieldwork show.", "FILE");
    QCommandLineOption size("size", "Initial window size, WxH.", "SIZE");
    QCommandLineOption welcome("welcome", "Screenshot the Welcome window.");
    QCommandLineOption newShow("new-show", "Screenshot the New Show flow at STEP.", "STEP");
    QCommandLineOption intents("intent", "Send an editor intent (JSON) after opening; repeatable.", "JSON");
    QCommandLineOption canvasCommands("canvas-command", "Run a canvas command (fitSelection, zoomIn, ...) once shown; repeatable.", "NAME");
    QCommandLineOption actions("action", "Run a menu action (projectSettings, exportCoordinates, ...) once shown; repeatable.", "NAME");
    QCommandLineOption audioFile("audio", "Import an audio file into the opened show.", "FILE");
    QCommandLineOption wait("wait", "Milliseconds before the screenshot (default 1500).", "MS");
    QCommandLineOption importFile("import", "Show the Import Drill window for a .3du drill.", "FILE");
    QCommandLineOption importTo("import-to", "With --import: convert to this show, open it and show the report.", "FILE");
    QCommandLineOption importChoices("import-choice", "With --import: set a dialog choice, such as exportMusicXML=true.", "KEY=VALUE");
    QCommandLineOption exportPdf("export-pdf", "Write the show's coordinate PDF (the Export sheet's defaults) to FILE and quit.", "FILE");
    QCommandLineOption accessibilityTree("accessibility-tree", "With --screenshot: write the window's accessibility tree to FILE.", "FILE");
    QCommandLineOption reduceMotion("reduce-motion", "Behave as if Windows animation effects were off.");
    QCommandLineOption highContrast("high-contrast", "Behave as if a Windows contrast theme were on.");
    QCommandLineOption qtDialogs("qt-dialogs", "Choose files in Qt's dialog inside the window rather than the Windows one (UI Automation runs).");
    parser.addOptions({performers, sets, screenshot, benchmark, light, dark, reportFile, style, labels, crop, openFile, size, welcome, newShow, intents,
                       canvasCommands, actions, audioFile, wait, importFile, importTo, importChoices, exportPdf, accessibilityTree, reduceMotion,
                       highContrast, qtDialogs});
    parser.addPositionalArgument("file", "A .fieldwork show to open.", "[file]");
    parser.process(app);
    reportPath = parser.value(reportFile);
    if (parser.isSet(qtDialogs)) QCoreApplication::setAttribute(Qt::AA_DontUseNativeDialogs);

    // A launch while Fieldwork runs (same user session and settings) hands its files to that
    // Fieldwork and exits; scripted runs always stand alone.
    const bool interactive = !(parser.isSet(screenshot) || parser.isSet(benchmark) || parser.isSet(openFile) || parser.isSet(importFile) ||
                               parser.isSet(exportPdf) || parser.isSet(welcome) || parser.isSet(newShow));
    std::unique_ptr<fw::platform::SingleInstance> instance;
    if (interactive) {
        const QString profile = qEnvironmentVariable("FIELDWORK_PROFILE");
        instance = std::make_unique<fw::platform::SingleInstance>(
            profile.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) : QDir(profile).absolutePath());
        if (!instance->isPrimary()) {
            QStringList files;
            for (const QString &file : parser.positionalArguments()) files << QFileInfo(file).absoluteFilePath();
            if (instance->forward(files)) return 0;
            // Unreachable (hung or still starting): open here; the file lock still keeps one writer.
        }
    }

    QDirIterator fonts(QStringLiteral(":/fonts"), {QStringLiteral("*.ttf")});
    while (fonts.hasNext()) QFontDatabase::addApplicationFont(fonts.next());
    QFont font(QStringLiteral("Inter"));
    font.setPixelSize(12);
    font.setHintingPreference(QFont::PreferNoHinting);
    QGuiApplication::setFont(font);

    fw::requireAbi();
    fw::platform::installCanvasAccessibility(); // before any window, ahead of Qt Quick's factory
    // Windows close one at a time and the app decides when to quit (unsaved-changes prompts).
    QGuiApplication::setQuitOnLastWindowClosed(false);
    QQmlEngine engine;
    engine.addImageProvider(QStringLiteral("pdf"), new fw::platform::PdfImageProvider);
    QObject::connect(&engine, &QQmlEngine::quit, &app, &QCoreApplication::quit);
    fw::app::AppController controller(&engine);
    if (parser.isSet(light)) controller.setSessionAppearance(1);
    else if (parser.isSet(dark)) controller.setSessionAppearance(2);
    if (parser.isSet(reduceMotion) || parser.isSet(highContrast))
        controller.forceAccessibility(parser.isSet(reduceMotion), parser.isSet(highContrast));

    const bool scripted = parser.isSet(screenshot) || parser.isSet(benchmark) || parser.isSet(openFile) || parser.isSet(importFile) ||
                          parser.isSet(exportPdf);
    if (!scripted || parser.isSet(welcome) || parser.isSet(newShow)) {
        controller.scanRecovery();
        if (!parser.positionalArguments().isEmpty()) controller.openPath(parser.positionalArguments().first());
        else controller.showWelcome();
    }
    if (instance && instance->isPrimary())
        QObject::connect(instance.get(), &fw::platform::SingleInstance::received, &controller, &fw::app::AppController::activate);

    QQuickWindow *window = nullptr;
    fw::models::EditorBridge *bridge = nullptr;
    if (parser.isSet(newShow)) {
        controller.showNewShow(parser.value(newShow).toInt());
        window = controller.welcomeWindow();
    } else if (parser.isSet(welcome)) {
        window = controller.welcomeWindow();
    } else if (parser.isSet(importFile)) {
        window = controller.importDrill(parser.value(importFile));
        if (window && parser.isSet(importTo)) {
            // Convert as Convert would, then capture the editor with the report over it.
            window->setProperty("showDestination", parser.value(importTo));
            for (const QString &choice : parser.values(importChoices)) {
                const QString key = choice.section(QLatin1Char('='), 0, 0), value = choice.section(QLatin1Char('='), 1);
                window->setProperty(key.toUtf8(), value == QLatin1String("true") ? QVariant(true) : QVariant(value));
            }
            auto *importer = window->property("importer").value<fw::app::DrillImportController *>();
            QEventLoop loop;
            fw::app::DocumentController *document = nullptr;
            QObject::connect(&controller, &fw::app::AppController::importOpened, &loop, [&](fw::app::DocumentController *opened) {
                document = opened;
                loop.quit();
            });
            QObject::connect(importer, &fw::app::DrillImportController::stateChanged, &loop, [&] {
                if (!importer->error().isEmpty()) {
                    report(QStringLiteral("import failed: ") + importer->error());
                    loop.exit(1);
                }
            });
            if (!importer->missing().isEmpty()) {
                report(QStringLiteral("import not ready: ") + importer->missing());
                return 1;
            }
            importer->convert();
            if (loop.exec() != 0) return 1;
            window = document->window();
        }
    } else if (scripted) {
        fw::app::DocumentController *document = parser.isSet(openFile)
            ? controller.openPath(parser.value(openFile))
            : controller.openFixture(parser.value(performers).toInt(), parser.value(sets).toInt());
        if (!document) return 1;
        if (!document->isOpen()) {
            QEventLoop loop;
            QObject::connect(document, &fw::app::DocumentController::opened, &loop, &QEventLoop::quit);
            QObject::connect(document, &fw::app::DocumentController::failed, &loop, [&](const QString &title, const QString &message) {
                report(title + QStringLiteral(" ") + message);
                loop.exit(1);
            });
            if (loop.exec() != 0) return 1;
        }
        window = document->window();
        bridge = document->bridge();
        // Explicit view flags (screenshots, benchmarks) set the editor's preferences.
        if (parser.isSet(style)) {
            static const char *const styles[] = {"dark", "grass", "paper", "texturedGrass"};
            bridge->intent({{"type", "fieldStyle"}, {"style", styles[std::clamp(parser.value(style).toInt(), 0, 3)]}});
        }
        if (parser.isSet(labels)) bridge->intent({{"type", "preference"}, {"key", "alwaysShowLabels"}, {"value", true}});
        if (parser.isSet(audioFile)) bridge->importAudio(QUrl::fromLocalFile(parser.value(audioFile)));
        for (const QString &json : parser.values(intents)) {
            const auto intent = QJsonDocument::fromJson(json.toUtf8()).object().toVariantMap();
            if (intent.isEmpty() || !bridge->intent(intent)) report(QStringLiteral("intent rejected: ") + json);
        }
    }
    if (!window) return scripted ? 1 : app.exec();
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

    if (bridge && parser.isSet(canvasCommands)) {
        // After layout, so the canvas has its size.
        const QStringList names = parser.values(canvasCommands);
        QTimer::singleShot(700, window, [bridge, names] {
            for (const QString &name : names) bridge->canvasCommand(name);
        });
    }
    if (parser.isSet(actions)) {
        const QStringList names = parser.values(actions);
        QTimer::singleShot(800, window, [window, names] {
            for (const QString &name : names) QMetaObject::invokeMethod(window, "run", Q_ARG(QVariant, QVariant(name)));
        });
    }
    if (parser.isSet(screenshot)) {
        const QString file = parser.value(screenshot);
        const QStringList r = parser.value(crop).split(QLatin1Char(','));
        const QRect cropRect = r.size() == 4 ? QRect(r[0].toInt(), r[1].toInt(), r[2].toInt(), r[3].toInt()) : QRect();
        const bool cropCanvas = parser.value(crop) == QLatin1String("canvas");
        const int delay = parser.isSet(wait) ? parser.value(wait).toInt() : 1500;
        const QString tree = parser.value(accessibilityTree);
        QTimer::singleShot(delay, window, [window, file, cropRect, cropCanvas, tree] {
            if (!tree.isEmpty()) writeAccessibilityTree(window, tree);
            QImage image = window->grabWindow();
            QRect area = cropRect;
            if (auto *canvas = qobject_cast<QQuickItem *>(window->property("canvasItem").value<QObject *>()); cropCanvas && canvas) {
                const QRectF scene = canvas->mapRectToScene(QRectF(0, 0, canvas->width(), canvas->height()));
                const qreal dpr = window->effectiveDevicePixelRatio();
                area = QRectF(scene.topLeft() * dpr, scene.size() * dpr).toAlignedRect().intersected(image.rect());
            }
            if (area.isValid()) image = image.copy(area);
            image.save(file);
            QCoreApplication::exit(0); // not quit(): that asks each window, and an edited show would prompt
        });
    }
    if (parser.isSet(exportPdf) && bridge) {
        // The Export sheet's path: the core lays out the pages, Windows.Data.Pdf counts them, the file is saved.
        const QString file = QFileInfo(parser.value(exportPdf)).absoluteFilePath();
        QObject::connect(bridge, &fw::models::EditorBridge::coordinatePdfReady, window, [bridge, file](const QString &key, int pages, const QString &error) {
            if (pages <= 0 || !bridge->writePdf(QUrl::fromLocalFile(file), key)) {
                report(QStringLiteral("export failed: ") + (error.isEmpty() ? QStringLiteral("no pages written to ") + file : error));
                QCoreApplication::exit(1);
                return;
            }
            report(QStringLiteral("exported %1 pages to %2").arg(pages).arg(file));
            QCoreApplication::exit(0);
        });
        QTimer::singleShot(0, window, [bridge] {
            bridge->makeCoordinatePdf({{"rounding", 0.25}, {"includeNames", false}, {"includeSetCharts", true}});
        });
    }
    if (parser.isSet(benchmark) && bridge) {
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
        QTimer::singleShot(seconds * 1000 + 200, window, [] { QCoreApplication::exit(0); });
    }
    const int code = app.exec();
    QThreadPool::globalInstance()->waitForDone();
    fw::platform::releasePdfRuntime();
    return code;
}
