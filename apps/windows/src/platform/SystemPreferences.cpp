#include "SystemPreferences.hpp"

#include <QColor>
#include <QCoreApplication>
#include <QSettings>
#include <QTimer>

#include <windows.h>

namespace fw::platform {

namespace {

QString sysColor(int index) {
    const COLORREF c = GetSysColor(index);
    return QColor(GetRValue(c), GetGValue(c), GetBValue(c)).name();
}

} // namespace

SystemPreferences::SystemPreferences(QObject *parent) : QObject(parent) {
    read();
    QCoreApplication::instance()->installNativeEventFilter(this);
}

SystemPreferences::~SystemPreferences() {
    if (auto *app = QCoreApplication::instance()) app->removeNativeEventFilter(this);
}

void SystemPreferences::read() {
    BOOL animations = TRUE;
    SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &animations, 0);
    HIGHCONTRASTW contrast{sizeof(HIGHCONTRASTW)};
    SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof(contrast), &contrast, 0);
    const QSettings personalize(QStringLiteral("HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize"),
                                QSettings::NativeFormat);

    const bool reduceMotion = !animations;
    const bool reduceTransparency = personalize.value(QStringLiteral("EnableTransparency"), 1).toInt() == 0;
    const bool highContrast = (contrast.dwFlags & HCF_HIGHCONTRASTON) != 0;
    QVariantMap colors;
    if (highContrast) {
        colors = {{QStringLiteral("window"), sysColor(COLOR_WINDOW)},       {QStringLiteral("text"), sysColor(COLOR_WINDOWTEXT)},
                  {QStringLiteral("disabledText"), sysColor(COLOR_GRAYTEXT)}, {QStringLiteral("highlight"), sysColor(COLOR_HIGHLIGHT)},
                  {QStringLiteral("highlightText"), sysColor(COLOR_HIGHLIGHTTEXT)}, {QStringLiteral("hotlight"), sysColor(COLOR_HOTLIGHT)},
                  {QStringLiteral("buttonFace"), sysColor(COLOR_BTNFACE)},  {QStringLiteral("buttonText"), sysColor(COLOR_BTNTEXT)}};
    }
    if (reduceMotion == reduceMotion_ && reduceTransparency == reduceTransparency_ && highContrast == highContrast_ &&
        colors == contrastColors_)
        return;
    reduceMotion_ = reduceMotion;
    reduceTransparency_ = reduceTransparency;
    highContrast_ = highContrast;
    contrastColors_ = colors;
    emit changed();
}

bool SystemPreferences::nativeEventFilter(const QByteArray &eventType, void *message, qintptr *) {
    if (eventType != "windows_generic_MSG") return false;
    const auto *msg = static_cast<const MSG *>(message);
    if (msg->message == WM_SETTINGCHANGE || msg->message == WM_SYSCOLORCHANGE || msg->message == WM_THEMECHANGED) {
        // Every top-level window gets the broadcast; read once after they have all seen it.
        QTimer::singleShot(0, this, &SystemPreferences::read);
    }
    return false;
}

} // namespace fw::platform
