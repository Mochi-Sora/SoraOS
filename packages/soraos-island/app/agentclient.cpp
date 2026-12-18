#include "agentclient.h"
#include "settings.h"

#include <QClipboard>
#include <QDateTime>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QHostAddress>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonParseError>
#include <QMimeDatabase>
#include <QNetworkProxy>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTimer>
#include <QUuid>
#include <QUrl>
#include <memory>

namespace {

QString normalizedKey(const QString &key)
{
    QString out;
    for (const QChar ch : key) {
        if (ch.isLetterOrNumber()) {
            out.append(ch.toLower());
        }
    }
    return out;
}

QString expandHome(QString path)
{
    if (path == QLatin1String("~")) {
        return QDir::homePath();
    }
    if (path.startsWith(QLatin1String("~/"))) {
        path.replace(0, 1, QDir::homePath());
    }
    return path;
}

int readBridgePort()
{
    const QString path = QDir::homePath() + QStringLiteral("/.sora_agent/run/desktop.json");
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return 0;
    }
    const QJsonDocument doc = QJsonDocument::fromJson(file.readAll());
    if (!doc.isObject()) {
        return 0;
    }
    const QJsonObject obj = doc.object();
    for (auto it = obj.cbegin(); it != obj.cend(); ++it) {
        if (normalizedKey(it.key()) == QLatin1String("port")) {
            const QJsonValue value = it.value();
            if (value.isDouble()) {
                return value.toInt();
            }
            if (value.isString()) {
                return value.toString().toInt();
            }
        }
    }
    return 0;
}

QString findSoraDesktopBinary()
{
    const QString explicitPath = qEnvironmentVariable("SORA_DESKTOP_BIN");
    if (!explicitPath.isEmpty() && QFileInfo(explicitPath).isExecutable()) {
        return explicitPath;
    }
    const QString home = QDir::homePath();
    const QStringList candidates = {
        QStringLiteral("/usr/bin/sora-desktop"),
        QStringLiteral("/usr/local/bin/sora-desktop"),
        home + QStringLiteral("/.local/bin/sora-desktop"),
        home + QStringLiteral("/.local/share/sora-agent/venv/bin/sora-desktop"),
        home + QStringLiteral("/.sora_agent/venv/bin/sora-desktop"),
    };
    for (const QString &candidate : candidates) {
        if (QFileInfo(candidate).isExecutable()) {
            return candidate;
        }
    }
    return QStandardPaths::findExecutable(QStringLiteral("sora-desktop"));
}

void runProcessAsync(QObject *context,
                     const QString &program,
                     const QStringList &args,
                     int timeoutMs,
                     std::function<void(const QString &out, const QString &err, bool ok)> callback)
{
    auto *process = new QProcess(context);
    auto *timer = new QTimer(process);
    timer->setSingleShot(true);
    auto finished = std::make_shared<bool>(false);
    auto complete = [process, timer, finished, callback](const QString &out, const QString &err, bool ok) {
        if (*finished) {
            return;
        }
        *finished = true;
        timer->stop();
        process->deleteLater();
        timer->deleteLater();
        callback(out, err, ok);
    };
    QObject::connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), context,
                     [process, complete](int exitCode, QProcess::ExitStatus status) {
                         const bool ok = status == QProcess::NormalExit && exitCode == 0;
                         complete(QString::fromUtf8(process->readAllStandardOutput()),
                                  QString::fromUtf8(process->readAllStandardError()), ok);
                     });
    QObject::connect(process, &QProcess::errorOccurred, context, [process, complete](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            complete({}, process->errorString(), false);
        }
    });
    QObject::connect(timer, &QTimer::timeout, context, [process, complete]() {
        process->kill();
        complete(QString::fromUtf8(process->readAllStandardOutput()),
                 QStringLiteral("command timed out"), false);
    });
    timer->start(timeoutMs);
    process->start(program, args);
}

QJsonObject errorJson(const QString &code, const QString &message)
{
    QJsonObject error;
    error.insert(QStringLiteral("code"), code);
    error.insert(QStringLiteral("message"), message);
    return error;
}

} // namespace

AgentClient::AgentClient(IslandSettings *settings, QObject *parent)
    : QObject(parent)
    , m_settings(settings)
{
    m_socket.setMaxAllowedIncomingMessageSize(40 * 1024 * 1024);

    connect(&m_socket, &QWebSocket::connected, this, &AgentClient::handleSocketConnected);
    connect(&m_socket, &QWebSocket::disconnected, this, &AgentClient::handleSocketDisconnected);
    connect(&m_socket, &QWebSocket::textMessageReceived, this, &AgentClient::handleTextMessage);
    connect(&m_socket, QOverload<QAbstractSocket::SocketError>::of(&QWebSocket::errorOccurred), this,
            [this](QAbstractSocket::SocketError) {
                if (m_socket.state() != QAbstractSocket::ConnectedState && !m_manualDisconnect) {
                    m_statusDetail = m_socket.errorString();
                    emit connectionChanged();
                }
            });

    m_reconnectTimer.setSingleShot(true);
    connect(&m_reconnectTimer, &QTimer::timeout, this, [this]() {
        m_reconnectScheduled = false;
        if (!m_manualDisconnect) {
            connectTransport();
        }
    });

    m_pingTimer.setInterval(25000);
    connect(&m_pingTimer, &QTimer::timeout, this, [this]() {
        if (m_connectionState == QLatin1String("connected") && m_paired) {
            sendRequest(QStringLiteral("core.ping"),
                        QJsonObject{{QStringLiteral("ts"), QDateTime::currentMSecsSinceEpoch()}},
                        nullptr, 10000);
        }
    });

    m_sessionRefreshTimer.setSingleShot(true);
    m_sessionRefreshTimer.setInterval(400);
    connect(&m_sessionRefreshTimer, &QTimer::timeout, this, &AgentClient::refreshSessions);

    connect(m_settings, &IslandSettings::profileIdChanged, this, [this]() {
        if (m_updatingProfile) {
            return;
        }
        const QString wanted = m_settings->profileId();
        if (!wanted.isEmpty() && wanted != m_selectedProfileId) {
            selectProfile(wanted);
        }
    });

    loadProfiles();
}

AgentClient::~AgentClient()
{
    m_manualDisconnect = true;
    m_socket.close();
    stopTransport();
}

QString AgentClient::pairingCommand() const
{
    return m_pairingCode.isEmpty()
        ? QString()
        : QStringLiteral("sora-desktop pairing approve %1").arg(m_pairingCode);
}

QString AgentClient::profilesFilePath() const
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation)
        + QStringLiteral("/com.mochi-sora.soradesk/profiles.json");
}

QVariantList AgentClient::profiles() const
{
    QVariantList list;
    for (const Profile &profile : m_profiles) {
        QVariantMap item;
        item.insert(QStringLiteral("id"), profile.id);
        item.insert(QStringLiteral("name"), profile.name.isEmpty() ? profile.mode : profile.name);
        item.insert(QStringLiteral("mode"), profile.mode);
        item.insert(QStringLiteral("active"), profile.id == m_selectedProfileId);
        item.insert(QStringLiteral("autoConnect"), profile.autoConnect);
        list.append(item);
    }
    return list;
}

QString AgentClient::activeProfileId() const
{
    return m_selectedProfileId;
}

QString AgentClient::activeProfileName() const
{
    const Profile *profile = activeProfile();
    if (!profile) {
        return QStringLiteral("No profile");
    }
    return profile->name.isEmpty() ? profile->mode : profile->name;
}

QString AgentClient::activeProfileMode() const
{
    const Profile *profile = activeProfile();
    return profile ? profile->mode : QString();
}

AgentClient::Profile *AgentClient::activeProfile()
{
    for (Profile &profile : m_profiles) {
        if (profile.id == m_selectedProfileId) {
            return &profile;
        }
    }
    return nullptr;
}

const AgentClient::Profile *AgentClient::activeProfile() const
{
    for (const Profile &profile : m_profiles) {
        if (profile.id == m_selectedProfileId) {
            return &profile;
        }
    }
    return nullptr;
}

void AgentClient::refreshProfiles()
{
    loadProfiles();
}

void AgentClient::loadProfiles()
{
    m_profiles.clear();
    QJsonObject root;
    const QString path = profilesFilePath();
    QFile file(path);
    if (file.open(QIODevice::ReadOnly)) {
        const QJsonDocument doc = QJsonDocument::fromJson(file.readAll());
        if (doc.isObject()) {
            root = doc.object();
        }
    }
    const QJsonArray array = root.value(QStringLiteral("profiles")).toArray();
    for (const QJsonValue &value : array) {
        if (!value.isObject()) {
            continue;
        }
        const QJsonObject obj = value.toObject();
        Profile profile;
        profile.id = obj.value(QStringLiteral("id")).toString();
        if (profile.id.isEmpty()) {
            continue;
        }
        profile.name = obj.value(QStringLiteral("name")).toString();
        profile.mode = obj.value(QStringLiteral("mode")).toString(QStringLiteral("local")).toLower();
        profile.sshHost = obj.value(QStringLiteral("sshHost")).toString();
        profile.sshPort = obj.value(QStringLiteral("sshPort")).toInt(0);
        profile.sshKey = obj.value(QStringLiteral("sshKey")).toString();
        profile.sshRemotePort = obj.value(QStringLiteral("sshRemotePort")).toInt(18791);
        if (profile.sshRemotePort <= 0) {
            profile.sshRemotePort = 18791;
        }
        profile.url = obj.value(QStringLiteral("url")).toString();
        profile.token = obj.value(QStringLiteral("token")).toString();
        profile.autoConnect = obj.value(QStringLiteral("autoConnect")).toBool(false);
        profile.existsInFile = true;
        m_profiles.append(profile);
    }
    if (m_profiles.isEmpty()) {
        Profile local;
        local.id = QStringLiteral("local-default");
        local.name = QStringLiteral("Local SoraAgent");
        local.mode = QStringLiteral("local");
        local.autoConnect = true;
        local.existsInFile = false;
        m_profiles.append(local);
    }

    QString previous = m_selectedProfileId;
    const QString saved = m_settings->profileId();
    const QString activeId = root.value(QStringLiteral("activeId")).toString();
    auto findById = [this](const QString &id) -> const Profile * {
        for (const Profile &profile : m_profiles) {
            if (profile.id == id) {
                return &profile;
            }
        }
        return nullptr;
    };
    const Profile *chosen = nullptr;
    if (!saved.isEmpty()) {
        chosen = findById(saved);
    }
    if (!chosen && !activeId.isEmpty()) {
        chosen = findById(activeId);
    }
    if (!chosen) {
        // Default is a local connection when no active profile is configured.
        for (const Profile &profile : m_profiles) {
            if (profile.mode == QLatin1String("local")) {
                chosen = &profile;
                break;
            }
        }
    }
    if (!chosen) {
        chosen = &m_profiles.first();
    }
    m_selectedProfileId = chosen->id;
    if (m_selectedProfileId != previous) {
        m_currentSessionId.clear();
        m_messages.clear();
        m_sessions.clear();
        m_approvals.clear();
        m_pendingAttachments.clear();
        emit currentSessionChanged();
        emit messagesChanged();
        emit sessionsChanged();
        emit approvalsChanged();
        emit pendingAttachmentsChanged();
    }
    emit profilesChanged();
}

void AgentClient::persistToken(const QString &profileId, const QString &token)
{
    bool inFile = false;
    for (Profile &profile : m_profiles) {
        if (profile.id == profileId) {
            profile.token = token;
            inFile = profile.existsInFile;
            break;
        }
    }
    if (!inFile) {
        return;
    }
    const QString path = profilesFilePath();
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return;
    }
    QJsonDocument doc = QJsonDocument::fromJson(file.readAll());
    file.close();
    if (!doc.isObject()) {
        return;
    }
    QJsonObject root = doc.object();
    QJsonArray profiles = root.value(QStringLiteral("profiles")).toArray();
    bool changed = false;
    for (int i = 0; i < profiles.size(); ++i) {
        QJsonObject obj = profiles.at(i).toObject();
        if (obj.value(QStringLiteral("id")).toString() == profileId) {
            obj.insert(QStringLiteral("token"), token);
            profiles[i] = obj;
            changed = true;
            break;
        }
    }
    if (!changed) {
        return;
    }
    root.insert(QStringLiteral("profiles"), profiles);
    QDir().mkpath(QFileInfo(path).absolutePath());
    QSaveFile out(path);
    if (!out.open(QIODevice::WriteOnly)) {
        return;
    }
    out.write(QJsonDocument(root).toJson(QJsonDocument::Indented));
    out.commit();
    QFile::setPermissions(path, QFileDevice::ReadOwner | QFileDevice::WriteOwner);
}

void AgentClient::selectProfile(const QString &profileId)
{
    bool found = false;
    for (const Profile &profile : m_profiles) {
        if (profile.id == profileId) {
            found = true;
            break;
        }
    }
    if (!found || profileId == m_selectedProfileId) {
        return;
    }
    m_updatingProfile = true;
    m_settings->setProfileId(profileId);
    m_updatingProfile = false;
    m_selectedProfileId = profileId;
    m_manualDisconnect = false;
    stopTransport();
    m_socket.close();
    m_currentSessionId.clear();
    m_messages.clear();
    m_sessions.clear();
    m_approvals.clear();
    m_pendingAttachments.clear();
    m_chatError.clear();
    m_progressText.clear();
    m_busy = false;
    m_uploading = false;
    m_currentTurnId.clear();
    m_userCreatedNewChat = false;
    m_reconnectAttempt = 0;
    emit profilesChanged();
    emit currentSessionChanged();
    emit messagesChanged();
    emit sessionsChanged();
    emit approvalsChanged();
    emit pendingAttachmentsChanged();
    emit chatStateChanged();
    emit chatErrorChanged();
    if (m_settings->autoConnect()) {
        connectToAgent();
    }
}

void AgentClient::setConnectionState(const QString &state, const QString &detail)
{
    if (m_connectionState == state && m_statusDetail == detail) {
        return;
    }
    m_connectionState = state;
    m_statusDetail = detail;
    emit connectionChanged();
}

void AgentClient::setChatError(const QString &error)
{
    if (m_chatError == error) {
        return;
    }
    m_chatError = error;
    emit chatErrorChanged();
}

void AgentClient::connectToAgent()
{
    m_manualDisconnect = false;
    if (m_socket.state() == QAbstractSocket::ConnectedState
        || m_socket.state() == QAbstractSocket::ConnectingState
        || m_connectionState == QLatin1String("connecting")) {
        return;
    }
    if (m_profiles.isEmpty()) {
        loadProfiles();
    }
    connectTransport();
}

void AgentClient::disconnectFromAgent()
{
    m_manualDisconnect = true;
    m_reconnectScheduled = false;
    m_reconnectTimer.stop();
    m_pingTimer.stop();
    m_socket.close();
    stopTransport();
    auto pending = m_pending;
    m_pending.clear();
    for (auto it = pending.begin(); it != pending.end(); ++it) {
        if (it.value().callback) {
            it.value().callback(false, {}, errorJson(QStringLiteral("disconnected"), QStringLiteral("Disconnected")));
        }
    }
    m_paired = false;
    m_pairingCode.clear();
    m_busy = false;
    m_uploading = false;
    m_progressText.clear();
    emit chatStateChanged();
    setConnectionState(QStringLiteral("disconnected"), QStringLiteral("Disconnected"));
}

void AgentClient::reconnect()
{
    m_manualDisconnect = false;
    m_reconnectAttempt = 0;
    m_reconnectScheduled = false;
    m_reconnectTimer.stop();
    m_socket.close();
    stopTransport();
    m_pending.clear();
    loadProfiles();
    connectToAgent();
}

void AgentClient::sendFrame(const QJsonObject &frame)
{
    if (m_socket.state() != QAbstractSocket::ConnectedState) {
        return;
    }
    m_socket.sendTextMessage(QString::fromUtf8(QJsonDocument(frame).toJson(QJsonDocument::Compact)));
}

void AgentClient::sendRequest(const QString &type,
                              const QJsonObject &params,
                              std::function<void(bool, const QJsonValue &, const QJsonObject &)> callback,
                              int timeoutMs)
{
    const QString id = QStringLiteral("island-%1").arg(++m_requestCounter);
    PendingRequest pending;
    pending.type = type;
    pending.callback = std::move(callback);
    m_pending.insert(id, pending);

    QJsonObject frame;
    frame.insert(QStringLiteral("v"), 2);
    frame.insert(QStringLiteral("id"), id);
    frame.insert(QStringLiteral("type"), type);
    frame.insert(QStringLiteral("params"), params);
    sendFrame(frame);

    if (timeoutMs > 0) {
        QTimer::singleShot(timeoutMs, this, [this, id, type]() {
            auto it = m_pending.find(id);
            if (it == m_pending.end()) {
                return;
            }
            PendingRequest request = it.value();
            m_pending.erase(it);
            if (request.callback) {
                request.callback(false, {}, errorJson(QStringLiteral("timeout"),
                                                      QStringLiteral("%1 timed out").arg(type)));
            }
        });
    }
}

void AgentClient::handleSocketConnected()
{
    m_reconnectAttempt = 0;
    m_reconnectScheduled = false;
    setConnectionState(QStringLiteral("connecting"), QStringLiteral("Authenticating with SoraAgent…"));
    sendHello();
}

void AgentClient::handleSocketDisconnected()
{
    const auto pending = m_pending;
    m_pending.clear();
    for (auto it = pending.cbegin(); it != pending.cend(); ++it) {
        if (it.value().callback) {
            it.value().callback(false, {}, errorJson(QStringLiteral("disconnected"),
                                                     QStringLiteral("Connection closed")));
        }
    }
    m_pingTimer.stop();
    m_paired = false;
    m_busy = false;
    m_uploading = false;
    m_progressText.clear();
    emit chatStateChanged();

    if (m_manualDisconnect) {
        setConnectionState(QStringLiteral("disconnected"), QStringLiteral("Disconnected"));
        return;
    }
    if (!activeProfile()) {
        setConnectionState(QStringLiteral("disconnected"), QStringLiteral("No connection profile"));
        return;
    }
    scheduleReconnect();
}

void AgentClient::scheduleReconnect()
{
    if (m_manualDisconnect || m_reconnectScheduled || !activeProfile()) {
        return;
    }
    m_reconnectScheduled = true;
    const int exponent = qMin(m_reconnectAttempt, 5);
    const int delaySeconds = qMin(30, 1 << exponent);
    ++m_reconnectAttempt;
    setConnectionState(QStringLiteral("reconnecting"),
                       QStringLiteral("Reconnecting in %1s…").arg(delaySeconds));
    m_reconnectTimer.start(delaySeconds * 1000);
}

void AgentClient::stopTransport()
{
    if (m_sshProcess) {
        QProcess *process = m_sshProcess;
        m_sshProcess = nullptr;
        process->disconnect(this);
        process->kill();
        process->waitForFinished(300);
        process->deleteLater();
    }
    m_tunnelPort = 0;
}

void AgentClient::startLocalBridge(std::function<void(bool ok, const QString &error)> callback)
{
    const int existingPort = readBridgePort();
    if (existingPort > 0) {
        callback(true, QString());
        return;
    }
    const QString binary = findSoraDesktopBinary();
    if (binary.isEmpty()) {
        callback(false, QStringLiteral("sora-desktop is not installed; cannot start the local bridge"));
        return;
    }
    runProcessAsync(this, binary, {QStringLiteral("start")}, 25000,
                    [this, callback](const QString &out, const QString &err, bool ok) {
                        Q_UNUSED(ok)
                        if (readBridgePort() > 0) {
                            callback(true, QString());
                            return;
                        }
                        // The bridge may still be writing its run-state file.
                        auto *timer = new QTimer(this);
                        auto attempts = std::make_shared<int>(0);
                        connect(timer, &QTimer::timeout, this, [this, timer, attempts, callback, out, err]() {
                            if (readBridgePort() > 0) {
                                timer->stop();
                                timer->deleteLater();
                                callback(true, QString());
                                return;
                            }
                            if (++(*attempts) >= 12) {
                                timer->stop();
                                timer->deleteLater();
                                QString message = (err + QLatin1Char('\n') + out).trimmed();
                                if (message.isEmpty()) {
                                    message = QStringLiteral("Local bridge did not write its run-state file");
                                }
                                callback(false, message);
                            }
                        });
                        timer->start(250);
                    });
}

void AgentClient::startSshTunnel(std::function<void(bool ok, const QString &error)> callback)
{
    const Profile *profile = activeProfile();
    if (!profile) {
        callback(false, QStringLiteral("No SSH profile selected"));
        return;
    }
    const QString host = profile->sshHost.trimmed();
    if (host.isEmpty()) {
        callback(false, QStringLiteral("SSH profile is missing a target (use user@host)"));
        return;
    }
    const QString keyPath = expandHome(profile->sshKey.trimmed());
    if (!keyPath.isEmpty() && !QFileInfo(keyPath).isFile()) {
        callback(false, QStringLiteral("SSH key file not found: %1").arg(keyPath));
        return;
    }
    const int remotePort = profile->sshRemotePort > 0 ? profile->sshRemotePort : 18791;
    const int sshPort = profile->sshPort > 0 ? profile->sshPort : 22;

    auto tunnelReachable = [this](int port) {
        if (port <= 0) {
            return false;
        }
        QTcpSocket socket;
        socket.connectToHost(QHostAddress::LocalHost, port);
        return socket.waitForConnected(120);
    };

    if (m_sshProcess && m_sshProcess->state() == QProcess::Running && tunnelReachable(m_tunnelPort)) {
        callback(true, QString());
        return;
    }
    stopTransport();

    QTcpServer server;
    if (!server.listen(QHostAddress::LocalHost, 0)) {
        callback(false, QStringLiteral("Could not reserve a local port for the SSH tunnel"));
        return;
    }
    const int localPort = server.serverPort();
    server.close();

    QStringList args;
    args << QStringLiteral("-N") << QStringLiteral("-T")
         << QStringLiteral("-o") << QStringLiteral("BatchMode=yes")
         << QStringLiteral("-o") << QStringLiteral("ExitOnForwardFailure=yes")
         << QStringLiteral("-o") << QStringLiteral("ServerAliveInterval=15")
         << QStringLiteral("-o") << QStringLiteral("ServerAliveCountMax=3")
         << QStringLiteral("-o") << QStringLiteral("StrictHostKeyChecking=accept-new")
         << QStringLiteral("-p") << QString::number(sshPort);
    if (!keyPath.isEmpty()) {
        args << QStringLiteral("-i") << keyPath
             << QStringLiteral("-o") << QStringLiteral("IdentitiesOnly=yes");
    }
    args << QStringLiteral("-L")
         << QStringLiteral("127.0.0.1:%1:127.0.0.1:%2").arg(localPort).arg(remotePort)
         << host;

    auto *process = new QProcess(this);
    process->setProcessChannelMode(QProcess::MergedChannels);
    m_sshProcess = process;
    m_tunnelPort = localPort;
    auto established = std::make_shared<bool>(false);
    auto finished = std::make_shared<bool>(false);
    auto done = [finished, callback](bool ok, const QString &error) {
        if (*finished) {
            return;
        }
        *finished = true;
        callback(ok, error);
    };

    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, process, established](int, QProcess::ExitStatus) {
                if (m_sshProcess != process) {
                    return;
                }
                m_sshProcess = nullptr;
                m_tunnelPort = 0;
                process->deleteLater();
                if (*established && !m_manualDisconnect) {
                    setConnectionState(QStringLiteral("reconnecting"),
                                       QStringLiteral("SSH tunnel closed; reconnecting…"));
                    scheduleReconnect();
                }
            });
    connect(process, &QProcess::errorOccurred, this, [process, done](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            done(false, process->errorString());
        }
    });
    process->start(QStringLiteral("ssh"), args);

    auto *probe = new QTimer(this);
    probe->setInterval(250);
    auto elapsed = std::make_shared<QElapsedTimer>();
    elapsed->start();
    connect(probe, &QTimer::timeout, this,
            [this, process, probe, elapsed, localPort, established, done]() {
                if (m_manualDisconnect || m_sshProcess != process) {
                    probe->stop();
                    probe->deleteLater();
                    done(false, QStringLiteral("SSH connection cancelled"));
                    return;
                }
                if (process->state() == QProcess::NotRunning) {
                    probe->stop();
                    probe->deleteLater();
                    QString message = QString::fromUtf8(process->readAll()).trimmed();
                    if (message.isEmpty()) {
                        message = QStringLiteral("SSH tunnel failed to start");
                    }
                    done(false, message);
                    return;
                }
                QTcpSocket socket;
                socket.connectToHost(QHostAddress::LocalHost, localPort);
                if (socket.waitForConnected(120)) {
                    socket.abort();
                    *established = true;
                    probe->stop();
                    probe->deleteLater();
                    done(true, QString());
                    return;
                }
                if (elapsed->elapsed() > 20000) {
                    probe->stop();
                    probe->deleteLater();
                    done(false, QStringLiteral("SSH tunnel did not become ready within 20 seconds"));
                }
            });
    probe->start();
}

void AgentClient::connectTransport()
{
    Profile *profile = activeProfile();
    if (!profile) {
        setConnectionState(QStringLiteral("error"), QStringLiteral("No connection profile"));
        return;
    }
    const QString profileId = profile->id;
    const QString mode = profile->mode;
    setConnectionState(QStringLiteral("connecting"),
                       QStringLiteral("Connecting to %1…").arg(profile->name.isEmpty() ? profile->mode : profile->name));

    auto stillSameProfile = [this, profileId]() {
        const Profile *current = activeProfile();
        return current && current->id == profileId && !m_manualDisconnect;
    };

    if (mode == QLatin1String("local")) {
        startLocalBridge([this, stillSameProfile](bool ok, const QString &error) {
            if (!stillSameProfile()) {
                return;
            }
            if (!ok) {
                setConnectionState(QStringLiteral("error"), error);
                scheduleReconnect();
                return;
            }
            const int port = readBridgePort();
            if (port <= 0) {
                setConnectionState(QStringLiteral("error"), QStringLiteral("Local bridge port unavailable"));
                scheduleReconnect();
                return;
            }
            m_socket.close();
            m_socket.open(QUrl(QStringLiteral("ws://127.0.0.1:%1").arg(port)));
        });
    } else if (mode == QLatin1String("ssh")) {
        startSshTunnel([this, stillSameProfile](bool ok, const QString &error) {
            if (!stillSameProfile()) {
                return;
            }
            if (!ok) {
                setConnectionState(QStringLiteral("error"), error);
                scheduleReconnect();
                return;
            }
            m_socket.close();
            m_socket.open(QUrl(QStringLiteral("ws://127.0.0.1:%1").arg(m_tunnelPort)));
        });
    } else if (mode == QLatin1String("ip")) {
        const QString url = profile->url.trimmed();
        const bool loopback = url.startsWith(QLatin1String("ws://127.0.0.1"))
            || url.startsWith(QLatin1String("ws://localhost"))
            || url.startsWith(QLatin1String("ws://[::1]"));
        if (!(url.startsWith(QLatin1String("wss://")) || (url.startsWith(QLatin1String("ws://")) && loopback))) {
            setConnectionState(QStringLiteral("error"),
                               QStringLiteral("IP profiles require a wss:// URL (ws:// only on loopback)"));
            return;
        }
        m_socket.close();
        m_socket.open(QUrl(url));
    } else {
        setConnectionState(QStringLiteral("error"), QStringLiteral("Unknown profile mode '%1'").arg(mode));
    }
}

void AgentClient::sendHello()
{
    const Profile *profile = activeProfile();
    QJsonArray capabilities = {
        QStringLiteral("core.hello"), QStringLiteral("core.ping"), QStringLiteral("core.cancel"),
        QStringLiteral("core.resume"), QStringLiteral("core.update"), QStringLiteral("chat.send"),
        QStringLiteral("chat.streaming"), QStringLiteral("chat.approvals"),
        QStringLiteral("sessions.list"), QStringLiteral("sessions.history"),
        QStringLiteral("memory.stats"), QStringLiteral("calendar.list"),
        QStringLiteral("specialists.list"), QStringLiteral("media.upload"),
        QStringLiteral("media.fetch"),
    };
    QJsonObject client;
    client.insert(QStringLiteral("name"), QStringLiteral("SoraOS Dynamic Island"));
    client.insert(QStringLiteral("product"), QStringLiteral("soradesk"));
    client.insert(QStringLiteral("version"), QStringLiteral("0.1.0"));
    client.insert(QStringLiteral("platform"), QStringLiteral("linux"));
    QJsonObject protocol;
    protocol.insert(QStringLiteral("min"), 2);
    protocol.insert(QStringLiteral("max"), 2);
    QJsonObject auth;
    auth.insert(QStringLiteral("token"), (profile && !profile->token.isEmpty())
                                           ? QJsonValue(profile->token)
                                           : QJsonValue(QJsonValue::Null));
    QJsonObject params;
    params.insert(QStringLiteral("client"), client);
    params.insert(QStringLiteral("protocol"), protocol);
    params.insert(QStringLiteral("capabilities"), capabilities);
    params.insert(QStringLiteral("auth"), auth);

    sendRequest(QStringLiteral("core.hello"), params,
                [this](bool ok, const QJsonValue &result, const QJsonObject &error) {
                    handleHelloResult(ok, result, error);
                }, 20000);
}

void AgentClient::handleHelloResult(bool ok, const QJsonValue &result, const QJsonObject &error)
{
    if (!ok) {
        const QString code = error.value(QStringLiteral("code")).toString();
        const QString message = error.value(QStringLiteral("message")).toString(QStringLiteral("Handshake failed"));
        if (code == QLatin1String("core.not_paired") || code == QLatin1String("core.unauthorized")) {
            m_paired = false;
            m_pairingCode.clear();
            setConnectionState(QStringLiteral("unauthorized"), message);
        } else {
            setConnectionState(QStringLiteral("error"), message);
        }
        return;
    }
    const QJsonObject obj = result.toObject();
    const QJsonObject auth = obj.value(QStringLiteral("auth")).toObject();
    m_paired = auth.value(QStringLiteral("paired")).toBool(false);
    const QJsonObject pairing = auth.value(QStringLiteral("pairing")).toObject();
    m_pairingCode = m_paired ? QString() : pairing.value(QStringLiteral("code")).toString();
    const QJsonObject limits = obj.value(QStringLiteral("limits")).toObject();
    const qint64 maxUpload = limits.value(QStringLiteral("max_upload_bytes")).toVariant().toLongLong();
    if (maxUpload > 0) {
        m_maxUploadBytes = maxUpload;
    }

    QString updatedToken;
    if (auth.value(QStringLiteral("token")).isString()) {
        updatedToken = auth.value(QStringLiteral("token")).toString();
    } else if (obj.value(QStringLiteral("device_token")).isString()) {
        updatedToken = obj.value(QStringLiteral("device_token")).toString();
    }
    Profile *profile = activeProfile();
    if (!updatedToken.isEmpty() && profile && profile->token != updatedToken) {
        persistToken(profile->id, updatedToken);
        emit profilesChanged();
    }

    if (m_paired) {
        m_reconnectAttempt = 0;
        const QJsonObject server = obj.value(QStringLiteral("server")).toObject();
        const QString serverName = server.value(QStringLiteral("name")).toString(QStringLiteral("SoraAgent"));
        const QString serverVersion = server.value(QStringLiteral("version")).toString();
        QString detail = QStringLiteral("Connected · %1").arg(serverName);
        if (!serverVersion.isEmpty()) {
            detail += QStringLiteral(" ") + serverVersion;
        }
        setConnectionState(QStringLiteral("connected"), detail);
        m_pingTimer.start();
        refreshSessions();
    } else {
        const QString detail = m_pairingCode.isEmpty()
            ? QStringLiteral("Pairing with SoraAgent is required")
            : QStringLiteral("Approve pairing on the SoraAgent host with: sora-desktop pairing approve %1").arg(m_pairingCode);
        setConnectionState(QStringLiteral("unauthorized"), detail);
    }
}

void AgentClient::handleTextMessage(const QString &text)
{
    QJsonParseError parseError{};
    const QJsonDocument doc = QJsonDocument::fromJson(text.toUtf8(), &parseError);
    if (parseError.error != QJsonParseError::NoError || !doc.isObject()) {
        return;
    }
    const QJsonObject frame = doc.object();
    if (frame.contains(QStringLiteral("ok"))) {
        handleResponse(frame);
    } else if (frame.contains(QStringLiteral("event"))) {
        handleEvent(frame);
    }
}

void AgentClient::handleResponse(const QJsonObject &frame)
{
    const QString id = frame.value(QStringLiteral("id")).toVariant().toString();
    auto it = m_pending.find(id);
    if (it == m_pending.end()) {
        return;
    }
    PendingRequest request = it.value();
    m_pending.erase(it);
    if (!request.callback) {
        return;
    }
    if (frame.value(QStringLiteral("ok")).toBool(false)) {
        request.callback(true, frame.value(QStringLiteral("result")), {});
    } else {
        request.callback(false, {}, frame.value(QStringLiteral("error")).toObject());
    }
}

QVariantMap AgentClient::attachmentFromJson(const QJsonObject &object) const
{
    QVariantMap map;
    map.insert(QStringLiteral("attachment_id"), object.value(QStringLiteral("attachment_id")).toString());
    map.insert(QStringLiteral("name"), object.value(QStringLiteral("name")).toString());
    map.insert(QStringLiteral("mime"), object.value(QStringLiteral("mime")).toString());
    map.insert(QStringLiteral("kind"), object.value(QStringLiteral("kind")).toString(QStringLiteral("file")));
    map.insert(QStringLiteral("size"), object.value(QStringLiteral("size")).toVariant().toLongLong());
    map.insert(QStringLiteral("durationMs"), object.value(QStringLiteral("duration_ms")).toInt());
    return map;
}

QVariantList AgentClient::normalizeAttachments(const QJsonArray &array) const
{
    QVariantList list;
    for (const QJsonValue &value : array) {
        if (value.isObject()) {
            list.append(attachmentFromJson(value.toObject()));
        }
    }
    return list;
}

QString AgentClient::attachmentPreview(const QString &attachmentId) const
{
    return m_attachmentPreviews.value(attachmentId);
}

void AgentClient::fetchAttachmentPreview(const QString &sessionId, const QVariantMap &attachment)
{
    const QString id = attachment.value(QStringLiteral("attachment_id")).toString();
    const QString kind = attachment.value(QStringLiteral("kind")).toString();
    if (id.isEmpty() || kind != QLatin1String("image") || m_attachmentPreviews.contains(id)) {
        return;
    }
    const qint64 size = attachment.value(QStringLiteral("size")).toLongLong();
    if (size > m_maxUploadBytes) {
        return;
    }
    const QString cacheDir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation)
        + QStringLiteral("/attachments");
    QDir().mkpath(cacheDir);
    const QString cached = cacheDir + QLatin1Char('/') + id;
    if (QFileInfo::exists(cached)) {
        m_attachmentPreviews.insert(id, QUrl::fromLocalFile(cached).toString());
        return;
    }
    QJsonObject params;
    params.insert(QStringLiteral("session_id"), sessionId);
    params.insert(QStringLiteral("attachment_id"), id);
    sendRequest(QStringLiteral("media.fetch"), params,
                [this, id, cached](bool ok, const QJsonValue &result, const QJsonObject &) {
                    if (!ok || !result.isObject()) {
                        return;
                    }
                    const QByteArray data = QByteArray::fromBase64(
                        result.toObject().value(QStringLiteral("data")).toString().toLatin1());
                    if (data.isEmpty()) {
                        return;
                    }
                    QFile file(cached);
                    if (file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
                        file.write(data);
                        file.close();
                        m_attachmentPreviews.insert(id, QUrl::fromLocalFile(cached).toString());
                        emit messagesChanged();
                    }
                }, 30000);
}

int AgentClient::messageIndex(const QString &messageId) const
{
    for (int i = 0; i < m_messages.size(); ++i) {
        if (m_messages.at(i).toMap().value(QStringLiteral("id")).toString() == messageId) {
            return i;
        }
    }
    return -1;
}

QVariantMap AgentClient::findMessage(const QString &messageId) const
{
    const int index = messageIndex(messageId);
    return index >= 0 ? m_messages.at(index).toMap() : QVariantMap();
}

int AgentClient::lastAssistantMessageIndex(const QString &turnId) const
{
    for (int i = m_messages.size() - 1; i >= 0; --i) {
        const QVariantMap message = m_messages.at(i).toMap();
        if (message.value(QStringLiteral("role")).toString() == QLatin1String("assistant")
            && (turnId.isEmpty() || message.value(QStringLiteral("turnId")).toString() == turnId)) {
            return i;
        }
    }
    return -1;
}

void AgentClient::applyHistoryResult(const QJsonObject &result)
{
    const QString sessionId = result.value(QStringLiteral("session_id")).toString(m_currentSessionId);
    m_currentSessionId = sessionId;
    m_messages.clear();
    m_approvals.clear();
    m_currentTurnId.clear();
    m_busy = false;
    m_progressText.clear();
    const QJsonArray array = result.value(QStringLiteral("messages")).toArray();
    for (const QJsonValue &value : array) {
        if (!value.isObject()) {
            continue;
        }
        const QJsonObject obj = value.toObject();
        QVariantMap message;
        message.insert(QStringLiteral("id"), obj.value(QStringLiteral("message_id")).toString());
        message.insert(QStringLiteral("role"), obj.value(QStringLiteral("role")).toString(QStringLiteral("assistant")));
        message.insert(QStringLiteral("text"), obj.value(QStringLiteral("text")).toString());
        message.insert(QStringLiteral("ts"), obj.value(QStringLiteral("ts")).toVariant().toLongLong());
        message.insert(QStringLiteral("streaming"), false);
        message.insert(QStringLiteral("turnId"), QString());
        QVariantList reasoning;
        for (const QJsonValue &r : obj.value(QStringLiteral("reasoning")).toArray()) {
            QVariantMap block;
            block.insert(QStringLiteral("text"), r.toObject().value(QStringLiteral("text")).toString());
            block.insert(QStringLiteral("done"), true);
            reasoning.append(block);
        }
        message.insert(QStringLiteral("reasoning"), reasoning);
        QVariantList tools;
        for (const QJsonValue &t : obj.value(QStringLiteral("tools")).toArray()) {
            tools.append(t.toObject().toVariantMap());
        }
        message.insert(QStringLiteral("tools"), tools);
        const QVariantList attachments = normalizeAttachments(obj.value(QStringLiteral("attachments")).toArray());
        message.insert(QStringLiteral("attachments"), attachments);
        m_messages.append(message);
        for (const QVariant &attachment : attachments) {
            fetchAttachmentPreview(sessionId, attachment.toMap());
        }
    }
    emit currentSessionChanged();
    emit messagesChanged();
    emit approvalsChanged();
    emit chatStateChanged();
    emit chatErrorChanged();
}

void AgentClient::refreshSessions()
{
    if (m_connectionState != QLatin1String("connected") || !m_paired) {
        return;
    }
    sendRequest(QStringLiteral("sessions.list"),
                QJsonObject{{QStringLiteral("limit"), 50}},
                [this](bool ok, const QJsonValue &result, const QJsonObject &) {
                    if (!ok || !result.isObject()) {
                        return;
                    }
                    const QJsonArray array = result.toObject().value(QStringLiteral("sessions")).toArray();
                    QVariantList sessions;
                    for (const QJsonValue &value : array) {
                        if (!value.isObject()) {
                            continue;
                        }
                        const QJsonObject obj = value.toObject();
                        QVariantMap item;
                        item.insert(QStringLiteral("id"), obj.value(QStringLiteral("id")).toString());
                        item.insert(QStringLiteral("title"), obj.value(QStringLiteral("title")).toString());
                        item.insert(QStringLiteral("updatedAt"), obj.value(QStringLiteral("updated_at")).toVariant().toLongLong());
                        item.insert(QStringLiteral("messageCount"), obj.value(QStringLiteral("message_count")).toInt());
                        sessions.append(item);
                    }
                    m_sessions = sessions;
                    emit sessionsChanged();
                    if (m_currentSessionId.isEmpty() && !m_userCreatedNewChat && !m_sessions.isEmpty()) {
                        const QString id = m_sessions.constFirst().toMap().value(QStringLiteral("id")).toString();
                        if (!id.isEmpty()) {
                            openSession(id);
                        }
                    }
                }, 20000);
}

void AgentClient::openSession(const QString &sessionId)
{
    if (sessionId.isEmpty()) {
        return;
    }
    m_currentSessionId = sessionId;
    m_userCreatedNewChat = false;
    emit currentSessionChanged();
    if (m_connectionState != QLatin1String("connected") || !m_paired) {
        return;
    }
    setChatError(QString());
    QJsonObject params;
    params.insert(QStringLiteral("session_id"), sessionId);
    params.insert(QStringLiteral("limit"), 100);
    sendRequest(QStringLiteral("sessions.history"), params,
                [this](bool ok, const QJsonValue &result, const QJsonObject &error) {
                    if (!ok || !result.isObject()) {
                        setChatError(error.value(QStringLiteral("message")).toString(QStringLiteral("Could not load session")));
                        return;
                    }
                    applyHistoryResult(result.toObject());
                }, 30000);
}

void AgentClient::newSession()
{
    m_currentSessionId.clear();
    m_userCreatedNewChat = true;
    m_messages.clear();
    m_approvals.clear();
    m_currentTurnId.clear();
    m_busy = false;
    m_uploading = false;
    m_progressText.clear();
    setChatError(QString());
    emit currentSessionChanged();
    emit messagesChanged();
    emit approvalsChanged();
    emit chatStateChanged();
}

void AgentClient::sendMessage(const QString &text)
{
    const QString trimmed = text.trimmed();
    if (trimmed.isEmpty() && m_pendingAttachments.isEmpty()) {
        return;
    }
    if (m_connectionState != QLatin1String("connected") || !m_paired) {
        setChatError(QStringLiteral("SoraAgent is not connected"));
        return;
    }
    if (m_busy) {
        setChatError(QStringLiteral("SoraAgent is still answering the previous message"));
        return;
    }
    if (m_uploading) {
        setChatError(QStringLiteral("Wait for the attachment upload to finish"));
        return;
    }
    QJsonObject params;
    params.insert(QStringLiteral("session_id"),
                  m_currentSessionId.isEmpty() ? QJsonValue(QJsonValue::Null) : QJsonValue(m_currentSessionId));
    params.insert(QStringLiteral("text"), trimmed);
    if (!m_pendingAttachments.isEmpty()) {
        QJsonArray ids;
        for (const QVariant &attachment : m_pendingAttachments) {
            const QString id = attachment.toMap().value(QStringLiteral("attachment_id")).toString();
            if (!id.isEmpty()) {
                ids.append(id);
            }
        }
        if (!ids.isEmpty()) {
            params.insert(QStringLiteral("attachments"), ids);
        }
    }
    setChatError(QString());
    sendRequest(QStringLiteral("chat.send"), params,
                [this](bool ok, const QJsonValue &result, const QJsonObject &error) {
                    if (!ok || !result.isObject()) {
                        const QString message = error.value(QStringLiteral("message")).toString(
                            QStringLiteral("Could not send the message"));
                        setChatError(message);
                        return;
                    }
                    const QJsonObject obj = result.toObject();
                    const QString sessionId = obj.value(QStringLiteral("session_id")).toString();
                    const QString turnId = obj.value(QStringLiteral("turn_id")).toString();
                    if (!sessionId.isEmpty() && sessionId != m_currentSessionId) {
                        m_currentSessionId = sessionId;
                        m_userCreatedNewChat = false;
                        emit currentSessionChanged();
                    }
                    m_currentTurnId = turnId;
                    m_busy = true;
                    m_progressText.clear();
                    m_pendingAttachments.clear();
                    emit pendingAttachmentsChanged();
                    emit chatStateChanged();
                    m_sessionRefreshTimer.start();
                }, 30000);
}

void AgentClient::interrupt()
{
    if (!m_busy || m_currentTurnId.isEmpty()) {
        return;
    }
    QJsonObject params;
    params.insert(QStringLiteral("session_id"), m_currentSessionId);
    params.insert(QStringLiteral("turn_id"), m_currentTurnId);
    sendRequest(QStringLiteral("chat.interrupt"), params,
                [this](bool ok, const QJsonValue &, const QJsonObject &error) {
                    if (!ok && error.value(QStringLiteral("code")).toString() == QLatin1String("chat.no_turn")) {
                        m_busy = false;
                        m_currentTurnId.clear();
                        m_progressText.clear();
                        emit chatStateChanged();
                    }
                }, 15000);
}

void AgentClient::attachFile(const QString &path)
{
    if (m_connectionState != QLatin1String("connected") || !m_paired) {
        setChatError(QStringLiteral("SoraAgent is not connected"));
        return;
    }
    if (m_uploading) {
        return;
    }
    if (path.isEmpty()) {
        return;
    }
    QString localPath = path;
    if (localPath.startsWith(QLatin1String("file:"))) {
        localPath = QUrl(localPath).toLocalFile();
    }
    QFileInfo info(localPath);
    if (!info.isFile()) {
        setChatError(QStringLiteral("Attachment not found: %1").arg(localPath));
        return;
    }
    if (info.size() > m_maxUploadBytes) {
        setChatError(QStringLiteral("Attachment is larger than the upload limit"));
        return;
    }
    QFile file(localPath);
    if (!file.open(QIODevice::ReadOnly)) {
        setChatError(QStringLiteral("Could not read %1").arg(localPath));
        return;
    }
    QMimeDatabase mimeDb;
    const QMimeType mime = mimeDb.mimeTypeForFileNameAndData(localPath, file.peek(4096));
    QString kind = QStringLiteral("file");
    if (mime.name().startsWith(QLatin1String("image/"))) {
        kind = QStringLiteral("image");
    } else if (mime.name().startsWith(QLatin1String("audio/"))) {
        kind = QStringLiteral("audio");
    } else if (mime.name().startsWith(QLatin1String("video/"))) {
        kind = QStringLiteral("video");
    }
    const QByteArray bytes = file.readAll();
    QJsonObject params;
    params.insert(QStringLiteral("name"), info.fileName());
    params.insert(QStringLiteral("mime"), mime.name());
    params.insert(QStringLiteral("kind"), kind);
    params.insert(QStringLiteral("data"), QString::fromLatin1(bytes.toBase64()));
    m_uploading = true;
    setChatError(QString());
    emit chatStateChanged();
    sendRequest(QStringLiteral("media.upload"), params,
                [this](bool ok, const QJsonValue &result, const QJsonObject &error) {
                    m_uploading = false;
                    if (!ok || !result.isObject()) {
                        setChatError(error.value(QStringLiteral("message")).toString(
                            QStringLiteral("Attachment upload failed")));
                        emit chatStateChanged();
                        return;
                    }
                    m_pendingAttachments.append(attachmentFromJson(result.toObject()));
                    emit pendingAttachmentsChanged();
                    emit chatStateChanged();
                }, 60000);
}

void AgentClient::removePendingAttachment(int index)
{
    if (index < 0 || index >= m_pendingAttachments.size()) {
        return;
    }
    m_pendingAttachments.removeAt(index);
    emit pendingAttachmentsChanged();
}

void AgentClient::clearPendingAttachments()
{
    if (m_pendingAttachments.isEmpty()) {
        return;
    }
    m_pendingAttachments.clear();
    emit pendingAttachmentsChanged();
}

void AgentClient::approve(const QString &approvalId)
{
    if (approvalId.isEmpty()) {
        return;
    }
    sendRequest(QStringLiteral("chat.approve"), QJsonObject{{QStringLiteral("approval_id"), approvalId}},
                [this, approvalId](bool ok, const QJsonValue &, const QJsonObject &error) {
                    if (!ok) {
                        setChatError(error.value(QStringLiteral("message")).toString(
                            QStringLiteral("Approval failed")));
                        return;
                    }
                    for (int i = m_approvals.size() - 1; i >= 0; --i) {
                        if (m_approvals.at(i).toMap().value(QStringLiteral("approvalId")).toString() == approvalId) {
                            m_approvals.removeAt(i);
                        }
                    }
                    emit approvalsChanged();
                }, 20000);
}

void AgentClient::deny(const QString &approvalId)
{
    if (approvalId.isEmpty()) {
        return;
    }
    QJsonObject params{{QStringLiteral("approval_id"), approvalId}};
    sendRequest(QStringLiteral("chat.deny"), params,
                [this, approvalId](bool ok, const QJsonValue &, const QJsonObject &error) {
                    if (!ok) {
                        setChatError(error.value(QStringLiteral("message")).toString(
                            QStringLiteral("Denial failed")));
                        return;
                    }
                    for (int i = m_approvals.size() - 1; i >= 0; --i) {
                        if (m_approvals.at(i).toMap().value(QStringLiteral("approvalId")).toString() == approvalId) {
                            m_approvals.removeAt(i);
                        }
                    }
                    emit approvalsChanged();
                }, 20000);
}

void AgentClient::copyText(const QString &text)
{
    if (QClipboard *clipboard = QGuiApplication::clipboard()) {
        clipboard->setText(text);
    }
}

void AgentClient::appendReasoningDelta(const QJsonObject &event)
{
    const QString sessionId = event.value(QStringLiteral("session_id")).toString();
    if (!m_currentSessionId.isEmpty() && sessionId != m_currentSessionId) {
        return;
    }
    const QString messageId = event.value(QStringLiteral("message_id")).toString();
    int index = messageIndex(messageId);
    if (index < 0) {
        QVariantMap message;
        message.insert(QStringLiteral("id"), messageId.isEmpty() ? QUuid::createUuid().toString() : messageId);
        message.insert(QStringLiteral("role"), QStringLiteral("assistant"));
        message.insert(QStringLiteral("text"), QString());
        message.insert(QStringLiteral("ts"), QDateTime::currentMSecsSinceEpoch());
        message.insert(QStringLiteral("streaming"), true);
        message.insert(QStringLiteral("turnId"), event.value(QStringLiteral("turn_id")).toString());
        message.insert(QStringLiteral("reasoning"), QVariantList());
        message.insert(QStringLiteral("tools"), QVariantList());
        message.insert(QStringLiteral("attachments"), QVariantList());
        m_messages.append(message);
        index = m_messages.size() - 1;
    }
    QVariantMap message = m_messages.at(index).toMap();
    QVariantList reasoning = message.value(QStringLiteral("reasoning")).toList();
    const QString delta = event.value(QStringLiteral("text_delta")).toString();
    if (reasoning.isEmpty() || reasoning.last().toMap().value(QStringLiteral("done")).toBool()) {
        reasoning.append(QVariantMap{{QStringLiteral("text"), delta}, {QStringLiteral("done"), false}});
    } else {
        QVariantMap last = reasoning.last().toMap();
        last.insert(QStringLiteral("text"), last.value(QStringLiteral("text")).toString() + delta);
        reasoning[reasoning.size() - 1] = last;
    }
    message.insert(QStringLiteral("reasoning"), reasoning);
    message.insert(QStringLiteral("streaming"), true);
    m_messages[index] = message;
    emit messagesChanged();
}

void AgentClient::endReasoning(const QJsonObject &event)
{
    const QString sessionId = event.value(QStringLiteral("session_id")).toString();
    if (!m_currentSessionId.isEmpty() && sessionId != m_currentSessionId) {
        return;
    }
    const int index = messageIndex(event.value(QStringLiteral("message_id")).toString());
    if (index < 0) {
        return;
    }
    QVariantMap message = m_messages.at(index).toMap();
    QVariantList reasoning = message.value(QStringLiteral("reasoning")).toList();
    if (!reasoning.isEmpty()) {
        QVariantMap last = reasoning.last().toMap();
        last.insert(QStringLiteral("done"), true);
        reasoning[reasoning.size() - 1] = last;
        message.insert(QStringLiteral("reasoning"), reasoning);
        m_messages[index] = message;
        emit messagesChanged();
    }
}

void AgentClient::appendOrUpdateTool(const QJsonObject &event)
{
    const QString sessionId = event.value(QStringLiteral("session_id")).toString();
    if (!m_currentSessionId.isEmpty() && sessionId != m_currentSessionId) {
        return;
    }
    const QString turnId = event.value(QStringLiteral("turn_id")).toString();
    int index = lastAssistantMessageIndex(turnId);
    const QString toolCallId = event.value(QStringLiteral("tool_call_id")).toString();
    if (index < 0) {
        QVariantMap message;
        message.insert(QStringLiteral("id"), QUuid::createUuid().toString());
        message.insert(QStringLiteral("role"), QStringLiteral("assistant"));
        message.insert(QStringLiteral("text"), QString());
        message.insert(QStringLiteral("ts"), QDateTime::currentMSecsSinceEpoch());
        message.insert(QStringLiteral("streaming"), true);
        message.insert(QStringLiteral("turnId"), turnId);
        message.insert(QStringLiteral("reasoning"), QVariantList());
        message.insert(QStringLiteral("tools"), QVariantList());
        message.insert(QStringLiteral("attachments"), QVariantList());
        m_messages.append(message);
        index = m_messages.size() - 1;
    }
    QVariantMap message = m_messages.at(index).toMap();
    QVariantList tools = message.value(QStringLiteral("tools")).toList();
    bool updated = false;
    for (int i = 0; i < tools.size(); ++i) {
        QVariantMap tool = tools.at(i).toMap();
        if (!toolCallId.isEmpty() && tool.value(QStringLiteral("tool_call_id")).toString() == toolCallId) {
            tool.insert(QStringLiteral("name"), event.value(QStringLiteral("name")).toString(tool.value(QStringLiteral("name")).toString()));
            tool.insert(QStringLiteral("phase"), event.value(QStringLiteral("phase")).toString());
            tool.insert(QStringLiteral("summary"), event.value(QStringLiteral("summary")).toString());
            tool.insert(QStringLiteral("ok"), event.value(QStringLiteral("ok")).toBool(true));
            tools[i] = tool;
            updated = true;
            break;
        }
    }
    if (!updated) {
        QVariantMap tool;
        tool.insert(QStringLiteral("tool_call_id"), toolCallId);
        tool.insert(QStringLiteral("name"), event.value(QStringLiteral("name")).toString(QStringLiteral("tool")));
        tool.insert(QStringLiteral("phase"), event.value(QStringLiteral("phase")).toString());
        tool.insert(QStringLiteral("summary"), event.value(QStringLiteral("summary")).toString());
        tool.insert(QStringLiteral("ok"), event.value(QStringLiteral("ok")).toBool(true));
        tools.append(tool);
    }
    message.insert(QStringLiteral("tools"), tools);
    m_messages[index] = message;
    emit messagesChanged();
}

void AgentClient::handleEvent(const QJsonObject &frame)
{
    const QString type = frame.value(QStringLiteral("type")).toString();
    const QJsonObject event = frame.value(QStringLiteral("event")).toObject();

    if (type == QLatin1String("core.pairing.approved")) {
        const QString token = event.value(QStringLiteral("device_token")).toString();
        Profile *profile = activeProfile();
        if (profile && !token.isEmpty()) {
            persistToken(profile->id, token);
            m_pairingCode.clear();
            m_paired = true;
            emit profilesChanged();
            sendHello();
        }
        return;
    }
    if (type == QLatin1String("core.pairing.denied")) {
        m_pairingCode.clear();
        setConnectionState(QStringLiteral("unauthorized"),
                           event.value(QStringLiteral("reason")).toString(QStringLiteral("Pairing denied")));
        return;
    }
    if (type == QLatin1String("core.error")) {
        const QString message = event.value(QStringLiteral("message")).toString(QStringLiteral("SoraAgent reported an error"));
        m_statusDetail = message;
        emit connectionChanged();
        emit connectionNotification(message, true);
        return;
    }
    if (type == QLatin1String("core.unauthorized")) {
        m_paired = false;
        setConnectionState(QStringLiteral("unauthorized"),
                           event.value(QStringLiteral("message")).toString(QStringLiteral("Unauthorized")));
        return;
    }
    if (type == QLatin1String("sessions.updated")) {
        if (!m_sessionRefreshTimer.isActive()) {
            m_sessionRefreshTimer.start();
        }
        return;
    }
    if (type == QLatin1String("chat.message")) {
        const QString sessionId = event.value(QStringLiteral("session_id")).toString();
        if (m_currentSessionId.isEmpty()) {
            m_currentSessionId = sessionId;
            emit currentSessionChanged();
        }
        if (sessionId != m_currentSessionId) {
            return;
        }
        const QString messageId = event.value(QStringLiteral("message_id")).toString();
        const QString role = event.value(QStringLiteral("role")).toString(QStringLiteral("assistant"));
        const QString text = event.value(QStringLiteral("text")).toString();
        const QString turnId = event.value(QStringLiteral("turn_id")).toString();
        int index = messageIndex(messageId);
        if (index < 0) {
            QVariantMap message;
            message.insert(QStringLiteral("id"), messageId.isEmpty() ? QUuid::createUuid().toString() : messageId);
            message.insert(QStringLiteral("role"), role);
            message.insert(QStringLiteral("text"), text);
            message.insert(QStringLiteral("ts"), event.value(QStringLiteral("ts")).toVariant().toLongLong());
            message.insert(QStringLiteral("streaming"), false);
            message.insert(QStringLiteral("turnId"), turnId);
            message.insert(QStringLiteral("reasoning"), QVariantList());
            message.insert(QStringLiteral("tools"), QVariantList());
            message.insert(QStringLiteral("attachments"), QVariantList());
            m_messages.append(message);
            index = m_messages.size() - 1;
        }
        QVariantMap message = m_messages.at(index).toMap();
        if (event.value(QStringLiteral("replaced")).toBool(false)) {
            message.insert(QStringLiteral("text"), QString());
            message.insert(QStringLiteral("streaming"), true);
            m_messages[index] = message;
            emit messagesChanged();
            return;
        }
        message.insert(QStringLiteral("role"), role);
        message.insert(QStringLiteral("text"), text);
        if (!event.value(QStringLiteral("ts")).isUndefined() && !event.value(QStringLiteral("ts")).isNull()) {
            message.insert(QStringLiteral("ts"), event.value(QStringLiteral("ts")).toVariant().toLongLong());
        }
        message.insert(QStringLiteral("turnId"), turnId);
        message.insert(QStringLiteral("streaming"), false);
        const QVariantList attachments = normalizeAttachments(event.value(QStringLiteral("attachments")).toArray());
        if (!attachments.isEmpty() || role == QLatin1String("user")) {
            message.insert(QStringLiteral("attachments"), attachments);
        }
        m_messages[index] = message;
        for (const QVariant &attachment : attachments) {
            fetchAttachmentPreview(sessionId, attachment.toMap());
        }
        emit messagesChanged();
        return;
    }
    if (type == QLatin1String("chat.delta")) {
        const QString sessionId = event.value(QStringLiteral("session_id")).toString();
        if (!m_currentSessionId.isEmpty() && sessionId != m_currentSessionId) {
            return;
        }
        const QString messageId = event.value(QStringLiteral("message_id")).toString();
        int index = messageIndex(messageId);
        if (index < 0) {
            QVariantMap message;
            message.insert(QStringLiteral("id"), messageId.isEmpty() ? QUuid::createUuid().toString() : messageId);
            message.insert(QStringLiteral("role"), QStringLiteral("assistant"));
            message.insert(QStringLiteral("text"), QString());
            message.insert(QStringLiteral("ts"), QDateTime::currentMSecsSinceEpoch());
            message.insert(QStringLiteral("streaming"), true);
            message.insert(QStringLiteral("turnId"), event.value(QStringLiteral("turn_id")).toString());
            message.insert(QStringLiteral("reasoning"), QVariantList());
            message.insert(QStringLiteral("tools"), QVariantList());
            message.insert(QStringLiteral("attachments"), QVariantList());
            m_messages.append(message);
            index = m_messages.size() - 1;
        }
        QVariantMap message = m_messages.at(index).toMap();
        message.insert(QStringLiteral("text"),
                       message.value(QStringLiteral("text")).toString()
                           + event.value(QStringLiteral("text_delta")).toString());
        message.insert(QStringLiteral("streaming"), true);
        m_messages[index] = message;
        emit messagesChanged();
        return;
    }
    if (type == QLatin1String("chat.reasoning.delta")) {
        appendReasoningDelta(event);
        return;
    }
    if (type == QLatin1String("chat.reasoning.end")) {
        endReasoning(event);
        return;
    }
    if (type == QLatin1String("chat.tool") || type == QLatin1String("chat.file_edit")) {
        appendOrUpdateTool(event);
        return;
    }
    if (type == QLatin1String("chat.progress")) {
        const QString sessionId = event.value(QStringLiteral("session_id")).toString();
        if (m_currentSessionId.isEmpty() || sessionId == m_currentSessionId) {
            m_progressText = event.value(QStringLiteral("text")).toString();
            emit chatStateChanged();
        }
        return;
    }
    if (type == QLatin1String("chat.approval")) {
        const QString sessionId = event.value(QStringLiteral("session_id")).toString();
        if (!m_currentSessionId.isEmpty() && sessionId != m_currentSessionId) {
            return;
        }
        QVariantMap approval;
        approval.insert(QStringLiteral("sessionId"), sessionId);
        approval.insert(QStringLiteral("turnId"), event.value(QStringLiteral("turn_id")).toString());
        approval.insert(QStringLiteral("approvalId"), event.value(QStringLiteral("approval_id")).toString());
        approval.insert(QStringLiteral("tool"), event.value(QStringLiteral("tool")).toString());
        approval.insert(QStringLiteral("summary"), event.value(QStringLiteral("summary")).toString());
        approval.insert(QStringLiteral("argsPreview"), event.value(QStringLiteral("args_preview")).toString());
        approval.insert(QStringLiteral("deadline"), event.value(QStringLiteral("deadline")).toVariant().toLongLong());
        m_approvals.append(approval);
        emit approvalsChanged();
        return;
    }
    if (type == QLatin1String("chat.turn.end")) {
        const QString sessionId = event.value(QStringLiteral("session_id")).toString();
        const QString turnId = event.value(QStringLiteral("turn_id")).toString();
        if (!m_currentSessionId.isEmpty() && sessionId != m_currentSessionId) {
            return;
        }
        if (turnId == m_currentTurnId || m_currentTurnId.isEmpty()) {
            m_busy = false;
            m_currentTurnId.clear();
        }
        m_progressText.clear();
        for (int i = 0; i < m_messages.size(); ++i) {
            QVariantMap message = m_messages.at(i).toMap();
            if (message.value(QStringLiteral("turnId")).toString() == turnId) {
                message.insert(QStringLiteral("streaming"), false);
                m_messages[i] = message;
            }
        }
        const QString status = event.value(QStringLiteral("status")).toString();
        const QString errorText = event.value(QStringLiteral("error")).toString();
        if (status != QLatin1String("completed") && !errorText.isEmpty()) {
            setChatError(errorText);
        }
        emit messagesChanged();
        emit chatStateChanged();
        if (!m_sessionRefreshTimer.isActive()) {
            m_sessionRefreshTimer.start();
        }
        return;
    }
}
