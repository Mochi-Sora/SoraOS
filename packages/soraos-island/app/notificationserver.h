#pragma once

#include <QObject>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QHash>

class NotificationServer : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.Notifications")
    Q_PROPERTY(QVariantList notifications READ notifications NOTIFY notificationsChanged)
    Q_PROPERTY(int count READ count NOTIFY notificationsChanged)
    Q_PROPERTY(bool owned READ owned NOTIFY ownedChanged)

public:
    explicit NotificationServer(QObject *parent = nullptr);
    ~NotificationServer() override;

    QVariantList notifications() const { return m_notifications; }
    int count() const { return m_notifications.size(); }
    bool owned() const { return m_owned; }

    Q_INVOKABLE void dismiss(uint id);
    Q_INVOKABLE void clearAll();
    Q_INVOKABLE void invokeAction(uint id, const QString &actionKey);

public slots:
    Q_SCRIPTABLE uint Notify(const QString &appName,
                             uint replacesId,
                             const QString &appIcon,
                             const QString &summary,
                             const QString &body,
                             const QStringList &actions,
                             const QVariantMap &hints,
                             int expireTimeout);
    Q_SCRIPTABLE void CloseNotification(uint replacesId);
    Q_SCRIPTABLE QStringList GetCapabilities();
    Q_SCRIPTABLE QString GetServerInformation(QString &vendor, QString &version, QString &specVersion);

signals:
    void notificationsChanged();
    void ownedChanged();
    void notificationAdded(const QVariantMap &notification);
    void ActionInvoked(uint id, const QString &actionKey);
    void NotificationClosed(uint id, uint reason);

private:
    struct Expiry {
        uint id;
        int timeoutMs;
        QTimer *timer;
    };
    void removeNotification(uint id, uint reason, bool emitClosed);
    void scheduleExpiry(uint id, int timeoutMs);
    void cancelExpiry(uint id);

    QVariantList m_notifications;
    bool m_owned = false;
    uint m_nextId = 1;
    QHash<uint, QTimer *> m_expiries;
};
