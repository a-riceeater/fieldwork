// Renderer goldens (docs/WINDOWS_PLAN.md §15): Fieldwork.exe draws committed fixtures in every field
// style and at 1, 1.25, 1.5 and 2 device pixels per point, and the field canvas is compared with the
// committed PNGs within a tolerance. Runs use a fresh settings profile, reduced motion and the WARP
// software rasterizer, so the result depends neither on the user's settings nor on the GPU.
//
//   fw_render_golden_test Fieldwork.exe REPO_ROOT GOLDEN_DIR OUTPUT_DIR
// FIELDWORK_UPDATE_GOLDENS=1 writes the rendered images into GOLDEN_DIR instead of comparing.

#include <QDir>
#include <QGuiApplication>
#include <QImage>
#include <QProcess>
#include <QScreen>
#include <QStringList>
#include <QTemporaryDir>

#include <cmath>
#include <cstdio>

namespace {

struct Case {
    const char *name;
    const char *fixture;
    double scale;
    QStringList args;
};

QString intent(const char *json) { return QStringLiteral("--intent=") + QString::fromUtf8(json); }

QList<Case> cases() {
    const QStringList pathsOnSet2 = {intent(R"({"type":"preference","key":"showsAllPaths","value":true})"),
                                     intent(R"({"type":"selectSet","index":1})")};
    return {
        {"paths-dark", "spec/fixtures/paths.fieldwork", 1.0, QStringList{"--dark", "--field=0"} + pathsOnSet2},
        {"paths-grass", "spec/fixtures/paths.fieldwork", 1.0, QStringList{"--dark", "--field=1"} + pathsOnSet2},
        {"paths-paper", "spec/fixtures/paths.fieldwork", 1.0, QStringList{"--light", "--field=2"} + pathsOnSet2},
        {"paths-textured-grass", "spec/fixtures/paths.fieldwork", 1.0, QStringList{"--dark", "--field=3"} + pathsOnSet2},
        {"paths-light", "spec/fixtures/paths.fieldwork", 1.0, QStringList{"--light", "--field=0"} + pathsOnSet2},
        {"paths-dark-125", "spec/fixtures/paths.fieldwork", 1.25, QStringList{"--dark", "--field=0"} + pathsOnSet2},
        {"paths-dark-150", "spec/fixtures/paths.fieldwork", 1.5, QStringList{"--dark", "--field=0"} + pathsOnSet2},
        {"paths-dark-200", "spec/fixtures/paths.fieldwork", 2.0, QStringList{"--dark", "--field=0"} + pathsOnSet2},
        {"paths-zoomed", "spec/fixtures/paths.fieldwork", 1.0,
         QStringList{"--dark", "--field=0", "--canvas-command=zoomIn", "--canvas-command=zoomIn"} + pathsOnSet2},
        {"first-light-labels", "examples/first-light.fieldwork", 1.0,
         {"--dark", "--field=1", "--labels", intent(R"({"type":"selectSet","index":2})"),
          intent(R"({"type":"select","performers":[0]})")}},
    };
}

struct Difference {
    double changed = 1; // fraction of pixels with a channel off by more than kChannel
    double mean = 255;  // mean absolute channel difference
    QImage map;
};

constexpr int kChannel = 40;
constexpr double kChangedFraction = 0.004;
constexpr double kMean = 1.5;

Difference compare(const QImage &expected, const QImage &actual) {
    Difference d;
    if (expected.size() != actual.size()) return d;
    const QImage a = expected.convertToFormat(QImage::Format_RGBA8888), b = actual.convertToFormat(QImage::Format_RGBA8888);
    d.map = QImage(a.size(), QImage::Format_RGBA8888);
    d.map.fill(Qt::black);
    qint64 changed = 0;
    double sum = 0;
    for (int y = 0; y < a.height(); ++y) {
        const uchar *pa = a.constScanLine(y), *pb = b.constScanLine(y);
        uchar *pm = d.map.scanLine(y);
        for (int x = 0; x < a.width(); ++x) {
            int worst = 0;
            for (int c = 0; c < 4; ++c) {
                const int delta = std::abs(int(pa[4 * x + c]) - int(pb[4 * x + c]));
                worst = std::max(worst, delta);
                sum += delta;
            }
            if (worst > kChannel) {
                ++changed;
                pm[4 * x] = 255;
            } else {
                pm[4 * x + 1] = uchar(std::min(255, worst * 6));
            }
            pm[4 * x + 3] = 255;
        }
    }
    const double pixels = double(a.width()) * a.height();
    d.changed = changed / pixels;
    d.mean = sum / (pixels * 4);
    return d;
}

} // namespace

int main(int argc, char *argv[]) {
    QGuiApplication::setHighDpiScaleFactorRoundingPolicy(Qt::HighDpiScaleFactorRoundingPolicy::PassThrough);
    QGuiApplication app(argc, argv);
    if (argc < 5) {
        std::fprintf(stderr, "usage: fw_render_golden_test Fieldwork.exe REPO_ROOT GOLDEN_DIR OUTPUT_DIR\n");
        return 2;
    }
    const QString exe = QString::fromLocal8Bit(argv[1]);
    const QDir root(QString::fromLocal8Bit(argv[2])), goldens(QString::fromLocal8Bit(argv[3])), output(QString::fromLocal8Bit(argv[4]));
    const bool update = qEnvironmentVariable("FIELDWORK_UPDATE_GOLDENS") == QLatin1String("1");
    QDir().mkpath(output.path());
    if (update) QDir().mkpath(goldens.path());
    // QT_SCALE_FACTOR multiplies the system scale, so each case divides by it.
    const double system = QGuiApplication::primaryScreen() ? QGuiApplication::primaryScreen()->devicePixelRatio() : 1.0;

    int failures = 0;
    for (const Case &c : cases()) {
        const QString name = QString::fromLatin1(c.name);
        const QString actualPath = output.filePath(name + QStringLiteral(".png"));
        QFile::remove(actualPath);
        QTemporaryDir profile;
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        env.insert(QStringLiteral("FIELDWORK_PROFILE"), profile.path());
        env.insert(QStringLiteral("QSG_RHI_PREFER_SOFTWARE_RENDERER"), QStringLiteral("1"));
        env.insert(QStringLiteral("QT_SCALE_FACTOR"), QString::number(c.scale / system, 'g', 10));
        QProcess process;
        process.setProcessEnvironment(env);
        process.setProgram(exe);
        process.setArguments(QStringList{QStringLiteral("--open"), root.filePath(QString::fromLatin1(c.fixture)), QStringLiteral("--size=1000x680"),
                                         QStringLiteral("--reduce-motion"), QStringLiteral("--crop=canvas"), QStringLiteral("--wait=1500"),
                                         QStringLiteral("--screenshot"), actualPath}
                             + c.args);
        process.start();
        if (!process.waitForFinished(60000) || process.exitStatus() != QProcess::NormalExit || process.exitCode() != 0) {
            std::printf("FAIL %s: Fieldwork.exe exited with %d\n", c.name, process.exitCode());
            process.kill();
            ++failures;
            continue;
        }
        const QImage actual(actualPath);
        if (actual.isNull()) {
            std::printf("FAIL %s: no screenshot\n", c.name);
            ++failures;
            continue;
        }
        const QString goldenPath = goldens.filePath(name + QStringLiteral(".png"));
        if (update) {
            actual.save(goldenPath);
            std::printf("wrote %s (%dx%d)\n", qPrintable(goldenPath), actual.width(), actual.height());
            continue;
        }
        const QImage expected(goldenPath);
        if (expected.isNull()) {
            std::printf("FAIL %s: no golden at %s\n", c.name, qPrintable(goldenPath));
            ++failures;
            continue;
        }
        if (expected.size() != actual.size()) {
            std::printf("FAIL %s: %dx%d, expected %dx%d\n", c.name, actual.width(), actual.height(), expected.width(), expected.height());
            ++failures;
            continue;
        }
        const Difference d = compare(expected, actual);
        const bool pass = d.changed <= kChangedFraction && d.mean <= kMean;
        std::printf("%s %s: %.3f%% of pixels differ, mean difference %.3f\n", pass ? "ok  " : "FAIL", c.name, d.changed * 100, d.mean);
        if (!pass) {
            d.map.save(output.filePath(name + QStringLiteral("-difference.png")));
            ++failures;
        }
    }
    std::printf("%d of %lld cases failed\n", failures, static_cast<long long>(cases().size()));
    return failures == 0 ? 0 : 1;
}
