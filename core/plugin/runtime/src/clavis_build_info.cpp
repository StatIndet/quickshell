#include "clavis_build_info.h"

#include "clavis_release.h"

#include <QDir>
#include <QFileInfo>
#include <dlfcn.h>

ClavisBuildInfo::ClavisBuildInfo(QObject *parent) : QObject(parent) {}

QString ClavisBuildInfo::release() const { return QStringLiteral(CLAVIS_RELEASE); }

QString ClavisBuildInfo::commit() const { return QStringLiteral(CLAVIS_COMMIT); }

QString ClavisBuildInfo::buildTime() const { return QStringLiteral(CLAVIS_BUILD_TIME); }

QString ClavisBuildInfo::gtkWindowControlsRenderer() const
{
    // The helper is installed beside this library, just as in the build tree.
    static const char libraryMarker = 0;
    Dl_info library{};
    if (!dladdr(&libraryMarker, &library))
        return {};
    const QFileInfo module(QString::fromLocal8Bit(library.dli_fname));
    return module.absoluteDir().filePath(QStringLiteral("clavis-gtk-window-controls"));
}
