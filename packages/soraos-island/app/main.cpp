#include "agentclient.h"
#include "calendarcontroller.h"
#include "mediacontroller.h"
#include "notificationserver.h"
#include "settings.h"
#include "systemcontroller.h"
#include "themeiconprovider.h"

#include <KWindowEffects>
#include <LayerShellQt/Shell>
#include <LayerShellQt/Window>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QScreen>
#include <QStyleHints>
#include <QTimer>
#include <QImage>
#include <QCoreApplication>
#include <QColor>
#include <QPalette>
#include <QRegion>

int main(int argc, char **argv)
{
    const bool wayland = !qEnvironmentVariableIsEmpty("WAYLAND_DISPLAY")
        || qEnvironmentVariable("XDG_SESSION_TYPE") == QLatin1String("wayland");
    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("soraos-island"));
    app.setOrganizationName(QStringLiteral("SoraOS"));
    app.setApplicationVersion(QStringLiteral("0.1.0"));
    app.setQuitOnLastWindowClosed(false);
    QQuickStyle::setStyle(QStringLiteral("Fusion"));

    // The island always uses its own dark surface, independent of the Plasma
    // colour scheme, so default-styled controls need a matching dark palette.
    QPalette dark;
    dark.setColor(QPalette::Window, QColor(QStringLiteral("#0b0f17")));
    dark.setColor(QPalette::WindowText, QColor(QStringLiteral("#e6edf3")));
    dark.setColor(QPalette::Base, QColor(QStringLiteral("#111827")));
    dark.setColor(QPalette::AlternateBase, QColor(QStringLiteral("#0f1520")));
    dark.setColor(QPalette::Text, QColor(QStringLiteral("#e6edf3")));
    dark.setColor(QPalette::Button, QColor(QStringLiteral("#1b2436")));
    dark.setColor(QPalette::ButtonText, QColor(QStringLiteral("#e6edf3")));
    dark.setColor(QPalette::BrightText, QColor(QStringLiteral("#ffffff")));
    dark.setColor(QPalette::Highlight, QColor(QStringLiteral("#7aa2f7")));
    dark.setColor(QPalette::HighlightedText, QColor(QStringLiteral("#0b0f17")));
    dark.setColor(QPalette::PlaceholderText, QColor(QStringLiteral("#8b949e")));
    dark.setColor(QPalette::ToolTipBase, QColor(QStringLiteral("#1b2436")));
    dark.setColor(QPalette::ToolTipText, QColor(QStringLiteral("#e6edf3")));
    dark.setColor(QPalette::Link, QColor(QStringLiteral("#7aa2f7")));
    dark.setColor(QPalette::Disabled, QPalette::WindowText, QColor(QStringLiteral("#5b6678")));
    dark.setColor(QPalette::Disabled, QPalette::Text, QColor(QStringLiteral("#5b6678")));
    dark.setColor(QPalette::Disabled, QPalette::ButtonText, QColor(QStringLiteral("#5b6678")));
    app.setPalette(dark);

    IslandSettings settings;
    MediaController media;
    NotificationServer notifications;
    CalendarController calendar(&settings);
    SystemController system;
    AgentClient agent(&settings);

    // Declared after the controllers so the engine (and its QML bindings) is
    // torn down first when the event loop exits.
    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("themeicon"), new ThemeIconProvider);

    engine.rootContext()->setContextProperty(QStringLiteral("appSettings"), &settings);
    engine.rootContext()->setContextProperty(QStringLiteral("mediaControl"), &media);
    engine.rootContext()->setContextProperty(QStringLiteral("notificationCenter"), &notifications);
    engine.rootContext()->setContextProperty(QStringLiteral("calendarControl"), &calendar);
    engine.rootContext()->setContextProperty(QStringLiteral("systemControl"), &system);
    engine.rootContext()->setContextProperty(QStringLiteral("agentClient"), &agent);

    engine.load(QUrl(QStringLiteral("qrc:/qml/Main.qml")));
    if (engine.rootObjects().isEmpty()) {
        return 1;
    }

    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
    if (window) {
        if (wayland) {
            if (auto *layer = LayerShellQt::Window::get(window)) {
                layer->setLayer(LayerShellQt::Window::LayerTop);
                layer->setAnchors(LayerShellQt::Window::AnchorTop);
                layer->setExclusiveZone(-1);
                layer->setMargins(QMargins(0, 8, 0, 0));
                layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityOnDemand);
                layer->setScope(QStringLiteral("soraos-island"));
                layer->setScreen(window->screen() ? window->screen() : QGuiApplication::primaryScreen());
            }
        } else {
            // X11 fallback: an always-on-top frameless window placed at the
            // top center of the primary screen.
            window->setFlags(window->flags() | Qt::FramelessWindowHint | Qt::WindowStaysOnTopHint | Qt::Tool);
            const QScreen *screen = QGuiApplication::primaryScreen();
            if (screen) {
                const QRect geo = screen->geometry();
                window->setX(geo.x() + (geo.width() - window->width()) / 2);
                window->setY(geo.y() + 8);
            }
        }
        // Frozen-glass material: let KWin blur and tint the desktop behind the
        // island surface (works through org_kde_kwin_blur /
        // ext_background_effect_v1 on Wayland and the X11 blur property).
        KWindowEffects::enableBlurBehind(window, true, QRegion());
        KWindowEffects::enableBackgroundContrast(window, true, 0.95, 1.0, 1.15, QRegion());
        window->show();
    }

    if (settings.autoConnect()) {
        agent.connectToAgent();
    }

    // Headless layout inspection helper used by the ISO tests; inert unless set.
    const QString shotPath = qEnvironmentVariable("SORAOS_ISLAND_SHOT");
    if (!shotPath.isEmpty() && window) {
        const bool expanded = qEnvironmentVariableIntValue("SORAOS_ISLAND_EXPAND") > 0;
        const QString tab = qEnvironmentVariable("SORAOS_ISLAND_TAB");
        QTimer::singleShot(250, window, [window, expanded, tab]() {
            if (expanded) {
                window->setProperty("expanded", true);
            }
            if (!tab.isEmpty()) {
                window->setProperty("activeTab", tab);
            }
        });
        QTimer::singleShot(expanded ? 1400 : 700, window, [window, shotPath]() {
            window->grabWindow().save(shotPath);
            QCoreApplication::quit();
        });
    }

    return app.exec();
}
