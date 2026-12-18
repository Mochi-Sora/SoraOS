#include "notificationserver.h"

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDateTime>
#include <QFileInfo>
#include <QIcon>
#include <QUrl>

NotificationServer::NotificationServer(QObject *parent)
    : QObject(parent)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        return;
    }
    // SoraOS has no system tray and no Plasma notification applet; make the
    // island the notification server even if something else claimed the name
    // first (for example a user-added Plasma tray).
    const QDBusReply<QDBusConnectionInterface::RegisterServiceReply> reply
        = bus.interface()->registerService(
            QStringLiteral("org.freedesktop.Notifications"),
            QDBusConnectionInterface::ReplaceExistingService,
            QDBusConnectionInterface::AllowReplacement);
    m_owned = reply.isValid()
        && reply.value() == QDBusConnectionInterface::ServiceRegistered;
    bus.registerObject(QStringLiteral("/org/freedesktop/Notifications"),
                       this,
                       QDBusConnection::ExportScriptableSlots
                           | QDBusConnection::ExportScriptableSignals);
    if (m_owned) {
        emit ownedChanged();
    }
}

NotificationServer::~NotificationServer()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    bus.unregisterObject(QStringLiteral("/org/freedesktop/Notifications"));
    if (m_owned) {
        bus.unregisterService(QStringLiteral("org.freedesktop.Notifications"));
    }
}

uint NotificationServer::Notify(const QString &appName,
                                uint replacesId,
                                const QString &appIcon,
                                const QString &summary,
                                const QString &body,
                                const QStringList &actions,
                                const QVariantMap &hints,
                                int expireTimeout)
{
    uint id = replacesId;
    int index = -1;
    if (id != 0) {
        for (int i = 0; i < m_notifications.size(); ++i) {
            if (m_notifications.at(i).toMap().value(QStringLiteral("id")).toUInt() == id) {
                index = i;
                break;
            }
        }
    }
    if (id == 0 || index < 0) {
        id = m_nextId++;
        if (m_nextId == 0) {
            m_nextId = 1;
        }
    }

    QString icon = appIcon;
    const QString imagePath = hints.value(QStringLiteral("image-path")).toString();
    const QString imagePathUnderscore = hints.value(QStringLiteral("image_path")).toString();
    if (icon.isEmpty() || icon.startsWith(QLatin1String("file://")) || QFileInfo::exists(icon)) {
        // keep as given below
    }
    if (!imagePath.isEmpty()) {
        icon = imagePath;
    } else if (!imagePathUnderscore.isEmpty()) {
        icon = imagePathUnderscore;
    }
    if (icon.isEmpty()) {
        const QString desktopEntry = hints.value(QStringLiteral("desktop-entry")).toString();
        if (!desktopEntry.isEmpty()) {
            icon = desktopEntry;
        }
    }

    QVariantList actionList;
    for (int i = 0; i + 1 < actions.size(); i += 2) {
        QVariantMap action;
        action.insert(QStringLiteral("key"), actions.at(i));
        action.insert(QStringLiteral("label"), actions.at(i + 1));
        actionList.append(action);
    }

    const int urgency = hints.contains(QStringLiteral("urgency"))
        ? hints.value(QStringLiteral("urgency")).toInt()
        : 0;

    QVariantMap item;
    item.insert(QStringLiteral("id"), id);
    item.insert(QStringLiteral("appName"), appName);
    item.insert(QStringLiteral("icon"), icon);
    item.insert(QStringLiteral("summary"), summary);
    item.insert(QStringLiteral("body"), body);
    item.insert(QStringLiteral("actions"), actionList);
    item.insert(QStringLiteral("urgency"), urgency);
    item.insert(QStringLiteral("time"), QDateTime::currentMSecsSinceEpoch());

    if (index >= 0) {
        m_notifications[index] = item;
    } else {
        m_notifications.prepend(item);
    }
    // Keep the list bounded so a noisy application cannot grow it forever.
    while (m_notifications.size() > 50) {
        const uint dropped = m_notifications.takeLast().toMap().value(QStringLiteral("id")).toUInt();
        cancelExpiry(dropped);
    }

    cancelExpiry(id);
    const int effectiveTimeout = expireTimeout < 0 ? 5000 : expireTimeout;
    if (effectiveTimeout > 0) {
        scheduleExpiry(id, effectiveTimeout);
    }

    emit notificationsChanged();
    emit notificationAdded(item);
    return id;
}

void NotificationServer::CloseNotification(uint replacesId)
{
    removeNotification(replacesId, 3, true);
}

QStringList NotificationServer::GetCapabilities()
{
    return {
        QStringLiteral("body"),
        QStringLiteral("actions"),
        QStringLiteral("icon-static"),
        QStringLiteral("persistence"),
    };
}

QString NotificationServer::GetServerInformation(QString &vendor, QString &version, QString &specVersion)
{
    vendor = QStringLiteral("SoraOS");
    version = QStringLiteral("0.1.0");
    specVersion = QStringLiteral("1.2");
    return QStringLiteral("SoraOS Dynamic Island");
}

void NotificationServer::dismiss(uint id)
{
    removeNotification(id, 2, true);
}

void NotificationServer::clearAll()
{
    const QVariantList existing = m_notifications;
    m_notifications.clear();
    for (const QVariant &entry : existing) {
        const uint id = entry.toMap().value(QStringLiteral("id")).toUInt();
        cancelExpiry(id);
        emit NotificationClosed(id, 2);
    }
    emit notificationsChanged();
}

void NotificationServer::invokeAction(uint id, const QString &actionKey)
{
    bool found = false;
    for (const QVariant &entry : m_notifications) {
        if (entry.toMap().value(QStringLiteral("id")).toUInt() == id) {
            found = true;
            break;
        }
    }
    if (!found) {
        return;
    }
    emit ActionInvoked(id, actionKey);
    removeNotification(id, 2, true);
}

void NotificationServer::removeNotification(uint id, uint reason, bool emitClosed)
{
    for (int i = 0; i < m_notifications.size(); ++i) {
        if (m_notifications.at(i).toMap().value(QStringLiteral("id")).toUInt() == id) {
            m_notifications.removeAt(i);
            cancelExpiry(id);
            emit notificationsChanged();
            if (emitClosed) {
                emit NotificationClosed(id, reason);
            }
            return;
        }
    }
}

void NotificationServer::scheduleExpiry(uint id, int timeoutMs)
{
    auto *timer = new QTimer(this);
    timer->setSingleShot(true);
    connect(timer, &QTimer::timeout, this, [this, id, timer]() {
        m_expiries.remove(id);
        timer->deleteLater();
        for (int i = 0; i < m_notifications.size(); ++i) {
            if (m_notifications.at(i).toMap().value(QStringLiteral("id")).toUInt() == id) {
                m_notifications.removeAt(i);
                emit notificationsChanged();
                emit NotificationClosed(id, 1);
                return;
            }
        }
    });
    m_expiries.insert(id, timer);
    timer->start(timeoutMs);
}

void NotificationServer::cancelExpiry(uint id)
{
    if (QTimer *timer = m_expiries.take(id)) {
        timer->stop();
        timer->deleteLater();
    }
}
