#pragma once

#include <QHash>
#include <QJsonArray>
#include <QJsonObject>
#include <QJsonValue>
#include <QList>
#include <QObject>
#include <QProcess>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QWebSocket>
#include <functional>

class IslandSettings;

class AgentClient : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString connectionState READ connectionState NOTIFY connectionChanged)
    Q_PROPERTY(QString statusDetail READ statusDetail NOTIFY connectionChanged)
    Q_PROPERTY(bool paired READ paired NOTIFY connectionChanged)
    Q_PROPERTY(QString pairingCode READ pairingCode NOTIFY connectionChanged)
    Q_PROPERTY(QString pairingCommand READ pairingCommand NOTIFY connectionChanged)
    Q_PROPERTY(QVariantList profiles READ profiles NOTIFY profilesChanged)
    Q_PROPERTY(QString activeProfileId READ activeProfileId NOTIFY profilesChanged)
    Q_PROPERTY(QString activeProfileName READ activeProfileName NOTIFY profilesChanged)
    Q_PROPERTY(QString activeProfileMode READ activeProfileMode NOTIFY profilesChanged)
    Q_PROPERTY(QVariantList sessions READ sessions NOTIFY sessionsChanged)
    Q_PROPERTY(QString currentSessionId READ currentSessionId NOTIFY currentSessionChanged)
    Q_PROPERTY(QVariantList messages READ messages NOTIFY messagesChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY chatStateChanged)
    Q_PROPERTY(bool uploading READ uploading NOTIFY chatStateChanged)
    Q_PROPERTY(QVariantList pendingAttachments READ pendingAttachments NOTIFY pendingAttachmentsChanged)
    Q_PROPERTY(QVariantList approvals READ approvals NOTIFY approvalsChanged)
    Q_PROPERTY(QString chatError READ chatError NOTIFY chatErrorChanged)
    Q_PROPERTY(QString progressText READ progressText NOTIFY chatStateChanged)

public:
    explicit AgentClient(IslandSettings *settings, QObject *parent = nullptr);
    ~AgentClient() override;

    QString connectionState() const { return m_connectionState; }
    QString statusDetail() const { return m_statusDetail; }
    bool paired() const { return m_paired; }
    QString pairingCode() const { return m_pairingCode; }
    QString pairingCommand() const;
    QVariantList profiles() const;
    QString activeProfileId() const;
    QString activeProfileName() const;
    QString activeProfileMode() const;
    QVariantList sessions() const { return m_sessions; }
    QString currentSessionId() const { return m_currentSessionId; }
    QVariantList messages() const { return m_messages; }
    bool busy() const { return m_busy; }
    bool uploading() const { return m_uploading; }
    QVariantList pendingAttachments() const { return m_pendingAttachments; }
    QVariantList approvals() const { return m_approvals; }
    QString chatError() const { return m_chatError; }
    QString progressText() const { return m_progressText; }

public slots:
    void connectToAgent();
    void disconnectFromAgent();
    void reconnect();
    void selectProfile(const QString &profileId);
    void refreshProfiles();
    void refreshSessions();
    void openSession(const QString &sessionId);
    void newSession();
    void sendMessage(const QString &text);
    void interrupt();
    void attachFile(const QString &path);
    void removePendingAttachment(int index);
    void clearPendingAttachments();
    void approve(const QString &approvalId);
    void deny(const QString &approvalId);
    Q_INVOKABLE void copyText(const QString &text);
    Q_INVOKABLE QString attachmentPreview(const QString &attachmentId) const;

signals:
    void connectionChanged();
    void profilesChanged();
    void sessionsChanged();
    void currentSessionChanged();
    void messagesChanged();
    void chatStateChanged();
    void pendingAttachmentsChanged();
    void approvalsChanged();
    void chatErrorChanged();
    void connectionNotification(const QString &text, bool error);

private:
    struct Profile {
        QString id;
        QString name;
        QString mode;
        QString sshHost;
        int sshPort = 0;
        QString sshKey;
        int sshRemotePort = 18791;
        QString url;
        QString token;
        bool autoConnect = false;
        bool existsInFile = false;
    };

    struct PendingRequest {
        QString type;
        std::function<void(bool ok, const QJsonValue &result, const QJsonObject &error)> callback;
    };

    void loadProfiles();
    bool saveProfiles();
    Profile *activeProfile();
    const Profile *activeProfile() const;
    void setConnectionState(const QString &state, const QString &detail = {});
    void setChatError(const QString &error);
    void sendRequest(const QString &type,
                     const QJsonObject &params,
                     std::function<void(bool ok, const QJsonValue &result, const QJsonObject &error)> callback = {},
                     int timeoutMs = 60000);
    void sendFrame(const QJsonObject &frame);
    void handleTextMessage(const QString &text);
    void handleResponse(const QJsonObject &frame);
    void handleEvent(const QJsonObject &frame);
    void handleHelloResult(bool ok, const QJsonValue &result, const QJsonObject &error);
    void sendHello();
    void handleSocketConnected();
    void handleSocketDisconnected();
    void startLocalBridge(std::function<void(bool ok, const QString &error)> callback);
    void startSshTunnel(std::function<void(bool ok, const QString &error)> callback);
    void stopTransport();
    void scheduleReconnect();
    void connectTransport();
    QString profilesFilePath() const;
    void persistToken(const QString &profileId, const QString &token);
    void applyHistoryResult(const QJsonObject &result);
    void fetchAttachmentPreview(const QString &sessionId, const QVariantMap &attachment);
    QVariantMap findMessage(const QString &messageId) const;
    int messageIndex(const QString &messageId) const;
    int lastAssistantMessageIndex(const QString &turnId) const;
    QVariantList normalizeAttachments(const QJsonArray &array) const;
    QVariantMap attachmentFromJson(const QJsonObject &object) const;
    void appendOrUpdateTool(const QJsonObject &event);
    void appendReasoningDelta(const QJsonObject &event);
    void endReasoning(const QJsonObject &event);

    IslandSettings *m_settings = nullptr;
    QList<Profile> m_profiles;
    QString m_selectedProfileId;
    QWebSocket m_socket;
    QProcess *m_sshProcess = nullptr;
    int m_tunnelPort = 0;
    bool m_updatingProfile = false;
    QTimer m_reconnectTimer;
    QTimer m_pingTimer;
    QTimer m_sessionRefreshTimer;
    int m_reconnectAttempt = 0;
    bool m_manualDisconnect = false;
    bool m_reconnectScheduled = false;

    QString m_connectionState = QStringLiteral("disconnected");
    QString m_statusDetail;
    bool m_paired = false;
    QString m_pairingCode;
    QString m_serverProduct;
    qint64 m_maxUploadBytes = 25 * 1024 * 1024;

    QHash<QString, PendingRequest> m_pending;
    quint64 m_requestCounter = 0;

    QVariantList m_sessions;
    QString m_currentSessionId;
    QVariantList m_messages;
    bool m_busy = false;
    bool m_uploading = false;
    QVariantList m_pendingAttachments;
    QVariantList m_approvals;
    QString m_chatError;
    QString m_progressText;
    QString m_currentTurnId;
    bool m_userCreatedNewChat = false;
    QHash<QString, QString> m_attachmentPreviews;
};
