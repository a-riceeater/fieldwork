#pragma once
// The Windows accessibility settings the interface follows (docs/WINDOWS_PLAN.md §12): Show
// animations (reduced motion), transparency effects, and contrast themes with their system colors.
// Re-read whenever Windows broadcasts a settings or theme change.

#include <QAbstractNativeEventFilter>
#include <QObject>
#include <QVariantMap>

namespace fw::platform {

class SystemPreferences : public QObject, public QAbstractNativeEventFilter {
    Q_OBJECT

public:
    explicit SystemPreferences(QObject *parent = nullptr);
    ~SystemPreferences() override;

    /// Settings › Accessibility › Visual effects › Animation effects is off.
    bool reduceMotion() const { return reduceMotion_; }
    /// Settings › Personalization › Colors › Transparency effects is off.
    bool reduceTransparency() const { return reduceTransparency_; }
    /// A contrast theme is on.
    bool highContrast() const { return highContrast_; }
    /// The contrast theme's colors as "#RRGGBB": window, text, disabledText, highlight,
    /// highlightText, hotlight, buttonFace, buttonText.
    QVariantMap contrastColors() const { return contrastColors_; }

    bool nativeEventFilter(const QByteArray &eventType, void *message, qintptr *result) override;

signals:
    void changed();

private:
    void read();

    bool reduceMotion_ = false;
    bool reduceTransparency_ = false;
    bool highContrast_ = false;
    QVariantMap contrastColors_;
};

} // namespace fw::platform
