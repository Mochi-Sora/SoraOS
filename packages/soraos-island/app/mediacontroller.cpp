#include "mediacontroller.h"
#include "dbutil.h"

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusVariant>
#include <QUrl>

MediaController::MediaController(QObject *parent)
    : QObject(parent)
{
    m_timer.setInterval(1000);
    connect(&m_timer, &QTimer::timeout, this, &MediaController::refresh);
    m_timer.start();
    refresh();
}

QVariantList MediaController::players() const
{
    QVariantList list;
    for (const Player &player : m_players) {
        QVariantMap item;
        item.insert(QStringLiteral("service"), player.service);
        item.insert(QStringLiteral("name"), player.identity.isEmpty() ? player.service.mid(19) : player.identity);
        item.insert(QStringLiteral("title"), player.title);
        item.insert(QStringLiteral("artist"), player.artist);
        item.insert(QStringLiteral("status"), player.playbackStatus);
        item.insert(QStringLiteral("active"), player.service == m_current.service);
        list.append(item);
    }
    return list;
}

QVariant MediaController::getProperty(const QString &service, const QString &interface, const QString &name, int timeoutMs)
{
    QDBusMessage msg = QDBusMessage::createMethodCall(
        service, QStringLiteral("/org/mpris/MediaPlayer2"),
        QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Get"));
    msg << interface << name;
    const QDBusMessage reply = QDBusConnection::sessionBus().call(msg, QDBus::Block, timeoutMs);
    if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
        return {};
    }
    const QVariant raw = reply.arguments().constFirst();
    if (raw.userType() == qMetaTypeId<QDBusVariant>()) {
        return DbUtil::unwrap(raw.value<QDBusVariant>().variant());
    }
    return DbUtil::unwrap(raw);
}

QVariantMap MediaController::getAllProperties(const QString &service, const QString &interface, int timeoutMs)
{
    QDBusMessage msg = QDBusMessage::createMethodCall(
        service, QStringLiteral("/org/mpris/MediaPlayer2"),
        QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("GetAll"));
    msg << interface;
    const QDBusMessage reply = QDBusConnection::sessionBus().call(msg, QDBus::Block, timeoutMs);
    if (reply.type() != QDBusMessage::ReplyMessage || reply.arguments().isEmpty()) {
        return {};
    }
    return DbUtil::toMap(reply.arguments().constFirst());
}

void MediaController::refreshPlayerList()
{
    QStringList services;
    const QDBusReply<QStringList> reply = QDBusConnection::sessionBus().interface()->registeredServiceNames();
    if (reply.isValid()) {
        for (const QString &name : reply.value()) {
            if (name.startsWith(QLatin1String("org.mpris.MediaPlayer2."))) {
                services << name;
            }
        }
    }
    services.sort();

    QList<Player> updated;
    for (const QString &service : services) {
        Player player;
        player.service = service;
        refreshPlayer(player, false);
        if (player.valid) {
            updated.append(player);
        }
    }

    // Remove services that disappeared.
    if (updated.size() != m_players.size()) {
        m_players = updated;
        emit playersChanged();
    } else {
        bool changed = false;
        for (int i = 0; i < updated.size(); ++i) {
            const Player &a = updated.at(i);
            const Player &b = m_players.at(i);
            if (a.service != b.service || a.identity != b.identity || a.title != b.title
                || a.playbackStatus != b.playbackStatus) {
                changed = true;
                break;
            }
        }
        m_players = updated;
        if (changed) {
            emit playersChanged();
        }
    }
}

void MediaController::refreshPlayer(Player &player, bool includePosition)
{
    if (!m_identities.contains(player.service)) {
        const QVariant identity = getProperty(
            player.service, QStringLiteral("org.mpris.MediaPlayer2"), QStringLiteral("Identity"));
        m_identities.insert(player.service, identity.toString());
    }
    player.identity = m_identities.value(player.service);
    const QVariantMap props = getAllProperties(
        player.service, QStringLiteral("org.mpris.MediaPlayer2.Player"));
    if (props.isEmpty()) {
        player.valid = false;
        return;
    }
    player.valid = true;
    player.playbackStatus = props.value(QStringLiteral("PlaybackStatus")).toString();
    player.canGoNext = props.value(QStringLiteral("CanGoNext")).toBool();
    player.canGoPrevious = props.value(QStringLiteral("CanGoPrevious")).toBool();
    player.canPlay = props.value(QStringLiteral("CanPlay")).toBool();
    player.canPause = props.value(QStringLiteral("CanPause")).toBool();
    player.canSeek = props.value(QStringLiteral("CanSeek")).toBool();

    const QVariantMap metadata = DbUtil::toMap(props.value(QStringLiteral("Metadata")));
    player.title = metadata.value(QStringLiteral("xesam:title")).toString();
    const QStringList artists = DbUtil::toStringList(metadata.value(QStringLiteral("xesam:artist")));
    player.artist = artists.join(QStringLiteral(", "));
    player.album = metadata.value(QStringLiteral("xesam:album")).toString();
    player.artUrl = metadata.value(QStringLiteral("mpris:artUrl")).toString();
    if (player.artUrl.startsWith(QLatin1Char('/'))) {
        player.artUrl = QUrl::fromLocalFile(player.artUrl).toString();
    }
    const qint64 lengthUs = metadata.value(QStringLiteral("mpris:length")).toLongLong();
    player.lengthMs = lengthUs > 0 ? lengthUs / 1000 : 0;

    if (includePosition && player.canSeek) {
        const QVariant position = getProperty(
            player.service, QStringLiteral("org.mpris.MediaPlayer2.Player"), QStringLiteral("Position"));
        const qint64 positionUs = position.toLongLong();
        if (positionUs >= 0) {
            player.positionMs = positionUs / 1000;
        }
    }
}

void MediaController::refresh()
{
    refreshPlayerList();

    const Player previous = m_current;

    Player chosen;
    if (!m_selectedService.isEmpty()) {
        for (const Player &p : m_players) {
            if (p.service == m_selectedService) {
                chosen = p;
                break;
            }
        }
    }
    if (chosen.service.isEmpty()) {
        for (const Player &p : m_players) {
            if (p.playbackStatus == QLatin1String("Playing")) {
                chosen = p;
                break;
            }
        }
    }
    if (chosen.service.isEmpty() && !m_players.isEmpty()) {
        chosen = m_players.first();
    }
    if (!chosen.service.isEmpty()) {
        refreshPlayer(chosen, true);
    }
    m_current = chosen;

    const bool changedNow = m_current.service != previous.service
        || m_current.title != previous.title
        || m_current.artist != previous.artist
        || m_current.album != previous.album
        || m_current.artUrl != previous.artUrl
        || m_current.playbackStatus != previous.playbackStatus
        || m_current.lengthMs != previous.lengthMs
        || m_current.canGoNext != previous.canGoNext
        || m_current.canGoPrevious != previous.canGoPrevious
        || m_current.canSeek != previous.canSeek;
    if (changedNow) {
        emit currentChanged();
    }
    if (m_current.positionMs != previous.positionMs) {
        emit positionChanged();
    }
}

void MediaController::updateCurrent()
{
    emit currentChanged();
    emit positionChanged();
}

void MediaController::callCurrent(const QString &method, const QVariantList &arguments)
{
    if (m_current.service.isEmpty()) {
        return;
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(
        m_current.service, QStringLiteral("/org/mpris/MediaPlayer2"),
        QStringLiteral("org.mpris.MediaPlayer2.Player"), method);
    msg.setArguments(arguments);
    QDBusConnection::sessionBus().call(msg, QDBus::NoBlock);
}

void MediaController::playPause()
{
    callCurrent(QStringLiteral("PlayPause"));
    QTimer::singleShot(250, this, &MediaController::refresh);
}

void MediaController::next()
{
    callCurrent(QStringLiteral("Next"));
    QTimer::singleShot(250, this, &MediaController::refresh);
}

void MediaController::previous()
{
    callCurrent(QStringLiteral("Previous"));
    QTimer::singleShot(250, this, &MediaController::refresh);
}

void MediaController::seek(qint64 positionMs)
{
    if (m_current.service.isEmpty() || positionMs < 0) {
        return;
    }
    const qint64 offsetUs = (positionMs - m_current.positionMs) * 1000;
    callCurrent(QStringLiteral("Seek"), {QVariant::fromValue(offsetUs)});
    m_current.positionMs = positionMs;
    emit positionChanged();
    QTimer::singleShot(250, this, &MediaController::refresh);
}

void MediaController::selectPlayer(int index)
{
    if (index < 0 || index >= m_players.size()) {
        return;
    }
    m_selectedService = m_players.at(index).service;
    refresh();
}
