#pragma once

#include <QQuickImageProvider>
#include <QPixmap>

class ThemeIconProvider : public QQuickImageProvider
{
public:
    ThemeIconProvider();

    QPixmap requestPixmap(const QString &id, QSize *size, const QSize &requestedSize) override;
};
