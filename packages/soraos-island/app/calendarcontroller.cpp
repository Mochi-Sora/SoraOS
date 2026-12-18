#include "calendarcontroller.h"
#include "settings.h"

#include <QCoreApplication>
#include <QDate>
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>

CalendarController::CalendarController(IslandSettings *settings, QObject *parent)
    : QObject(parent)
    , m_settings(settings)
{
    const QDate today = QDate::currentDate();
    m_year = today.year();
    m_month = today.month();

    connect(m_settings, &IslandSettings::calendarConsentChanged, this, [this]() {
        emit consentChanged();
        if (consentGranted()) {
            refresh();
        } else {
            m_events.clear();
            m_calendars.clear();
            m_error.clear();
            emit dataChanged();
        }
    });
    connect(m_settings, &IslandSettings::thunderbirdProfileChanged, this, [this]() {
        if (consentGranted()) {
            refresh();
        }
    });

    m_refreshTimer.setInterval(5 * 60 * 1000);
    connect(&m_refreshTimer, &QTimer::timeout, this, [this]() {
        if (consentGranted()) {
            refresh();
        }
    });
    m_refreshTimer.start();

    if (consentGranted()) {
        refresh();
    }
}

QString CalendarController::helperPath() const
{
    const QString override = qEnvironmentVariable("SORAOS_THUNDERBIRD_HELPER");
    if (!override.isEmpty() && QFileInfo::exists(override)) {
        return override;
    }
    const QString installed = QStringLiteral("/usr/lib/soraos/island/thunderbird-calendar");
    if (QFileInfo::exists(installed)) {
        return installed;
    }
    const QString local = QCoreApplication::applicationDirPath() + QStringLiteral("/../lib/soraos/island/thunderbird-calendar");
    if (QFileInfo::exists(local)) {
        return local;
    }
    return installed;
}

void CalendarController::grantConsent()
{
    m_settings->setCalendarConsent(1);
}

void CalendarController::denyConsent()
{
    m_settings->setCalendarConsent(0);
}

void CalendarController::requestMonth(int year, int month)
{
    year = qBound(1970, year, 2200);
    month = qBound(1, month, 12);
    if (m_year == year && m_month == month) {
        return;
    }
    m_year = year;
    m_month = month;
    emit monthChanged();
    if (consentGranted()) {
        refresh();
    }
}

void CalendarController::previousMonth()
{
    int year = m_year;
    int month = m_month - 1;
    if (month < 1) {
        month = 12;
        --year;
    }
    requestMonth(year, month);
}

void CalendarController::nextMonth()
{
    int year = m_year;
    int month = m_month + 1;
    if (month > 12) {
        month = 1;
        ++year;
    }
    requestMonth(year, month);
}

void CalendarController::goToToday()
{
    const QDate today = QDate::currentDate();
    requestMonth(today.year(), today.month());
}

void CalendarController::refresh()
{
    if (!consentGranted()) {
        return;
    }
    if (m_loading) {
        m_pendingRefresh = true;
        return;
    }
    runHelper();
}

void CalendarController::runHelper()
{
    if (m_process) {
        m_process->deleteLater();
        m_process = nullptr;
    }
    m_loading = true;
    m_error.clear();
    emit stateChanged();

    m_process = new QProcess(this);
    QStringList args;
    args << QStringLiteral("--year") << QString::number(m_year)
         << QStringLiteral("--month") << QString::number(m_month);
    const QString selectedProfile = m_settings->thunderbirdProfile();
    if (!selectedProfile.isEmpty()) {
        args << QStringLiteral("--profile") << selectedProfile;
    }
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    const QString helper = helperPath();
    m_process->setProcessEnvironment(env);
    connect(m_process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this](int exitCode, QProcess::ExitStatus status) {
                Q_UNUSED(exitCode)
                Q_UNUSED(status)
                QProcess *process = m_process;
                m_process = nullptr;
                const QByteArray out = process ? process->readAllStandardOutput() : QByteArray();
                const QByteArray err = process ? process->readAllStandardError() : QByteArray();
                if (process) {
                    process->deleteLater();
                }
                m_loading = false;

                QJsonParseError parseError{};
                const QJsonDocument doc = QJsonDocument::fromJson(out, &parseError);
                if (parseError.error != QJsonParseError::NoError || !doc.isObject()) {
                    m_error = QStringLiteral("Calendar helper failed: %1")
                                  .arg(QString::fromLocal8Bit(err).trimmed().isEmpty()
                                           ? parseError.errorString()
                                           : QString::fromLocal8Bit(err).trimmed());
                    m_found = false;
                    m_events.clear();
                    m_calendars.clear();
                } else {
                    const QJsonObject obj = doc.object();
                    const bool ok = obj.value(QStringLiteral("ok")).toBool();
                    m_found = obj.value(QStringLiteral("found")).toBool();
                    m_profile = obj.value(QStringLiteral("profile")).toString();
                    m_calendars = obj.value(QStringLiteral("calendars")).toArray().toVariantList();
                    m_events = obj.value(QStringLiteral("events")).toArray().toVariantList();
                    const QJsonArray errors = obj.value(QStringLiteral("errors")).toArray();
                    QStringList messages;
                    for (const QJsonValue &value : errors) {
                        const QString message = value.toString();
                        if (!message.isEmpty()) {
                            messages << message;
                        }
                    }
                    if (!ok) {
                        m_error = obj.value(QStringLiteral("error")).toString(QStringLiteral("Calendar helper failed"));
                    } else if (!messages.isEmpty() && m_events.isEmpty()) {
                        m_error = messages.join(QStringLiteral("; "));
                    } else if (!messages.isEmpty()) {
                        m_error = messages.join(QStringLiteral("; "));
                    }
                }
                emit stateChanged();
                emit dataChanged();
                if (m_pendingRefresh) {
                    m_pendingRefresh = false;
                    refresh();
                }
            });
    connect(m_process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            if (m_process) {
                m_process->deleteLater();
                m_process = nullptr;
            }
            m_loading = false;
            m_error = QStringLiteral("Could not run Thunderbird calendar helper");
            emit stateChanged();
            emit dataChanged();
        }
    });
    m_process->start(helper, args);
}
