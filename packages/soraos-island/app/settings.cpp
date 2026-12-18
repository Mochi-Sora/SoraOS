#include "settings.h"

IslandSettings::IslandSettings(QObject *parent)
    : QObject(parent)
    , m_settings(QSettings::IniFormat, QSettings::UserScope, QStringLiteral("SoraOS"), QStringLiteral("island"))
{
    m_autoHide = m_settings.value(QStringLiteral("autoHide"), false).toBool();
    m_autoConnect = m_settings.value(QStringLiteral("autoConnect"), true).toBool();
    m_calendarConsent = m_settings.value(QStringLiteral("calendarConsent"), -1).toInt();
    m_profileId = m_settings.value(QStringLiteral("profileId")).toString();
    m_thunderbirdProfile = m_settings.value(QStringLiteral("thunderbirdProfile")).toString();
}

void IslandSettings::setAutoHide(bool value)
{
    if (m_autoHide == value) {
        return;
    }
    m_autoHide = value;
    m_settings.setValue(QStringLiteral("autoHide"), value);
    emit autoHideChanged();
}

void IslandSettings::setAutoConnect(bool value)
{
    if (m_autoConnect == value) {
        return;
    }
    m_autoConnect = value;
    m_settings.setValue(QStringLiteral("autoConnect"), value);
    emit autoConnectChanged();
}

void IslandSettings::setCalendarConsent(int value)
{
    if (m_calendarConsent == value) {
        return;
    }
    m_calendarConsent = value;
    m_settings.setValue(QStringLiteral("calendarConsent"), value);
    emit calendarConsentChanged();
}

void IslandSettings::setProfileId(const QString &value)
{
    if (m_profileId == value) {
        return;
    }
    m_profileId = value;
    m_settings.setValue(QStringLiteral("profileId"), value);
    emit profileIdChanged();
}

void IslandSettings::setThunderbirdProfile(const QString &value)
{
    if (m_thunderbirdProfile == value) {
        return;
    }
    m_thunderbirdProfile = value;
    m_settings.setValue(QStringLiteral("thunderbirdProfile"), value);
    emit thunderbirdProfileChanged();
}
