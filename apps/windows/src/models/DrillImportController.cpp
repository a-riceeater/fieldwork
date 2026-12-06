#include "DrillImportController.hpp"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPointer>
#include <QThreadPool>

namespace fw::app {

namespace {

QJsonObject parse(const std::string &json) { return QJsonDocument::fromJson(QByteArray::fromStdString(json)).object(); }

/// The core's error text without its "FieldworkCore status N: " prefix.
QString message(const fw::Error &error) {
    const QString text = QString::fromUtf8(error.what());
    return text.startsWith(QStringLiteral("FieldworkCore status")) ? text.section(QStringLiteral(": "), 1) : text;
}

} // namespace

DrillImportController::DrillImportController(const QString &source, QObject *parent) : QObject(parent), source_(source) {
    timer_.setInterval(100);
    connect(&timer_, &QTimer::timeout, this, &DrillImportController::poll);
    setChoices({});
}

DrillImportController::~DrillImportController() {
    if (job_) job_->cancel();
}

QString DrillImportController::sourceName() const { return QFileInfo(source_).fileName(); }
QString DrillImportController::name() const { return QFileInfo(source_).completeBaseName(); }
QString DrillImportController::folder() const { return QDir::toNativeSeparators(QFileInfo(source_).absolutePath()); }

void DrillImportController::setChoices(const QVariantMap &choices) {
    choices_ = choices;
    const QByteArray json = QJsonDocument(QJsonObject::fromVariantMap(choices_)).toJson(QJsonDocument::Compact);
    QString missing;
    try {
        missing = parse(fw::ImportJob::check(json.toStdString())).value(QStringLiteral("missing")).toString();
    } catch (const fw::Error &e) {
        missing = message(e);
    }
    if (missing == missing_) return;
    missing_ = missing;
    emit stateChanged();
}

void DrillImportController::convert() {
    if (converting() || !missing_.isEmpty()) return;
    const QString show = choices_.value(QStringLiteral("showDestination")).toString();
    if (isOpen && isOpen(show)) {
        error_ = tr("“%1” is open. Close it, or save the show under another name.").arg(QFileInfo(show).fileName());
        emit stateChanged();
        return;
    }
    const QByteArray json = QJsonDocument(QJsonObject::fromVariantMap(choices_)).toJson(QJsonDocument::Compact);
    try {
        job_ = std::make_shared<fw::ImportJob>(QDir::toNativeSeparators(source_).toStdString(), json.toStdString());
    } catch (const fw::Error &e) {
        error_ = message(e);
        emit stateChanged();
        return;
    }
    error_.clear();
    progress_ = tr("Converting the drill…");
    emit stateChanged();
    QThreadPool::globalInstance()->start([job = job_] {
        try {
            job->run();
        } catch (const fw::Error &) {
            // finish() reports it.
        }
    });
    timer_.start();
}

void DrillImportController::poll() {
    if (!job_) return timer_.stop();
    QJsonObject state;
    try {
        state = parse(job_->progress());
    } catch (const fw::Error &) {
        return;
    }
    if (!state.value(QStringLiteral("done")).toBool()) {
        const QString step = state.value(QStringLiteral("step")).toString();
        if (!step.isEmpty() && step != progress_) {
            progress_ = step;
            emit stateChanged();
        }
        return;
    }
    timer_.stop();
    progress_.clear();
    try {
        const QJsonObject result = parse(job_->finish());
        if (!result.value(QStringLiteral("cancelled")).toBool()) {
            emit stateChanged();
            emit finished(result.value(QStringLiteral("report")).toObject().value(QStringLiteral("show")).toString(),
                          result.value(QStringLiteral("report")).toObject().toVariantMap());
            return;
        }
    } catch (const fw::Error &e) {
        error_ = message(e);
    }
    emit stateChanged();
}

void DrillImportController::cancel() {
    if (job_ && converting()) job_->cancel();
}

void DrillImportController::realign(double offset) {
    if (!job_ || realignState_ == 1) return;
    realignState_ = 1;
    realignError_.clear();
    emit realignChanged();
    QPointer<DrillImportController> self(this);
    QThreadPool::globalInstance()->start([self, job = job_, offset] {
        QString failure;
        try {
            job->realign(offset);
        } catch (const fw::Error &e) {
            failure = message(e);
        }
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, failure, offset] {
            if (!self) return;
            self->realignState_ = failure.isEmpty() ? 2 : 3;
            self->realignError_ = failure;
            emit self->realignChanged();
            if (failure.isEmpty()) emit self->realigned(offset);
        });
    });
}

} // namespace fw::app
