#include "systemcontroller.h"

#include <QDBusConnection>
#include <QDateTime>
#include <QFutureWatcher>
#include <QHash>
#include <QProcessEnvironment>
#include <QtConcurrent/QtConcurrentRun>
#include <algorithm>
#include <functional>
#include <memory>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusVariant>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTimer>

namespace {

struct CmdResult {
    bool started = false;
    int exitCode = -1;
    QString out;
    QString err;

    bool ok() const { return started && exitCode == 0; }
};

CmdResult runCommand(const QString &program, const QStringList &args, int timeoutMs)
{
    CmdResult result;
    QProcess process;
    process.start(program, args);
    if (!process.waitForStarted(500)) {
        result.err = process.errorString();
        return result;
    }
    result.started = true;
    if (!process.waitForFinished(timeoutMs)) {
        process.kill();
        process.waitForFinished(300);
        result.err = QStringLiteral("command timed out");
        return result;
    }
    result.exitCode = process.exitStatus() == QProcess::NormalExit ? process.exitCode() : -1;
    result.out = QString::fromUtf8(process.readAllStandardOutput());
    result.err = QString::fromUtf8(process.readAllStandardError());
    return result;
}

void runAsync(QObject *context,
              const QString &program,
              const QStringList &args,
              const QByteArray &input,
              int timeoutMs,
              std::function<void(const CmdResult &)> callback)
{
    auto *process = new QProcess(context);
    auto *timer = new QTimer(process);
    timer->setSingleShot(true);
    auto finished = std::make_shared<bool>(false);

    auto complete = [process, timer, finished, callback](const CmdResult &result) {
        if (*finished) {
            return;
        }
        *finished = true;
        timer->stop();
        process->deleteLater();
        timer->deleteLater();
        callback(result);
    };

    QObject::connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), context,
                     [process, complete](int exitCode, QProcess::ExitStatus status) {
                         CmdResult result;
                         result.started = true;
                         result.exitCode = status == QProcess::NormalExit ? exitCode : -1;
                         result.out = QString::fromUtf8(process->readAllStandardOutput());
                         result.err = QString::fromUtf8(process->readAllStandardError());
                         complete(result);
                     });
    QObject::connect(process, &QProcess::errorOccurred, context,
                     [process, complete](QProcess::ProcessError error) {
                         if (error == QProcess::FailedToStart) {
                             CmdResult result;
                             result.err = process->errorString();
                             complete(result);
                         }
                     });
    QObject::connect(timer, &QTimer::timeout, context, [process, complete]() {
        process->kill();
        CmdResult result;
        result.started = true;
        result.exitCode = -1;
        result.err = QStringLiteral("command timed out");
        result.out = QString::fromUtf8(process->readAllStandardOutput());
        complete(result);
    });
    timer->start(timeoutMs);
    process->start(program, args);
    if (!input.isEmpty()) {
        process->write(input);
    }
    process->closeWriteChannel();
}

QString stripAnsi(const QString &text)
{
    static const QRegularExpression ansi(QStringLiteral("\\x1B\\[[0-9;]*[A-Za-z]"));
    QString copy = text;
    copy.remove(ansi);
    return copy;
}

QStringList splitTerse(const QString &line)
{
    QStringList fields;
    QString current;
    bool escaped = false;
    for (const QChar ch : line) {
        if (escaped) {
            current.append(ch);
            escaped = false;
        } else if (ch == QLatin1Char('\\')) {
            escaped = true;
        } else if (ch == QLatin1Char(':')) {
            fields.append(current);
            current.clear();
        } else {
            current.append(ch);
        }
    }
    fields.append(current);
    return fields;
}

QString cleanLine(QString line)
{
    return stripAnsi(line).trimmed();
}

struct NetworkSnapshot {
    bool wifiEnabled = false;
    QString status;
    QString activeWifiDevice;
    QString activeWifiConnection;
    QVariantList networks;
};

NetworkSnapshot fetchNetwork()
{
    NetworkSnapshot snap;
    const CmdResult devices = runCommand(
        QStringLiteral("nmcli"),
        {QStringLiteral("-t"), QStringLiteral("-f"), QStringLiteral("DEVICE,TYPE,STATE,CONNECTION"),
         QStringLiteral("device")},
        2000);
    QString status;
    QString activeWifiDevice;
    QString activeWifiConnection;
    bool sawWifi = false;
    if (devices.ok()) {
        const QStringList lines = devices.out.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        for (const QString &raw : lines) {
            const QStringList fields = splitTerse(raw);
            if (fields.size() < 4) {
                continue;
            }
            const QString device = fields.at(0);
            const QString type = fields.at(1);
            const QString state = fields.at(2);
            const QString connection = fields.at(3);
            if (type == QLatin1String("wifi")) {
                sawWifi = true;
                if (state == QLatin1String("connected")) {
                    activeWifiDevice = device;
                    activeWifiConnection = connection;
                    status = connection.isEmpty() ? QStringLiteral("Wi-Fi · Connected")
                                                  : QStringLiteral("Wi-Fi · %1").arg(connection);
                }
            } else if (type == QLatin1String("ethernet") && state == QLatin1String("connected")) {
                status = connection.isEmpty() ? QStringLiteral("Ethernet · Connected")
                                              : QStringLiteral("Ethernet · %1").arg(connection);
            } else if (state == QLatin1String("connecting") && status.isEmpty()) {
                status = QStringLiteral("Connecting…");
            }
        }
    }
    if (status.isEmpty()) {
        status = sawWifi ? QStringLiteral("Offline") : QStringLiteral("Network unavailable");
    }
    snap.status = status;
    snap.activeWifiDevice = activeWifiDevice;
    snap.activeWifiConnection = activeWifiConnection;

    const CmdResult radio = runCommand(
        QStringLiteral("nmcli"), {QStringLiteral("radio"), QStringLiteral("wifi")}, 1500);
    snap.wifiEnabled = radio.ok()
        && radio.out.trimmed().compare(QLatin1String("enabled"), Qt::CaseInsensitive) == 0;

    QVariantList networks;
    if (snap.wifiEnabled) {
        const CmdResult wifi = runCommand(
            QStringLiteral("nmcli"),
            {QStringLiteral("-t"), QStringLiteral("-f"), QStringLiteral("IN-USE,SSID,SIGNAL,SECURITY"),
             QStringLiteral("device"), QStringLiteral("wifi"), QStringLiteral("list"),
             QStringLiteral("--rescan"), QStringLiteral("no")},
            4000);
        if (wifi.ok()) {
            QHash<QString, QVariantMap> bySsid;
            const QStringList lines = wifi.out.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
            for (const QString &raw : lines) {
                const QStringList fields = splitTerse(raw);
                if (fields.size() < 4) {
                    continue;
                }
                const QString inUse = fields.at(0).trimmed();
                const QString ssid = fields.at(1);
                if (ssid.isEmpty()) {
                    continue;
                }
                bool signalOk = false;
                const int signal = fields.at(2).toInt(&signalOk);
                const QString security = fields.at(3).trimmed();
                const bool secured = !security.isEmpty() && security != QLatin1String("--")
                    && security.compare(QLatin1String("(none)"), Qt::CaseInsensitive) != 0;
                QVariantMap entry;
                entry.insert(QStringLiteral("ssid"), ssid);
                entry.insert(QStringLiteral("signal"), signalOk ? signal : 0);
                entry.insert(QStringLiteral("security"), secured ? security : QString());
                entry.insert(QStringLiteral("secured"), secured);
                entry.insert(QStringLiteral("active"), inUse == QLatin1String("*"));
                auto existing = bySsid.find(ssid);
                if (existing == bySsid.end()
                    || existing.value().value(QStringLiteral("active")).toBool() == false) {
                    bySsid.insert(ssid, entry);
                }
                if (inUse == QLatin1String("*")) {
                    bySsid.insert(ssid, entry);
                }
            }
            QList<QVariantMap> list;
            for (auto it = bySsid.cbegin(); it != bySsid.cend(); ++it) {
                list.append(it.value());
            }
            std::sort(list.begin(), list.end(), [](const QVariantMap &a, const QVariantMap &b) {
                const bool aa = a.value(QStringLiteral("active")).toBool();
                const bool ba = b.value(QStringLiteral("active")).toBool();
                if (aa != ba) {
                    return aa;
                }
                return a.value(QStringLiteral("signal")).toInt() > b.value(QStringLiteral("signal")).toInt();
            });
            for (const QVariantMap &item : list) {
                networks.append(item);
            }
        }
    }
    snap.networks = networks;
    return snap;
}

struct BluetoothSnapshot {
    bool available = false;
    bool powered = false;
    bool discovering = false;
    QVariantList devices;
};

BluetoothSnapshot fetchBluetooth()
{
    BluetoothSnapshot snap;
    const CmdResult show = runCommand(QStringLiteral("bluetoothctl"),
                                      {QStringLiteral("show")}, 2000);
    const bool available = show.ok() && show.out.contains(QLatin1String("Controller "));
    bool powered = false;
    bool discovering = false;
    if (available) {
        const QStringList lines = cleanLine(show.out).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        for (const QString &line : lines) {
            const QString trimmed = line.trimmed();
            if (trimmed.startsWith(QLatin1String("Powered:"))) {
                powered = trimmed.endsWith(QLatin1String("yes"));
            } else if (trimmed.startsWith(QLatin1String("Discovering:"))) {
                discovering = trimmed.endsWith(QLatin1String("yes"));
            }
        }
    }

    QVariantList devices;
    if (available) {
        const CmdResult list = runCommand(QStringLiteral("bluetoothctl"),
                                          {QStringLiteral("devices")}, 2000);
        if (list.ok()) {
            const QStringList lines = cleanLine(list.out).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
            int count = 0;
            for (const QString &line : lines) {
                if (!line.startsWith(QLatin1String("Device ")) || count >= 24) {
                    continue;
                }
                const QString rest = line.mid(7).trimmed();
                const int space = rest.indexOf(QLatin1Char(' '));
                if (space <= 0) {
                    continue;
                }
                const QString address = rest.left(space);
                const QString fallbackName = rest.mid(space + 1).trimmed();
                const CmdResult info = runCommand(QStringLiteral("bluetoothctl"),
                                                  {QStringLiteral("info"), address}, 1200);
                QVariantMap device;
                device.insert(QStringLiteral("address"), address);
                device.insert(QStringLiteral("name"), fallbackName.isEmpty() ? address : fallbackName);
                device.insert(QStringLiteral("alias"), fallbackName);
                device.insert(QStringLiteral("paired"), false);
                device.insert(QStringLiteral("connected"), false);
                device.insert(QStringLiteral("trusted"), false);
                device.insert(QStringLiteral("icon"), QString());
                if (info.ok()) {
                    const QStringList infoLines = cleanLine(info.out).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
                    for (const QString &rawInfo : infoLines) {
                        const QString text = rawInfo.trimmed();
                        if (text.startsWith(QLatin1String("Name:"))) {
                            device.insert(QStringLiteral("name"), text.mid(5).trimmed());
                        } else if (text.startsWith(QLatin1String("Alias:"))) {
                            device.insert(QStringLiteral("alias"), text.mid(6).trimmed());
                        } else if (text.startsWith(QLatin1String("Paired:"))) {
                            device.insert(QStringLiteral("paired"), text.endsWith(QLatin1String("yes")));
                        } else if (text.startsWith(QLatin1String("Connected:"))) {
                            device.insert(QStringLiteral("connected"), text.endsWith(QLatin1String("yes")));
                        } else if (text.startsWith(QLatin1String("Trusted:"))) {
                            device.insert(QStringLiteral("trusted"), text.endsWith(QLatin1String("yes")));
                        } else if (text.startsWith(QLatin1String("Icon:"))) {
                            device.insert(QStringLiteral("icon"), text.mid(5).trimmed());
                        }
                    }
                }
                const QString name = device.value(QStringLiteral("name")).toString();
                if (device.value(QStringLiteral("alias")).toString().isEmpty()) {
                    device.insert(QStringLiteral("alias"), name);
                }
                devices.append(device);
                ++count;
            }
        }
    }
    std::sort(devices.begin(), devices.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap am = a.toMap();
        const QVariantMap bm = b.toMap();
        const bool ac = am.value(QStringLiteral("connected")).toBool();
        const bool bc = bm.value(QStringLiteral("connected")).toBool();
        if (ac != bc) {
            return ac;
        }
        const bool ap = am.value(QStringLiteral("paired")).toBool();
        const bool bp = bm.value(QStringLiteral("paired")).toBool();
        if (ap != bp) {
            return ap;
        }
        return am.value(QStringLiteral("name")).toString().localeAwareCompare(
                   bm.value(QStringLiteral("name")).toString()) < 0;
    });
    snap.available = available;
    snap.powered = powered;
    snap.discovering = discovering;
    snap.devices = devices;
    return snap;
}

struct PowerSnapshot {
    QString profile;
    QStringList profiles;
};

PowerSnapshot fetchPower()
{
    PowerSnapshot snap;
    const CmdResult current = runCommand(QStringLiteral("powerprofilesctl"),
                                         {QStringLiteral("get")}, 1500);
    snap.profile = current.ok() ? current.out.trimmed() : QString();
    const CmdResult list = runCommand(QStringLiteral("powerprofilesctl"),
                                      {QStringLiteral("list")}, 1500);
    if (list.ok()) {
        static const QRegularExpression re(QStringLiteral("^\\s*\\*?\\s*([A-Za-z0-9_-]+):\\s*$"));
        const QStringList lines = list.out.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        for (const QString &line : lines) {
            const QRegularExpressionMatch match = re.match(line);
            if (match.hasMatch()) {
                const QString name = match.captured(1);
                if (!snap.profiles.contains(name)) {
                    snap.profiles << name;
                }
            }
        }
    }
    if (snap.profiles.isEmpty()) {
        snap.profiles = {QStringLiteral("power-saver"), QStringLiteral("balanced"), QStringLiteral("performance")};
    }
    return snap;
}

struct FirewallSnapshot {
    QString status;
    QString detail;
};

FirewallSnapshot fetchFirewall()
{
    FirewallSnapshot snap;
    if (!QFileInfo::exists(QStringLiteral("/usr/bin/firewalld"))) {
        snap.status = QStringLiteral("not-installed");
        snap.detail = QStringLiteral("firewalld is not installed");
        return snap;
    }
    const CmdResult active = runCommand(QStringLiteral("systemctl"),
                                        {QStringLiteral("is-active"), QStringLiteral("firewalld")}, 1500);
    const QString activeText = active.out.trimmed();
    const CmdResult enabled = runCommand(QStringLiteral("systemctl"),
                                         {QStringLiteral("is-enabled"), QStringLiteral("firewalld")}, 1500);
    const QString enabledText = enabled.out.trimmed();
    snap.status = activeText.isEmpty() ? QStringLiteral("inactive") : activeText;
    snap.detail = QStringLiteral("firewalld · %1 (%2)")
                      .arg(snap.status, enabledText.isEmpty() ? QStringLiteral("disabled") : enabledText);
    return snap;
}

QString fetchClipboardText()
{
    const CmdResult paste = runCommand(
        QStringLiteral("wl-paste"),
        {QStringLiteral("--no-newline"), QStringLiteral("--type"), QStringLiteral("text/plain")},
        700);
    if (paste.ok() && !paste.out.trimmed().isEmpty()) {
        return paste.out;
    }
    // Fallback for X11 sessions or systems without wl-clipboard.
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.klipper"), QStringLiteral("/klipper"),
        QStringLiteral("org.kde.klipper.klipper"), QStringLiteral("getClipboardContents"));
    const QDBusMessage reply = QDBusConnection::sessionBus().call(msg, QDBus::Block, 500);
    if (reply.type() == QDBusMessage::ReplyMessage && !reply.arguments().isEmpty()) {
        const QString text = reply.arguments().constFirst().toString();
        if (!text.trimmed().isEmpty()) {
            return text;
        }
    }
    return QString();
}

struct BrightnessSnapshot {
    QVariantList devices;
    QString error;
};

BrightnessSnapshot fetchBrightness()
{
    BrightnessSnapshot snap;
    QStringList errors;

    const QDir backlightDir(QStringLiteral("/sys/class/backlight"));
    const QStringList backlights = backlightDir.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QString &name : backlights) {
        QFile brightnessFile(backlightDir.filePath(name + QStringLiteral("/brightness")));
        QFile maxFile(backlightDir.filePath(name + QStringLiteral("/max_brightness")));
        if (!brightnessFile.open(QIODevice::ReadOnly) || !maxFile.open(QIODevice::ReadOnly)) {
            continue;
        }
        const int maxValue = maxFile.readAll().trimmed().toInt();
        const int current = brightnessFile.readAll().trimmed().toInt();
        if (maxValue <= 0) {
            continue;
        }
        QVariantMap device;
        device.insert(QStringLiteral("id"), QStringLiteral("internal:") + name);
        device.insert(QStringLiteral("label"), QStringLiteral("Internal display"));
        device.insert(QStringLiteral("kind"), QStringLiteral("internal"));
        device.insert(QStringLiteral("value"), qRound(100.0 * current / maxValue));
        device.insert(QStringLiteral("max"), 100);
        device.insert(QStringLiteral("error"), QString());
        snap.devices.append(device);
    }

    if (QFileInfo::exists(QStringLiteral("/usr/bin/ddcutil"))) {
        const CmdResult detect = runCommand(QStringLiteral("ddcutil"),
                                            {QStringLiteral("detect"), QStringLiteral("--brief")}, 6000);
        if (detect.ok()) {
            static const QRegularExpression displayRe(QStringLiteral("^Display\\s+(\\d+)"));
            static const QRegularExpression connectorRe(QStringLiteral("DRM connector:\\s*(\\S+)"));
            struct DdcDisplay { int number; QString label; };
            QList<DdcDisplay> found;
            int currentNumber = -1;
            const QStringList lines = detect.out.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
            for (const QString &raw : lines) {
                const QString line = raw.trimmed();
                const QRegularExpressionMatch dm = displayRe.match(line);
                if (dm.hasMatch()) {
                    currentNumber = dm.captured(1).toInt();
                    found.append({currentNumber, QStringLiteral("External display %1").arg(currentNumber)});
                    continue;
                }
                const QRegularExpressionMatch cm = connectorRe.match(line);
                if (cm.hasMatch() && !found.isEmpty() && found.last().number == currentNumber) {
                    found.last().label = QStringLiteral("External display (%1)").arg(cm.captured(1));
                }
            }
            for (const DdcDisplay &display : found) {
                const CmdResult vcp = runCommand(
                    QStringLiteral("ddcutil"),
                    {QStringLiteral("getvcp"), QStringLiteral("10"), QStringLiteral("--brief"),
                     QStringLiteral("--display"), QString::number(display.number)},
                    3000);
                QVariantMap device;
                device.insert(QStringLiteral("id"), QStringLiteral("ddc:") + QString::number(display.number));
                device.insert(QStringLiteral("label"), display.label);
                device.insert(QStringLiteral("kind"), QStringLiteral("ddc"));
                device.insert(QStringLiteral("value"), 0);
                device.insert(QStringLiteral("max"), 100);
                device.insert(QStringLiteral("error"), QString());
                if (vcp.ok()) {
                    static const QRegularExpression vcpRe(QStringLiteral("VCP\\s+10\\s+C\\s+(\\d+)\\s+(\\d+)"));
                    const QRegularExpressionMatch vm = vcpRe.match(vcp.out);
                    if (vm.hasMatch()) {
                        const int value = vm.captured(1).toInt();
                        const int max = qMax(1, vm.captured(2).toInt());
                        device.insert(QStringLiteral("value"), qRound(100.0 * value / max));
                    } else {
                        device.insert(QStringLiteral("error"), QStringLiteral("Unsupported DDC/CI response"));
                    }
                } else {
                    device.insert(QStringLiteral("error"), vcp.err.trimmed().isEmpty()
                                      ? QStringLiteral("No DDC/CI permission")
                                      : vcp.err.trimmed());
                }
                snap.devices.append(device);
            }
        } else if (!detect.err.trimmed().isEmpty()) {
            errors << detect.err.trimmed();
        }
    }
    snap.error = errors.join(QStringLiteral("; "));
    return snap;
}

template <typename Snapshot, typename Apply>
void startRefresh(QObject *context, bool &refreshing, bool &pending,
                  Snapshot (*fetch)(), Apply apply)
{
    refreshing = true;
    auto *watcher = new QFutureWatcher<Snapshot>(context);
    QObject::connect(watcher, &QFutureWatcher<Snapshot>::finished, context,
                     [context, watcher, &refreshing, &pending, fetch, apply]() {
                         const Snapshot snap = watcher->result();
                         watcher->deleteLater();
                         refreshing = false;
                         apply(snap);
                         if (pending) {
                             pending = false;
                             startRefresh<Snapshot>(context, refreshing, pending, fetch, apply);
                         }
                     });
    watcher->setFuture(QtConcurrent::run(fetch));
}

} // namespace

SystemController::SystemController(QObject *parent)
    : QObject(parent)
{
    m_powerProfiles = {
        QStringLiteral("power-saver"),
        QStringLiteral("balanced"),
        QStringLiteral("performance"),
    };
    m_clipboardTimer.setInterval(1000);
    connect(&m_clipboardTimer, &QTimer::timeout, this, &SystemController::refreshClipboard);
    m_clipboardTimer.start();
}

void SystemController::refreshAll()
{
    refreshNetwork();
    refreshBluetooth();
    refreshPower();
    refreshFirewall();
    refreshClipboard();
}

void SystemController::setNetworkBusy(bool busy)
{
    if (m_networkBusy == busy) {
        return;
    }
    m_networkBusy = busy;
    emit networkBusyChanged();
}

void SystemController::setBluetoothError(const QString &error)
{
    if (m_bluetoothError == error) {
        return;
    }
    m_bluetoothError = error;
    emit bluetoothChanged();
}

void SystemController::refreshNetwork()
{
    if (m_networkRefreshing) {
        m_networkRefreshPending = true;
        return;
    }
    startRefresh<NetworkSnapshot>(
        this, m_networkRefreshing, m_networkRefreshPending, &fetchNetwork,
        [this](const NetworkSnapshot &snap) {
            const bool changed = m_wifiEnabled != snap.wifiEnabled || m_networkStatus != snap.status
                || m_wifiNetworks != snap.networks;
            m_wifiEnabled = snap.wifiEnabled;
            m_networkStatus = snap.status;
            m_wifiNetworks = snap.networks;
            m_activeWifiDevice = snap.activeWifiDevice;
            m_activeWifiConnection = snap.activeWifiConnection;
            if (changed) {
                emit networkChanged();
            }
        });
}

void SystemController::setWifiEnabled(bool enabled)
{
    setNetworkBusy(true);
    m_networkError.clear();
    emit networkChanged();
    runAsync(this, QStringLiteral("nmcli"),
             {QStringLiteral("radio"), QStringLiteral("wifi"),
              enabled ? QStringLiteral("on") : QStringLiteral("off")},
             {}, 10000, [this](const CmdResult &result) {
                 setNetworkBusy(false);
                 if (!result.ok()) {
                     m_networkError = result.err.trimmed().isEmpty()
                         ? QStringLiteral("Could not change Wi-Fi state")
                         : result.err.trimmed();
                 }
                 refreshNetwork();
                 emit networkChanged();
             });
}

void SystemController::connectWifi(const QString &ssid, const QString &password)
{
    if (ssid.trimmed().isEmpty()) {
        return;
    }
    setNetworkBusy(true);
    m_networkError.clear();
    emit networkChanged();
    // nmcli --ask reads the missing PSK from stdin; the password never appears
    // in the process arguments.
    QByteArray input;
    if (!password.isEmpty()) {
        input = password.toUtf8() + '\n';
    }
    runAsync(this, QStringLiteral("nmcli"),
             {QStringLiteral("--ask"), QStringLiteral("device"), QStringLiteral("wifi"),
              QStringLiteral("connect"), ssid},
             input, 45000, [this](const CmdResult &result) {
                 setNetworkBusy(false);
                 if (!result.ok()) {
                     const QString text = (result.err + QLatin1Char('\n') + result.out).trimmed();
                     m_networkError = text.isEmpty() ? QStringLiteral("Could not connect to the network") : text;
                 }
                 refreshNetwork();
                 emit networkChanged();
             });
}

void SystemController::disconnectWifi()
{
    if (m_activeWifiDevice.isEmpty()) {
        return;
    }
    setNetworkBusy(true);
    m_networkError.clear();
    emit networkChanged();
    const QString device = m_activeWifiDevice;
    runAsync(this, QStringLiteral("nmcli"),
             {QStringLiteral("device"), QStringLiteral("disconnect"), device},
             {}, 15000, [this](const CmdResult &result) {
                 setNetworkBusy(false);
                 if (!result.ok()) {
                     m_networkError = result.err.trimmed().isEmpty()
                         ? QStringLiteral("Could not disconnect")
                         : result.err.trimmed();
                 }
                 refreshNetwork();
                 emit networkChanged();
             });
}

void SystemController::refreshBluetooth()
{
    if (m_bluetoothRefreshing) {
        m_bluetoothRefreshPending = true;
        return;
    }
    startRefresh<BluetoothSnapshot>(
        this, m_bluetoothRefreshing, m_bluetoothRefreshPending, &fetchBluetooth,
        [this](const BluetoothSnapshot &snap) {
            const bool changed = m_bluetoothAvailable != snap.available
                || m_bluetoothPowered != snap.powered
                || m_bluetoothDiscovering != snap.discovering
                || m_bluetoothDevices != snap.devices;
            m_bluetoothAvailable = snap.available;
            m_bluetoothPowered = snap.powered;
            m_bluetoothDiscovering = snap.discovering;
            m_bluetoothDevices = snap.devices;
            if (changed) {
                emit bluetoothChanged();
            }
        });
}

void SystemController::setBluetoothPowered(bool powered)
{
    if (m_bluetoothBusy) {
        return;
    }
    m_bluetoothBusy = true;
    m_bluetoothError.clear();
    emit bluetoothChanged();
    runAsync(this, QStringLiteral("bluetoothctl"),
             {QStringLiteral("power"), powered ? QStringLiteral("on") : QStringLiteral("off")},
             {}, 10000, [this](const CmdResult &result) {
                 m_bluetoothBusy = false;
                 if (!result.ok()) {
                     m_bluetoothError = result.err.trimmed().isEmpty()
                         ? QStringLiteral("Could not change Bluetooth power")
                         : result.err.trimmed();
                 }
                 refreshBluetooth();
                 emit bluetoothChanged();
             });
}

void SystemController::startBluetoothScan()
{
    if (m_bluetoothBusy || !m_bluetoothAvailable) {
        return;
    }
    m_bluetoothBusy = true;
    m_bluetoothDiscovering = true;
    m_bluetoothError.clear();
    emit bluetoothChanged();
    runAsync(this, QStringLiteral("bluetoothctl"),
             {QStringLiteral("--timeout"), QStringLiteral("10"), QStringLiteral("scan"), QStringLiteral("on")},
             {}, 15000, [this](const CmdResult &result) {
                 m_bluetoothBusy = false;
                 m_bluetoothDiscovering = false;
                 if (!result.ok() && result.exitCode != 0 && !result.err.trimmed().isEmpty()) {
                     m_bluetoothError = result.err.trimmed();
                 }
                 refreshBluetooth();
                 emit bluetoothChanged();
             });
    auto *poll = new QTimer(this);
    poll->setInterval(2500);
    connect(poll, &QTimer::timeout, this, [this, poll]() {
        if (!m_bluetoothBusy) {
            poll->stop();
            poll->deleteLater();
            return;
        }
        refreshBluetooth();
    });
    poll->start();
}

void SystemController::connectBluetooth(const QString &address)
{
    if (m_bluetoothBusy || address.isEmpty()) {
        return;
    }
    m_bluetoothBusy = true;
    m_bluetoothError.clear();
    emit bluetoothChanged();
    runAsync(this, QStringLiteral("bluetoothctl"),
             {QStringLiteral("connect"), address}, {}, 30000,
             [this](const CmdResult &result) {
                 m_bluetoothBusy = false;
                 if (!result.ok()) {
                     m_bluetoothError = result.err.trimmed().isEmpty()
                         ? QStringLiteral("Could not connect the Bluetooth device")
                         : result.err.trimmed();
                 }
                 refreshBluetooth();
                 emit bluetoothChanged();
             });
}

void SystemController::disconnectBluetooth(const QString &address)
{
    if (m_bluetoothBusy || address.isEmpty()) {
        return;
    }
    m_bluetoothBusy = true;
    m_bluetoothError.clear();
    emit bluetoothChanged();
    runAsync(this, QStringLiteral("bluetoothctl"),
             {QStringLiteral("disconnect"), address}, {}, 15000,
             [this](const CmdResult &result) {
                 m_bluetoothBusy = false;
                 if (!result.ok()) {
                     m_bluetoothError = result.err.trimmed().isEmpty()
                         ? QStringLiteral("Could not disconnect the Bluetooth device")
                         : result.err.trimmed();
                 }
                 refreshBluetooth();
                 emit bluetoothChanged();
             });
}

void SystemController::pairBluetooth(const QString &address)
{
    if (m_bluetoothBusy || address.isEmpty()) {
        return;
    }
    m_bluetoothBusy = true;
    m_bluetoothError.clear();
    emit bluetoothChanged();
    runAsync(this, QStringLiteral("bluetoothctl"),
             {QStringLiteral("--agent"), QStringLiteral("NoInputNoOutput"),
              QStringLiteral("--timeout"), QStringLiteral("25"), QStringLiteral("pair"), address},
             {}, 35000, [this, address](const CmdResult &result) {
                 if (!result.ok()) {
                     m_bluetoothBusy = false;
                     m_bluetoothError = (result.err + QLatin1Char('\n') + result.out).trimmed();
                     if (m_bluetoothError.isEmpty()) {
                         m_bluetoothError = QStringLiteral("Pairing failed");
                     }
                     refreshBluetooth();
                     emit bluetoothChanged();
                     return;
                 }
                 runAsync(this, QStringLiteral("bluetoothctl"),
                          {QStringLiteral("trust"), address}, {}, 8000,
                          [this, address](const CmdResult &) {
                              runAsync(this, QStringLiteral("bluetoothctl"),
                                       {QStringLiteral("connect"), address}, {}, 25000,
                                       [this](const CmdResult &connectResult) {
                                           m_bluetoothBusy = false;
                                           if (!connectResult.ok()) {
                                               const QString text = (connectResult.err + QLatin1Char('\n')
                                                   + connectResult.out).trimmed();
                                               m_bluetoothError = text.isEmpty()
                                                   ? QStringLiteral("Paired, but connection failed")
                                                   : text;
                                           }
                                           refreshBluetooth();
                                           emit bluetoothChanged();
                                       });
                          });
             });
}

void SystemController::refreshPower()
{
    if (m_powerRefreshing) {
        m_powerRefreshPending = true;
        return;
    }
    startRefresh<PowerSnapshot>(
        this, m_powerRefreshing, m_powerRefreshPending, &fetchPower,
        [this](const PowerSnapshot &snap) {
            if (m_powerProfile != snap.profile || m_powerProfiles != snap.profiles) {
                m_powerProfile = snap.profile;
                m_powerProfiles = snap.profiles;
                emit powerChanged();
            }
        });
}

void SystemController::setPowerProfile(const QString &profile)
{
    if (profile.isEmpty()) {
        return;
    }
    runAsync(this, QStringLiteral("powerprofilesctl"),
             {QStringLiteral("set"), profile}, {}, 8000, [this](const CmdResult &) {
                 refreshPower();
             });
}

void SystemController::refreshFirewall()
{
    if (m_firewallRefreshing) {
        m_firewallRefreshPending = true;
        return;
    }
    startRefresh<FirewallSnapshot>(
        this, m_firewallRefreshing, m_firewallRefreshPending, &fetchFirewall,
        [this](const FirewallSnapshot &snap) {
            if (m_firewallStatus != snap.status || m_firewallDetail != snap.detail) {
                m_firewallStatus = snap.status;
                m_firewallDetail = snap.detail;
                emit firewallChanged();
            }
        });
}

void SystemController::recordClipboard(const QString &text)
{
    if (text.isEmpty()) {
        return;
    }
    const QString previous = m_clipboardCurrent;
    m_clipboardCurrent = text;
    if (!m_clipboardHistory.isEmpty()
        && m_clipboardHistory.constFirst().toMap().value(QStringLiteral("text")).toString() == text) {
        return;
    }
    // Remove an older duplicate so the history stays a recency list.
    for (int i = m_clipboardHistory.size() - 1; i >= 0; --i) {
        if (m_clipboardHistory.at(i).toMap().value(QStringLiteral("text")).toString() == text) {
            m_clipboardHistory.removeAt(i);
        }
    }
    QVariantMap entry;
    entry.insert(QStringLiteral("text"), text);
    entry.insert(QStringLiteral("time"), QDateTime::currentMSecsSinceEpoch());
    m_clipboardHistory.prepend(entry);
    while (m_clipboardHistory.size() > 50) {
        m_clipboardHistory.removeLast();
    }
    Q_UNUSED(previous)
    emit clipboardChanged();
}

void SystemController::refreshClipboard()
{
    if (m_clipboardBusy) {
        return;
    }
    m_clipboardBusy = true;
    auto *watcher = new QFutureWatcher<QString>(this);
    connect(watcher, &QFutureWatcher<QString>::finished, this, [this, watcher]() {
        const QString text = watcher->result();
        watcher->deleteLater();
        m_clipboardBusy = false;
        if (!text.trimmed().isEmpty()) {
            recordClipboard(text);
        }
    });
    watcher->setFuture(QtConcurrent::run(&fetchClipboardText));
}

void SystemController::copyClipboard(const QString &text)
{
    if (text.isEmpty()) {
        return;
    }
    QProcess copy;
    copy.start(QStringLiteral("wl-copy"), {QStringLiteral("--type"), QStringLiteral("text/plain")});
    if (copy.waitForStarted(400)) {
        copy.write(text.toUtf8());
        copy.closeWriteChannel();
        if (copy.waitForFinished(1200)) {
            recordClipboard(text);
            return;
        }
    }
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.kde.klipper"), QStringLiteral("/klipper"),
        QStringLiteral("org.kde.klipper.klipper"), QStringLiteral("setClipboardContents"));
    msg << text;
    QDBusConnection::sessionBus().call(msg, QDBus::NoBlock);
    recordClipboard(text);
}

void SystemController::clearClipboardHistory()
{
    if (m_clipboardHistory.isEmpty()) {
        return;
    }
    m_clipboardHistory.clear();
    emit clipboardChanged();
}

void SystemController::refreshBrightness()
{
    if (m_brightnessRefreshing) {
        m_brightnessRefreshPending = true;
        return;
    }
    startRefresh<BrightnessSnapshot>(
        this, m_brightnessRefreshing, m_brightnessRefreshPending, &fetchBrightness,
        [this](const BrightnessSnapshot &snap) {
            const bool changed = m_brightnessDevices != snap.devices || m_brightnessError != snap.error;
            m_brightnessDevices = snap.devices;
            m_brightnessError = snap.error;
            if (changed) {
                emit brightnessChanged();
            }
        });
}

void SystemController::updateBrightnessDevice(const QString &id, int value)
{
    for (int i = 0; i < m_brightnessDevices.size(); ++i) {
        QVariantMap device = m_brightnessDevices.at(i).toMap();
        if (device.value(QStringLiteral("id")).toString() == id) {
            device.insert(QStringLiteral("value"), value);
            m_brightnessDevices[i] = device;
            emit brightnessChanged();
            return;
        }
    }
}

void SystemController::setBrightness(const QString &id, int value)
{
    value = qBound(0, value, 100);
    if (id.startsWith(QLatin1String("internal:"))) {
        const QString name = id.mid(9);
        QFile maxFile(QStringLiteral("/sys/class/backlight/%1/max_brightness").arg(name));
        if (!maxFile.open(QIODevice::ReadOnly)) {
            return;
        }
        const int maxValue = maxFile.readAll().trimmed().toInt();
        if (maxValue <= 0) {
            return;
        }
        const int raw = qRound(maxValue * value / 100.0);
        updateBrightnessDevice(id, value);
        auto applyInternal = [name, raw]() -> bool {
            bool applied = false;
            QDBusMessage getSession = QDBusMessage::createMethodCall(
                QStringLiteral("org.freedesktop.login1"), QStringLiteral("/org/freedesktop/login1"),
                QStringLiteral("org.freedesktop.login1.Manager"), QStringLiteral("GetSession"));
            getSession << QStringLiteral("auto");
            const QDBusMessage sessionReply = QDBusConnection::systemBus().call(getSession, QDBus::Block, 1000);
            if (sessionReply.type() == QDBusMessage::ReplyMessage && !sessionReply.arguments().isEmpty()) {
                QString sessionPath = sessionReply.arguments().constFirst().toString();
                if (sessionPath.isEmpty()) {
                    sessionPath = sessionReply.arguments().constFirst().value<QDBusObjectPath>().path();
                }
                if (!sessionPath.isEmpty()) {
                    QDBusMessage setBrightness = QDBusMessage::createMethodCall(
                        QStringLiteral("org.freedesktop.login1"), sessionPath,
                        QStringLiteral("org.freedesktop.login1.Session"), QStringLiteral("SetBrightness"));
                    setBrightness << QStringLiteral("backlight") << name << static_cast<uint>(raw);
                    const QDBusMessage reply = QDBusConnection::systemBus().call(setBrightness, QDBus::Block, 1000);
                    applied = reply.type() == QDBusMessage::ReplyMessage;
                }
            }
            if (!applied) {
                QFile file(QStringLiteral("/sys/class/backlight/%1/brightness").arg(name));
                if (file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
                    file.write(QByteArray::number(raw));
                    applied = true;
                }
            }
            return applied;
        };
        auto *watcher = new QFutureWatcher<bool>(this);
        connect(watcher, &QFutureWatcher<bool>::finished, this, [this, watcher]() {
            const bool applied = watcher->result();
            watcher->deleteLater();
            if (!applied) {
                m_brightnessError = QStringLiteral("Could not change the internal display brightness");
                emit brightnessChanged();
            }
        });
        watcher->setFuture(QtConcurrent::run(applyInternal));
        return;
    }
    if (id.startsWith(QLatin1String("ddc:"))) {
        const QString number = id.mid(4);
        updateBrightnessDevice(id, value);
        runAsync(this, QStringLiteral("ddcutil"),
                 {QStringLiteral("setvcp"), QStringLiteral("10"), QString::number(value),
                  QStringLiteral("--display"), number},
                 {}, 8000, [this](const CmdResult &result) {
                     if (!result.ok()) {
                         m_brightnessError = result.err.trimmed().isEmpty()
                             ? QStringLiteral("Could not set external monitor brightness")
                             : result.err.trimmed();
                         emit brightnessChanged();
                     }
                 });
    }
}
