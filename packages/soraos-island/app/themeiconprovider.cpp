#include "themeiconprovider.h"

#include <QDir>
#include <QIcon>
#include <QStandardPaths>

ThemeIconProvider::ThemeIconProvider()
    : QQuickImageProvider(QQuickImageProvider::Pixmap)
{
    QStringList paths = QIcon::themeSearchPaths();
    const QString home = QDir::homePath();
    const QStringList candidates = {
        QStringLiteral("/usr/share/icons"),
        QStringLiteral("/usr/local/share/icons"),
        home + QStringLiteral("/.local/share/icons"),
        home + QStringLiteral("/.icons"),
    };
    for (const QString &candidate : candidates) {
        if (QDir(candidate).exists() && !paths.contains(candidate)) {
            paths << candidate;
        }
    }
    QIcon::setThemeSearchPaths(paths);
    if (QDir(QStringLiteral("/usr/share/icons/breeze-dark")).exists()) {
        QIcon::setThemeName(QStringLiteral("breeze-dark"));
    } else if (QDir(QStringLiteral("/usr/share/icons/breeze")).exists()) {
        QIcon::setThemeName(QStringLiteral("breeze"));
    }
    QIcon::setFallbackThemeName(QStringLiteral("hicolor"));
}

QPixmap ThemeIconProvider::requestPixmap(const QString &id, QSize *size, const QSize &requestedSize)
{
    const int requested = requestedSize.isValid() && requestedSize.width() > 0 ? requestedSize.width() : 24;
    const int pixels = qBound(12, requested, 256);
    QIcon icon = QIcon::fromTheme(id);
    if (icon.isNull()) {
        icon = QIcon::fromTheme(QStringLiteral("application-x-executable"));
    }
    const QPixmap pixmap = icon.pixmap(QSize(pixels, pixels));
    if (size) {
        *size = pixmap.size();
    }
    return pixmap;
}
