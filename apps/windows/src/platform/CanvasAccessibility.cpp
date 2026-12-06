#include "CanvasAccessibility.hpp"

#include "rendering/FieldCanvasItem.hpp"

#include <QAccessible>
#include <QAccessibleObject>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPointer>
#include <QQuickWindow>

#include <cmath>
#include <vector>

namespace fw::platform {

namespace {

using rendering::FieldCanvasItem;

/// Half the hit box Narrator draws around a performer, in view points.
constexpr double kPerformerRadius = 8;

/// True for items that QML gave an Accessible role (Qt Quick's own test, through public API).
bool isAccessibleItem(const QQuickItem *item) {
    for (const QObject *child : item->children())
        if (qstrcmp(child->metaObject()->className(), "QQuickAccessibleAttached") == 0) return true;
    return false;
}

/// The nearest accessible ancestor, or the window, as Qt Quick's own items report it.
QAccessibleInterface *accessibleParent(const QQuickItem *item) {
    QQuickWindow *window = item->window();
    QQuickItem *content = window ? window->contentItem() : nullptr;
    QQuickItem *parent = item->parentItem();
    while (parent && parent != content && !isAccessibleItem(parent)) parent = parent->parentItem();
    if (!parent || parent == content || !parent->parentItem()) return window ? QAccessible::queryAccessibleInterface(window) : nullptr;
    return QAccessible::queryAccessibleInterface(parent);
}

/// `view` (item coordinates) on the screen.
QRect screenRect(const QQuickItem *item, const QRectF &view) {
    const QQuickWindow *window = item->window();
    if (!window) return {};
    const QRectF scene = item->mapRectToScene(view);
    return QRect(window->mapToGlobal(scene.topLeft().toPoint()), scene.size().toSize());
}

struct PerformerInfo {
    QString name;
    QString position;
    bool selected = false;
    QPointF point;
};

class CanvasAccessible;

/// One placed performer. Not object-backed: the canvas registers it and deletes it.
class PerformerAccessible : public QAccessibleInterface {
public:
    PerformerAccessible(CanvasAccessible *canvas, int index) : canvas_(canvas), index_(index) {}

    bool isValid() const override;
    QObject *object() const override { return nullptr; }
    QWindow *window() const override;
    QAccessibleInterface *focusChild() const override { return nullptr; }
    QAccessibleInterface *childAt(int, int) const override { return nullptr; }
    QAccessibleInterface *parent() const override;
    QAccessibleInterface *child(int) const override { return nullptr; }
    int childCount() const override { return 0; }
    int indexOfChild(const QAccessibleInterface *) const override { return -1; }
    QString text(QAccessible::Text t) const override;
    void setText(QAccessible::Text, const QString &) override {}
    QRect rect() const override;
    QAccessible::Role role() const override { return QAccessible::ListItem; }
    QAccessible::State state() const override;

private:
    const PerformerInfo *info() const;
    CanvasAccessible *canvas_;
    int index_;
};

class CanvasAccessible : public QAccessibleObject {
public:
    explicit CanvasAccessible(FieldCanvasItem *item) : QAccessibleObject(item), item_(item) {}
    ~CanvasAccessible() override {
        for (auto id : ids_) QAccessible::deleteAccessibleInterface(id);
    }

    FieldCanvasItem *item() const { return item_; }

    QWindow *window() const override { return item_ ? item_->window() : nullptr; }
    QAccessibleInterface *parent() const override { return item_ ? accessibleParent(item_) : nullptr; }
    int childCount() const override {
        refresh();
        return int(performers_.size());
    }
    QAccessibleInterface *child(int index) const override {
        refresh();
        if (index < 0 || index >= int(performers_.size())) return nullptr;
        return QAccessible::accessibleInterface(ids_[size_t(index)]);
    }
    int indexOfChild(const QAccessibleInterface *child) const override {
        refresh();
        for (size_t i = 0; i < ids_.size(); ++i)
            if (QAccessible::accessibleInterface(ids_[i]) == child) return int(i);
        return -1;
    }
    QAccessibleInterface *childAt(int x, int y) const override {
        refresh();
        if (!item_ || !item_->window()) return nullptr;
        const QPointF local = item_->mapFromScene(item_->window()->mapFromGlobal(QPointF(x, y)));
        // The topmost (last drawn) performer under the point.
        for (int i = int(performers_.size()) - 1; i >= 0; --i) {
            const QPointF d = performers_[size_t(i)].point - local;
            if (std::abs(d.x()) <= kPerformerRadius && std::abs(d.y()) <= kPerformerRadius) return child(i);
        }
        return nullptr;
    }
    QString text(QAccessible::Text t) const override {
        refresh();
        switch (t) {
        case QAccessible::Name: return QStringLiteral("Field");
        case QAccessible::Description:
        case QAccessible::Value: return summary_;
        default: return {};
        }
    }
    QAccessible::Role role() const override { return QAccessible::Canvas; }
    QAccessible::State state() const override {
        QAccessible::State s;
        if (!item_) {
            s.invalid = true;
            return s;
        }
        s.focusable = true;
        s.focused = item_->hasActiveFocus();
        s.invisible = !item_->isVisible();
        return s;
    }
    QRect rect() const override { return item_ ? screenRect(item_, item_->boundingRect()) : QRect(); }

    const PerformerInfo *performer(int index) const {
        refresh();
        return index >= 0 && index < int(performers_.size()) ? &performers_[size_t(index)] : nullptr;
    }

private:
    /// Re-reads the shared text when the canvas changed since the last read.
    void refresh() const {
        if (!item_ || !item_->bridge() || revision_ == item_->accessibilityRevision()) return;
        revision_ = item_->accessibilityRevision();
        QJsonObject state;
        try {
            state = QJsonDocument::fromJson(QByteArray::fromStdString(item_->bridge()->editor().canvasAccessibility())).object();
        } catch (const fw::Error &) {
            return;
        }
        summary_ = state.value(QStringLiteral("summary")).toString();
        const QJsonArray list = state.value(QStringLiteral("performers")).toArray();
        performers_.clear();
        performers_.reserve(size_t(list.size()));
        for (const QJsonValue &value : list) {
            const QJsonObject p = value.toObject();
            performers_.push_back({p.value(QStringLiteral("name")).toString(), p.value(QStringLiteral("position")).toString(),
                                   p.value(QStringLiteral("selected")).toBool(),
                                   QPointF(p.value(QStringLiteral("x")).toDouble(), p.value(QStringLiteral("y")).toDouble())});
        }
        // Children keep their ids by index, so a screen reader's place survives a refresh.
        auto *self = const_cast<CanvasAccessible *>(this);
        while (ids_.size() < performers_.size())
            ids_.push_back(QAccessible::registerAccessibleInterface(new PerformerAccessible(self, int(ids_.size()))));
        while (ids_.size() > performers_.size()) {
            QAccessible::deleteAccessibleInterface(ids_.back());
            ids_.pop_back();
        }
    }

    QPointer<FieldCanvasItem> item_;
    mutable quint64 revision_ = ~quint64(0);
    mutable QString summary_;
    mutable std::vector<PerformerInfo> performers_;
    mutable std::vector<QAccessible::Id> ids_;
};

bool PerformerAccessible::isValid() const { return canvas_->item() && info(); }
QWindow *PerformerAccessible::window() const { return canvas_->window(); }
QAccessibleInterface *PerformerAccessible::parent() const { return canvas_; }
const PerformerInfo *PerformerAccessible::info() const { return canvas_->performer(index_); }

QString PerformerAccessible::text(QAccessible::Text t) const {
    const PerformerInfo *p = info();
    if (!p) return {};
    switch (t) {
    case QAccessible::Name: return p->name;
    case QAccessible::Description: return p->position + (p->selected ? QStringLiteral(", selected") : QString());
    case QAccessible::Value: return p->position;
    default: return {};
    }
}

QRect PerformerAccessible::rect() const {
    const PerformerInfo *p = info();
    if (!p || !canvas_->item()) return {};
    return screenRect(canvas_->item(), QRectF(p->point.x() - kPerformerRadius, p->point.y() - kPerformerRadius, 2 * kPerformerRadius,
                                              2 * kPerformerRadius));
}

QAccessible::State PerformerAccessible::state() const {
    QAccessible::State s;
    const PerformerInfo *p = info();
    if (!p) {
        s.invalid = true;
        return s;
    }
    s.selectable = true;
    s.selected = p->selected;
    const FieldCanvasItem *item = canvas_->item();
    s.offscreen = !item || !item->boundingRect().contains(p->point);
    return s;
}

QAccessibleInterface *canvasFactory(const QString &, QObject *object) {
    if (auto *canvas = qobject_cast<FieldCanvasItem *>(object)) return new CanvasAccessible(canvas);
    return nullptr;
}

} // namespace

void installCanvasAccessibility() { QAccessible::installFactory(canvasFactory); }

} // namespace fw::platform
