#pragma once

#include <QObject>
#include <QTimer>
#include <QStringList>
#include <QVariantList>

class SystemController : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool wifiEnabled READ wifiEnabled NOTIFY networkChanged)
    Q_PROPERTY(QString networkStatus READ networkStatus NOTIFY networkChanged)
    Q_PROPERTY(QVariantList wifiNetworks READ wifiNetworks NOTIFY networkChanged)
    Q_PROPERTY(bool networkBusy READ networkBusy NOTIFY networkBusyChanged)
    Q_PROPERTY(QString networkError READ networkError NOTIFY networkChanged)

    Q_PROPERTY(bool bluetoothAvailable READ bluetoothAvailable NOTIFY bluetoothChanged)
    Q_PROPERTY(bool bluetoothPowered READ bluetoothPowered NOTIFY bluetoothChanged)
    Q_PROPERTY(bool bluetoothDiscovering READ bluetoothDiscovering NOTIFY bluetoothChanged)
    Q_PROPERTY(QVariantList bluetoothDevices READ bluetoothDevices NOTIFY bluetoothChanged)
    Q_PROPERTY(bool bluetoothBusy READ bluetoothBusy NOTIFY bluetoothChanged)
    Q_PROPERTY(QString bluetoothError READ bluetoothError NOTIFY bluetoothChanged)

    Q_PROPERTY(QString powerProfile READ powerProfile NOTIFY powerChanged)
    Q_PROPERTY(QStringList powerProfiles READ powerProfiles NOTIFY powerChanged)

    Q_PROPERTY(QString firewallStatus READ firewallStatus NOTIFY firewallChanged)
    Q_PROPERTY(QString firewallDetail READ firewallDetail NOTIFY firewallChanged)

    Q_PROPERTY(QString clipboardCurrent READ clipboardCurrent NOTIFY clipboardChanged)
    Q_PROPERTY(QVariantList clipboardHistory READ clipboardHistory NOTIFY clipboardChanged)

    Q_PROPERTY(QVariantList brightnessDevices READ brightnessDevices NOTIFY brightnessChanged)
    Q_PROPERTY(QString brightnessError READ brightnessError NOTIFY brightnessChanged)

public:
    explicit SystemController(QObject *parent = nullptr);

    bool wifiEnabled() const { return m_wifiEnabled; }
    QString networkStatus() const { return m_networkStatus; }
    QVariantList wifiNetworks() const { return m_wifiNetworks; }
    bool networkBusy() const { return m_networkBusy; }
    QString networkError() const { return m_networkError; }

    bool bluetoothAvailable() const { return m_bluetoothAvailable; }
    bool bluetoothPowered() const { return m_bluetoothPowered; }
    bool bluetoothDiscovering() const { return m_bluetoothDiscovering; }
    QVariantList bluetoothDevices() const { return m_bluetoothDevices; }
    bool bluetoothBusy() const { return m_bluetoothBusy; }
    QString bluetoothError() const { return m_bluetoothError; }

    QString powerProfile() const { return m_powerProfile; }
    QStringList powerProfiles() const { return m_powerProfiles; }

    QString firewallStatus() const { return m_firewallStatus; }
    QString firewallDetail() const { return m_firewallDetail; }

    QString clipboardCurrent() const { return m_clipboardCurrent; }
    QVariantList clipboardHistory() const { return m_clipboardHistory; }

    QVariantList brightnessDevices() const { return m_brightnessDevices; }
    QString brightnessError() const { return m_brightnessError; }

public slots:
    void refreshAll();
    void refreshNetwork();
    void refreshBluetooth();
    void refreshPower();
    void refreshFirewall();
    void refreshClipboard();
    void refreshBrightness();

    void setWifiEnabled(bool enabled);
    void connectWifi(const QString &ssid, const QString &password);
    void disconnectWifi();

    void setBluetoothPowered(bool powered);
    void startBluetoothScan();
    void connectBluetooth(const QString &address);
    void disconnectBluetooth(const QString &address);
    void pairBluetooth(const QString &address);

    void setPowerProfile(const QString &profile);

    void copyClipboard(const QString &text);
    void clearClipboardHistory();

    void setBrightness(const QString &id, int value);

signals:
    void networkChanged();
    void networkBusyChanged();
    void bluetoothChanged();
    void powerChanged();
    void firewallChanged();
    void clipboardChanged();
    void brightnessChanged();

private:
    void setNetworkBusy(bool busy);
    void setBluetoothError(const QString &error);
    void recordClipboard(const QString &text);
    void updateBrightnessDevice(const QString &id, int value);

    bool m_wifiEnabled = false;
    QString m_networkStatus;
    QVariantList m_wifiNetworks;
    bool m_networkBusy = false;
    QString m_networkError;
    QString m_activeWifiDevice;
    QString m_activeWifiConnection;
    bool m_networkRefreshing = false;
    bool m_networkRefreshPending = false;

    bool m_bluetoothAvailable = false;
    bool m_bluetoothPowered = false;
    bool m_bluetoothDiscovering = false;
    QVariantList m_bluetoothDevices;
    bool m_bluetoothBusy = false;
    QString m_bluetoothError;
    bool m_bluetoothRefreshing = false;
    bool m_bluetoothRefreshPending = false;

    QString m_powerProfile;
    QStringList m_powerProfiles;
    bool m_powerRefreshing = false;
    bool m_powerRefreshPending = false;

    QString m_firewallStatus = QStringLiteral("unknown");
    QString m_firewallDetail;
    bool m_firewallRefreshing = false;
    bool m_firewallRefreshPending = false;

    QString m_clipboardCurrent;
    QVariantList m_clipboardHistory;
    bool m_clipboardBusy = false;
    QTimer m_clipboardTimer;

    QVariantList m_brightnessDevices;
    QString m_brightnessError;
    bool m_brightnessRefreshing = false;
    bool m_brightnessRefreshPending = false;
};
