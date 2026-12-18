#pragma once

#include <QObject>
#include <QSettings>

class IslandSettings : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool autoHide READ autoHide WRITE setAutoHide NOTIFY autoHideChanged)
    Q_PROPERTY(bool autoConnect READ autoConnect WRITE setAutoConnect NOTIFY autoConnectChanged)
    Q_PROPERTY(int calendarConsent READ calendarConsent WRITE setCalendarConsent NOTIFY calendarConsentChanged)
    Q_PROPERTY(QString profileId READ profileId WRITE setProfileId NOTIFY profileIdChanged)
    Q_PROPERTY(QString thunderbirdProfile READ thunderbirdProfile WRITE setThunderbirdProfile NOTIFY thunderbirdProfileChanged)

public:
    explicit IslandSettings(QObject *parent = nullptr);

    bool autoHide() const { return m_autoHide; }
    bool autoConnect() const { return m_autoConnect; }
    int calendarConsent() const { return m_calendarConsent; }
    QString profileId() const { return m_profileId; }
    QString thunderbirdProfile() const { return m_thunderbirdProfile; }

    void setAutoHide(bool value);
    void setAutoConnect(bool value);
    void setCalendarConsent(int value);
    void setProfileId(const QString &value);
    void setThunderbirdProfile(const QString &value);

signals:
    void autoHideChanged();
    void autoConnectChanged();
    void calendarConsentChanged();
    void profileIdChanged();
    void thunderbirdProfileChanged();

private:
    QSettings m_settings;
    bool m_autoHide = false;
    bool m_autoConnect = true;
    int m_calendarConsent = -1; // -1 undecided, 0 denied, 1 granted
    QString m_profileId;
    QString m_thunderbirdProfile;
};
