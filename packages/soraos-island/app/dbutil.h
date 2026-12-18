#pragma once

#include <QtCore/QMetaType>
#include <QtCore/QString>
#include <QtCore/QStringList>
#include <QtCore/QVariant>
#include <QtCore/QVariantList>
#include <QtCore/QVariantMap>
#include <QtDBus/QDBusArgument>
#include <QtDBus/QDBusObjectPath>
#include <QtDBus/QDBusVariant>

namespace DbUtil {

inline QVariant unwrap(const QVariant &value)
{
    if (value.userType() == qMetaTypeId<QDBusVariant>()) {
        return unwrap(value.value<QDBusVariant>().variant());
    }
    if (value.userType() == qMetaTypeId<QDBusObjectPath>()) {
        return value.value<QDBusObjectPath>().path();
    }
    return value;
}

inline QStringList toStringList(const QVariant &value)
{
    const QVariant v = unwrap(value);
    if (v.canConvert<QStringList>()) {
        const QStringList list = v.toStringList();
        if (!list.isEmpty() || v.userType() == QMetaType::QStringList) {
            return list;
        }
    }
    if (v.canConvert<QString>()) {
        return {v.toString()};
    }
    if (v.userType() == qMetaTypeId<QDBusArgument>()) {
        const QDBusArgument &arg = v.value<QDBusArgument>();
        QStringList out;
        arg.beginArray();
        while (!arg.atEnd()) {
            QString item;
            arg >> item;
            out << item;
        }
        arg.endArray();
        return out;
    }
    return {};
}

inline QVariantMap toMap(const QVariant &value)
{
    QVariantMap out;
    const QVariant v = unwrap(value);
    if (v.userType() == QMetaType::QVariantMap) {
        const QVariantMap map = v.toMap();
        for (auto it = map.cbegin(); it != map.cend(); ++it) {
            out.insert(it.key(), unwrap(it.value()));
        }
        return out;
    }
    if (v.userType() == qMetaTypeId<QDBusArgument>()) {
        const QDBusArgument &arg = v.value<QDBusArgument>();
        if (arg.currentSignature() == QLatin1String("a{sv}")
            || arg.currentSignature() == QLatin1String("a{ss}")
            || arg.currentSignature().startsWith(QLatin1String("a{"))) {
            arg.beginMap();
            while (!arg.atEnd()) {
                arg.beginMapEntry();
                QString key;
                arg >> key;
                QVariant mapValue;
                const QString sig = arg.currentSignature();
                if (sig == QLatin1String("v")) {
                    QDBusVariant dbusValue;
                    arg >> dbusValue;
                    mapValue = unwrap(dbusValue.variant());
                } else {
                    arg >> mapValue;
                    mapValue = unwrap(mapValue);
                }
                out.insert(key, mapValue);
                arg.endMapEntry();
            }
            arg.endMap();
            return out;
        }
        const QVariant asVariant = arg.asVariant();
        if (asVariant.userType() == QMetaType::QVariantMap) {
            const QVariantMap map = asVariant.toMap();
            for (auto it = map.cbegin(); it != map.cend(); ++it) {
                out.insert(it.key(), unwrap(it.value()));
            }
        }
    }
    return out;
}

} // namespace DbUtil
