#pragma once
// One Import Drill window and the report that follows it (docs/WINDOWS_PLAN.md W5). The rules, the
// converter pipeline and the report's wording are DrillConvert's (DrillImporter, ImportReport); this
// only runs them off the GUI thread and hands QML their JSON.

#include <fw/core.hpp>

#include <QObject>
#include <QString>
#include <QTimer>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include <functional>
#include <memory>

namespace fw::app {

class DrillImportController : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Made by App.open for a .3du file")
    Q_PROPERTY(QString source READ source CONSTANT)
    Q_PROPERTY(QString sourceName READ sourceName CONSTANT)
    /// The drill's name without its extension, for suggested file names.
    Q_PROPERTY(QString name READ name CONSTANT)
    Q_PROPERTY(QString folder READ folder CONSTANT)
    /// What Convert still needs ("Choose where to save the show."), or empty.
    Q_PROPERTY(QString missing READ missing NOTIFY stateChanged)
    /// What is running, while a conversion runs; empty otherwise.
    Q_PROPERTY(QString progress READ progress NOTIFY stateChanged)
    Q_PROPERTY(bool converting READ converting NOTIFY stateChanged)
    Q_PROPERTY(QString error READ error NOTIFY stateChanged)
    /// 0 idle, 1 running, 2 done, 3 failed (the report's realignment).
    Q_PROPERTY(int realignState READ realignState NOTIFY realignChanged)
    Q_PROPERTY(QString realignError READ realignError NOTIFY realignChanged)

public:
    DrillImportController(const QString &source, QObject *parent = nullptr);
    ~DrillImportController() override;

    QString source() const { return source_; }
    QString sourceName() const;
    QString name() const;
    QString folder() const;
    QString missing() const { return missing_; }
    QString progress() const { return progress_; }
    bool converting() const { return !progress_.isEmpty(); }
    QString error() const { return error_; }
    int realignState() const { return realignState_; }
    QString realignError() const { return realignError_; }

    /// Tells the controller whether a show path is open in a window (it must not be overwritten).
    std::function<bool(const QString &)> isOpen;

    /// The dialog's choices: native paths, and text exactly as typed for numbers.
    Q_INVOKABLE void setChoices(const QVariantMap &choices);
    Q_INVOKABLE void convert();
    Q_INVOKABLE void cancel();
    /// Rewrites the count track and click check with count 0 at `offset` seconds.
    Q_INVOKABLE void realign(double offset);

signals:
    void stateChanged();
    void realignChanged();
    /// The saved show and the report to show over it.
    void finished(const QString &show, const QVariantMap &report);
    /// The realignment finished; `offset` is the new count 0.
    void realigned(double offset);

private:
    void poll();

    QString source_;
    QVariantMap choices_;
    QString missing_;
    QString progress_;
    QString error_;
    int realignState_ = 0;
    QString realignError_;
    std::shared_ptr<fw::ImportJob> job_;
    QTimer timer_;
};

} // namespace fw::app
