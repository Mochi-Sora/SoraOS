#pragma once

#include <QHash>
#include <QList>
#include <QObject>
#include <QTimer>

class MediaController : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantList players READ players NOTIFY playersChanged)
    Q_PROPERTY(bool hasMedia READ hasMedia NOTIFY currentChanged)
    Q_PROPERTY(bool playing READ playing NOTIFY currentChanged)
    Q_PROPERTY(QString title READ title NOTIFY currentChanged)
    Q_PROPERTY(QString artist READ artist NOTIFY currentChanged)
    Q_PROPERTY(QString album READ album NOTIFY currentChanged)
    Q_PROPERTY(QString artUrl READ artUrl NOTIFY currentChanged)
    Q_PROPERTY(QString playerName READ playerName NOTIFY currentChanged)
    Q_PROPERTY(QString playbackStatus READ playbackStatus NOTIFY currentChanged)
    Q_PROPERTY(qint64 positionMs READ positionMs NOTIFY positionChanged)
    Q_PROPERTY(qint64 lengthMs READ lengthMs NOTIFY currentChanged)
    Q_PROPERTY(bool canGoNext READ canGoNext NOTIFY currentChanged)
    Q_PROPERTY(bool canGoPrevious READ canGoPrevious NOTIFY currentChanged)
    Q_PROPERTY(bool canSeek READ canSeek NOTIFY currentChanged)

public:
    explicit MediaController(QObject *parent = nullptr);

    QVariantList players() const;
    bool hasMedia() const { return !m_current.service.isEmpty(); }
    bool playing() const { return m_current.playbackStatus == QLatin1String("Playing"); }
    QString title() const { return m_current.title; }
    QString artist() const { return m_current.artist; }
    QString album() const { return m_current.album; }
    QString artUrl() const { return m_current.artUrl; }
    QString playerName() const { return m_current.identity; }
    QString playbackStatus() const { return m_current.playbackStatus; }
    qint64 positionMs() const { return m_current.positionMs; }
    qint64 lengthMs() const { return m_current.lengthMs; }
    bool canGoNext() const { return m_current.canGoNext; }
    bool canGoPrevious() const { return m_current.canGoPrevious; }
    bool canSeek() const { return m_current.canSeek; }

public slots:
    void refresh();
    void playPause();
    void next();
    void previous();
    void seek(qint64 positionMs);
    void selectPlayer(int index);

signals:
    void playersChanged();
    void currentChanged();
    void positionChanged();

private:
    struct Player {
        QString service;
        QString identity;
        QString title;
        QString artist;
        QString album;
        QString artUrl;
        QString playbackStatus;
        qint64 positionMs = 0;
        qint64 lengthMs = 0;
        bool canGoNext = false;
        bool canGoPrevious = false;
        bool canPause = false;
        bool canPlay = false;
        bool canSeek = false;
        bool valid = false;
    };

    void refreshPlayerList();
    void refreshPlayer(Player &player, bool includePosition);
    void updateCurrent();
    void callCurrent(const QString &method, const QVariantList &arguments = {});
    static QVariant getProperty(const QString &service, const QString &interface, const QString &name, int timeoutMs = 400);
    static QVariantMap getAllProperties(const QString &service, const QString &interface, int timeoutMs = 400);

    QList<Player> m_players;
    Player m_current;
    QString m_selectedService;
    QHash<QString, QString> m_identities;
    QTimer m_timer;
};
