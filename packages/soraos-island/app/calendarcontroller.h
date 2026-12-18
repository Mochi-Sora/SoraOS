#pragma once

#include <QObject>
#include <QProcess>
#include <QTimer>
#include <QVariantList>

#include "settings.h"

class CalendarController : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool consentGranted READ consentGranted NOTIFY consentChanged)
    Q_PROPERTY(int consent READ consent NOTIFY consentChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY stateChanged)
    Q_PROPERTY(bool found READ found NOTIFY dataChanged)
    Q_PROPERTY(QString profile READ profile NOTIFY dataChanged)
    Q_PROPERTY(QVariantList calendars READ calendars NOTIFY dataChanged)
    Q_PROPERTY(QVariantList events READ events NOTIFY dataChanged)
    Q_PROPERTY(QString error READ error NOTIFY dataChanged)
    Q_PROPERTY(int year READ year NOTIFY monthChanged)
    Q_PROPERTY(int month READ month NOTIFY monthChanged)

public:
    explicit CalendarController(IslandSettings *settings, QObject *parent = nullptr);

    bool consentGranted() const { return m_settings->calendarConsent() == 1; }
    int consent() const { return m_settings->calendarConsent(); }
    bool loading() const { return m_loading; }
    bool found() const { return m_found; }
    QString profile() const { return m_profile; }
    QVariantList calendars() const { return m_calendars; }
    QVariantList events() const { return m_events; }
    QString error() const { return m_error; }
    int year() const { return m_year; }
    int month() const { return m_month; }

public slots:
    void refresh();
    void requestMonth(int year, int month);
    void previousMonth();
    void nextMonth();
    void goToToday();
    void grantConsent();
    void denyConsent();

signals:
    void consentChanged();
    void stateChanged();
    void dataChanged();
    void monthChanged();

private:
    void runHelper();
    QString helperPath() const;

    IslandSettings *m_settings = nullptr;
    QProcess *m_process = nullptr;
    QTimer m_refreshTimer;
    bool m_loading = false;
    bool m_found = false;
    QString m_profile;
    QVariantList m_calendars;
    QVariantList m_events;
    QString m_error;
    int m_year = 0;
    int m_month = 0;
    bool m_pendingRefresh = false;
};
