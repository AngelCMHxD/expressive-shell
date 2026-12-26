#include "ImageProvider.h"

#include <QCoreApplication>
#include <QFileInfo>
#include <QHash>
#include <QIcon>
#include <QImageReader>
#include <QMutex>
#include <QMutexLocker>
#include <QThread>
#include <QUrl>

ExpressiveImageProvider::ExpressiveImageProvider(ShellBridge *bridge)
    : QQuickImageProvider(QQuickImageProvider::Image)
    , m_bridge(bridge)
{
}

static QImage loadFileScaled(const QString &path, const QSize &requestedSize)
{
    if (path.isEmpty() || !QFileInfo::exists(path)) {
        return {};
    }
    QImageReader reader(path);
    reader.setAutoTransform(true);
    if (requestedSize.isValid() && requestedSize.width() > 0 && requestedSize.height() > 0) {
        const QSize orig = reader.size();
        if (orig.isValid() && orig.width() > 0 && orig.height() > 0) {
            QSize scaled = orig.scaled(requestedSize, Qt::KeepAspectRatioByExpanding);
            reader.setScaledSize(scaled);
        } else {
            reader.setScaledSize(requestedSize);
        }
    }
    return reader.read();
}

// QIcon / QPixmap are only safe on the GUI thread. Qt Quick calls requestImage() from its
// QQuickPixmapReader worker thread, so theme icons are rasterized on the GUI thread (blocking
// hop) and memoized to keep subsequent lookups lock-cheap.
static QImage themeIconOnGuiThread(const QString &name, int target)
{
    static QMutex cacheMutex;
    static QHash<QString, QImage> cache;
    const QString key = name + QLatin1Char('@') + QString::number(target);
    {
        QMutexLocker lock(&cacheMutex);
        const auto it = cache.constFind(key);
        if (it != cache.constEnd()) {
            return it.value();
        }
    }

    QImage result;
    auto work = [&]() {
        const QIcon icon = QIcon::fromTheme(name);
        if (!icon.isNull()) {
            result = icon.pixmap(QSize(target, target)).toImage();
        }
    };
    QCoreApplication *app = QCoreApplication::instance();
    if (!app) {
        return {};
    }
    if (QThread::currentThread() == app->thread()) {
        work();
    } else {
        QMetaObject::invokeMethod(app, work, Qt::BlockingQueuedConnection);
    }

    // Only memoize found icons so newly installed app/theme icons appear without restarting expd.
    if (!result.isNull()) {
        QMutexLocker lock(&cacheMutex);
        cache.insert(key, result);
    }
    return result;
}

static QImage loadThemeOrFileIcon(const QString &iconSpec, const QSize &requestedSize)
{
    if (iconSpec.isEmpty()) {
        return {};
    }
    const int target = (requestedSize.isValid() && requestedSize.width() > 0)
        ? qMax(requestedSize.width(), requestedSize.height())
        : 48;

    if (iconSpec.startsWith(QLatin1Char('/')) && QFileInfo::exists(iconSpec)) {
        return loadFileScaled(iconSpec, QSize(target, target));
    }
    return themeIconOnGuiThread(iconSpec, target);
}

QImage ExpressiveImageProvider::requestImage(
    const QString &id,
    QSize *size,
    const QSize &requestedSize
)
{
    QImage img;
    const QString decoded = QUrl::fromPercentEncoding(id.toUtf8());

    if (decoded.startsWith(QLatin1String("tray/")) || decoded.startsWith(QLatin1String("notif/"))) {
        if (m_bridge && m_bridge->rawCore()) {
            EsImageOut out{};
            const QByteArray keyBytes = decoded.toUtf8();
            if (es_core_get_image(m_bridge->rawCore(), keyBytes.constData(), &out) == 0
                && out.rgba_ptr && out.width > 0 && out.height > 0)
            {
                QImage view(
                    out.rgba_ptr,
                    out.width,
                    out.height,
                    out.width * 4,
                    QImage::Format_RGBA8888
                );
                img = view.copy();
                es_free_bytes(out.rgba_ptr, out.rgba_len);
            }
        }
    } else if (decoded.startsWith(QLatin1String("app/"))) {
        const QString appId = decoded.mid(4);
        if (m_bridge) {
            const QString spec = m_bridge->resolveIcon(appId);
            if (!spec.isEmpty()) {
                img = loadThemeOrFileIcon(spec, requestedSize);
            }
            if (img.isNull()) {
                img = loadThemeOrFileIcon(appId, requestedSize);
            }
            if (img.isNull()) {
                img = loadThemeOrFileIcon(appId.toLower(), requestedSize);
            }
        }
    } else if (decoded.startsWith(QLatin1String("icon/"))) {
        img = loadThemeOrFileIcon(decoded.mid(5), requestedSize);
    } else if (decoded.startsWith(QLatin1String("file/"))) {
        img = loadFileScaled(decoded.mid(5), requestedSize);
    }

    // Return a 1x1 transparent sentinel instead of a null QImage so Qt Quick doesn't spam
    // "Failed to get image from provider" warnings for apps without installed icons.
    if (img.isNull()) {
        img = QImage(1, 1, QImage::Format_RGBA8888);
        img.fill(Qt::transparent);
    }

    if (size) {
        *size = img.size();
    }
    return img;
}
