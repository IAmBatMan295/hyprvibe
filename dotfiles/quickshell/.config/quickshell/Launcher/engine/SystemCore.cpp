#include "SystemCore.hpp"

#include <QBuffer>
#include <QDir>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QFile>
#include <QFileInfo>
#include <QFontDatabase>
#include <QIcon>
#include <QImage>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPixmapCache>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QtEndian>
#include <algorithm>
#include <arpa/inet.h>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <fcntl.h>
#include <malloc.h>
#include <netinet/in.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>

namespace {

QStringList resolveIconSearchDirs() {
  const QString homeDir = QDir::homePath();
  QStringList dirs;
  auto appendDir = [&dirs](const QString& p) {
    const QString cleaned = p.trimmed();
    if (!cleaned.isEmpty() && !dirs.contains(cleaned)) dirs.append(cleaned);
  };

  const QString envDirs = qEnvironmentVariable("HYPRVIBE_ICON_DIRS").trimmed();
  if (!envDirs.isEmpty()) {
    for (const QString& part : envDirs.split(QLatin1Char(':'), Qt::SkipEmptyParts)) {
      appendDir(part);
    }
    return dirs;
  }

  QString dataHome = qEnvironmentVariable("XDG_DATA_HOME").trimmed();
  if (dataHome.isEmpty()) dataHome = homeDir + QStringLiteral("/.local/share");
  appendDir(dataHome + QStringLiteral("/icons"));
  appendDir(homeDir + QStringLiteral("/.icons"));

  QString xdgDataDirs = qEnvironmentVariable("XDG_DATA_DIRS").trimmed();
  if (xdgDataDirs.isEmpty()) xdgDataDirs = QStringLiteral("/usr/local/share:/usr/share");
  for (const QString& part : xdgDataDirs.split(QLatin1Char(':'), Qt::SkipEmptyParts)) {
    appendDir(part + QStringLiteral("/icons"));
  }
  appendDir(QStringLiteral("/usr/share/icons"));
  return dirs;
}

bool hasIconPackInstalled(const QString& packName, const QStringList& iconDirs) {
  if (packName.isEmpty()) return false;
  for (const QString& dir : iconDirs) {
    if (QFileInfo::exists(dir + QLatin1Char('/') + packName + QStringLiteral("/index.theme"))) {
      return true;
    }
  }
  return false;
}

struct ParsedIconIndex {
  bool seenHeader = false;
  bool hidden = false;
  QStringList inherits;
  QStringList orderedSubdirs;
};

ParsedIconIndex parseIconIndexFile(const QString& packDir) {
  ParsedIconIndex res;
  QFile idxFile(packDir + QStringLiteral("/index.theme"));
  if (!idxFile.open(QIODevice::ReadOnly)) return res;
  const QString idxText = QString::fromUtf8(idxFile.readAll());

  struct SubdirMeta {
    QString rel;
    int score = 9999;
  };
  QHash<QString, SubdirMeta> secMeta;
  QString currentSec;
  bool inHeader = false;
  QStringList rawDirs;

  auto flushScore = [&](const QString& sec, int size, const QString& ctx, const QString& type) {
    if (sec.isEmpty()) return;
    const QString low = sec.toLower();
    const QString ctxLow = ctx.toLower();
    if (ctxLow == QStringLiteral("cursors") || low.startsWith(QStringLiteral("cursors"))) return;
    if (ctxLow == QStringLiteral("animations") || ctxLow == QStringLiteral("emotes") ||
        ctxLow == QStringLiteral("stock") || ctxLow == QStringLiteral("international") ||
        low.contains(QStringLiteral("/stock")) || low.contains(QStringLiteral("/animations"))) {
      return;
    }
    int score = 0;
    if (low.contains(QStringLiteral("symbolic"))) score += 5000;
    if (ctxLow == QStringLiteral("places") || ctxLow == QStringLiteral("applications") ||
        ctxLow == QStringLiteral("apps") || ctxLow == QStringLiteral("filesystems") ||
        low.contains(QStringLiteral("places")) || low.contains(QStringLiteral("apps"))) {
      score += 0;
    } else if (ctxLow == QStringLiteral("devices") || ctxLow == QStringLiteral("categories") ||
               ctxLow == QStringLiteral("mimetypes")) {
      score += 20;
    } else {
      score += 60;
    }
    if (low.contains(QStringLiteral("scalable")) ||
        (type.compare(QStringLiteral("Scalable"), Qt::CaseInsensitive) == 0 && size == 0)) {
      score += 4;
    } else if (size > 0) {
      score += std::abs(size - 48) + 8;
    } else {
      score += 80;
    }
    secMeta[sec] = {sec, score};
  };

  QString curSecName;
  int curSize = 0;
  QString curCtx;
  QString curType;

  const QStringList lines = idxText.split(QLatin1Char('\n'));
  for (const QString& rawLine : lines) {
    const QString line = rawLine.trimmed();
    if (line.isEmpty() || line.startsWith(QLatin1Char('#')) || line.startsWith(QLatin1Char(';'))) continue;
    if (line.startsWith(QLatin1Char('[')) && line.endsWith(QLatin1Char(']'))) {
      flushScore(curSecName, curSize, curCtx, curType);
      const QString sec = line.mid(1, line.length() - 2).trimmed();
      inHeader = (sec.compare(QStringLiteral("Icon Theme"), Qt::CaseInsensitive) == 0);
      if (inHeader) {
        res.seenHeader = true;
        curSecName.clear();
      } else {
        curSecName = sec;
        curSize = 0;
        curCtx.clear();
        curType.clear();
      }
      continue;
    }
    const int eq = line.indexOf(QLatin1Char('='));
    if (eq <= 0) continue;
    const QString k = line.left(eq).trimmed().toLower();
    const QString v = line.mid(eq + 1).trimmed();
    if (inHeader) {
      if (k == QStringLiteral("hidden")) {
        res.hidden = (v.compare(QStringLiteral("true"), Qt::CaseInsensitive) == 0);
      } else if (k == QStringLiteral("inherits")) {
        for (const QString& inh : v.split(QLatin1Char(','), Qt::SkipEmptyParts)) {
          const QString cleaned = inh.trimmed();
          if (!cleaned.isEmpty()) res.inherits.append(cleaned);
        }
      } else if (k == QStringLiteral("directories")) {
        rawDirs = v.split(QLatin1Char(','), Qt::SkipEmptyParts);
      }
    } else if (!curSecName.isEmpty()) {
      if (k == QStringLiteral("size")) curSize = v.toInt();
      else if (k == QStringLiteral("context")) curCtx = v;
      else if (k == QStringLiteral("type")) curType = v;
    }
  }
  flushScore(curSecName, curSize, curCtx, curType);

  QList<SubdirMeta> metas;
  if (!secMeta.isEmpty()) {
    metas = secMeta.values();
  } else {
    for (const QString& d : rawDirs) {
      const QString t = d.trimmed();
      if (!t.isEmpty()) {
        int s = t.contains(QStringLiteral("scalable"), Qt::CaseInsensitive) ? 4 : 30;
        if (t.contains(QStringLiteral("symbolic"), Qt::CaseInsensitive)) s += 5000;
        metas.append({t, s});
      }
    }
  }
  std::sort(metas.begin(), metas.end(), [](const SubdirMeta& a, const SubdirMeta& b) {
    if (a.score != b.score) return a.score < b.score;
    return a.rel < b.rel;
  });
  for (const SubdirMeta& m : metas) res.orderedSubdirs.append(m.rel);
  return res;
}

bool isSelectableIconPack(const QString& packDir, const QString& dirName) {
  static const QSet<QString> kInternalNoise = {
    QStringLiteral("hicolor"),
    QStringLiteral("locolor"),
    QStringLiteral("default"),
    QStringLiteral("adwaitalegacy"),
    QStringLiteral("highcontrast"),
  };
  const QString lowName = dirName.toLower();
  if (dirName.isEmpty() || kInternalNoise.contains(lowName)) return false;
  if (lowName.endsWith(QLatin1String("-darkpanel")) || lowName.endsWith(QLatin1String("_cursors"))) return false;

  const ParsedIconIndex parsed = parseIconIndexFile(packDir);
  if (!parsed.seenHeader) return false;
  // Stock Adwaita ships with Hidden=true upstream; allow Adwaita while hiding non-default hidden scaffolding.
  if (parsed.hidden && dirName != QStringLiteral("Adwaita")) return false;

  static const QRegularExpression kIconDirRe(
    QStringLiteral("^(actions|apps|animations|applets|categories|devices|emblems|emotes|filesystems|intl|mimetypes|places|preferences|status|stock|scalable|symbolic|\\d+x\\d+(@\\d+x?)?)$"),
    QRegularExpression::CaseInsensitiveOption);

  bool hasRealIconSubdir = false;
  bool hasCursorSubdir = false;
  bool hasAppsOrPlaces = false;
  const QStringList subdirs = QDir(packDir).entryList(QDir::Dirs | QDir::NoDotAndDotDot);
  for (const QString& sub : subdirs) {
    const QString subLow = sub.toLower();
    if (subLow == QStringLiteral("cursors") || subLow == QStringLiteral("cursors_scalable")) {
      hasCursorSubdir = true;
      continue;
    }
    if (kIconDirRe.match(subLow).hasMatch()) {
      hasRealIconSubdir = true;
      if (subLow == QStringLiteral("apps") || subLow == QStringLiteral("places") ||
          QDir(packDir + QLatin1Char('/') + sub + QStringLiteral("/apps")).exists() ||
          QDir(packDir + QLatin1Char('/') + sub + QStringLiteral("/places")).exists()) {
        hasAppsOrPlaces = true;
      }
    }
  }

  if (!hasRealIconSubdir && !parsed.orderedSubdirs.isEmpty()) {
    for (const QString& rel : parsed.orderedSubdirs) {
      const QString top = rel.section(QLatin1Char('/'), 0, 0).toLower();
      if (kIconDirRe.match(top).hasMatch()) {
        hasRealIconSubdir = true;
        break;
      }
    }
  }

  if (!hasRealIconSubdir) return false;
  if (hasCursorSubdir && lowName.contains(QStringLiteral("cursor")) && !hasAppsOrPlaces) return false;
  return true;
}

QString quickResolveFolderIcon(const QString& packName, const QStringList& iconDirs) {
  static const QStringList kNames = {QStringLiteral("folder"), QStringLiteral("inode-directory"), QStringLiteral("folder-open")};
  static const QStringList kSubdirs = {
    QStringLiteral("scalable/places"), QStringLiteral("64x64/places"), QStringLiteral("48x48/places"),
    QStringLiteral("32x32/places"), QStringLiteral("places/scalable"), QStringLiteral("places/48"),
    QStringLiteral("places/64"), QStringLiteral("places/32"), QStringLiteral("scalable/apps"),
    QStringLiteral("64x64/apps"), QStringLiteral("48x48/apps"), QStringLiteral("places/24"),
    QStringLiteral("22x22/places"), QStringLiteral("16x16/places")
  };
  static const QStringList kExts = {QStringLiteral(".svg"), QStringLiteral(".png")};
  for (const QString& root : iconDirs) {
    const QString base = root + QLatin1Char('/') + packName;
    if (!QFileInfo::exists(base + QStringLiteral("/index.theme"))) continue;
    for (const QString& sub : kSubdirs) {
      const QString d = base + QLatin1Char('/') + sub;
      if (!QDir(d).exists()) continue;
      for (const QString& nm : kNames) {
        for (const QString& ext : kExts) {
          const QString cand = d + QLatin1Char('/') + nm + ext;
          if (QFileInfo::exists(cand)) return cand;
        }
      }
    }
  }
  return {};
}

bool readSmallFile(const QString& path, QByteArray& out) {
  const QByteArray nativePath = QFile::encodeName(path);
  const int fd = ::open(nativePath.constData(), O_RDONLY | O_CLOEXEC);
  if (fd < 0) return false;
  out.clear();
  char buf[4096];
  ssize_t n = 0;
  while ((n = ::read(fd, buf, sizeof(buf))) > 0) {
    out.append(buf, static_cast<qsizetype>(n));
    if (out.size() > 2 * 1024 * 1024) break;
  }
  ::close(fd);
  return !out.isEmpty();
}

bool readDoubleFile(const QString& path, double& out) {
  QByteArray raw;
  if (!readSmallFile(path, raw)) return false;
  bool ok = false;
  const double v = raw.trimmed().toDouble(&ok);
  if (!ok) return false;
  out = v;
  return true;
}

bool readInt64File(const QString& path, qint64& out) {
  QByteArray raw;
  if (!readSmallFile(path, raw)) return false;
  bool ok = false;
  const qint64 v = raw.trimmed().toLongLong(&ok);
  if (!ok) return false;
  out = v;
  return true;
}

QString entryIdOf(const QVariant& entry) {
  if (entry.typeId() == QMetaType::QString) return entry.toString();
  if (entry.typeId() == QMetaType::QVariantMap) {
    return entry.toMap().value(QStringLiteral("id")).toString();
  }
  return {};
}

QString formatTomlScalar(const QVariant& value) {
  if (value.typeId() == QMetaType::Bool) {
    return value.toBool() ? QStringLiteral("true") : QStringLiteral("false");
  }
  if (value.typeId() == QMetaType::Int || value.typeId() == QMetaType::LongLong ||
      value.typeId() == QMetaType::Double || value.typeId() == QMetaType::UInt) {
    const double d = value.toDouble();
    if (!std::isfinite(d)) return QStringLiteral("0");
    if (value.typeId() == QMetaType::Double && std::floor(d) != d) {
      return QString::number(d);
    }
    return QString::number(value.toDouble(), 'f', 0);
  }
  const QString s = value.toString().trimmed();
  if (s == QStringLiteral("true") || s == QStringLiteral("false")) return s;
  static const QRegularExpression numRe(QStringLiteral("^-?\\d+(?:\\.\\d+)?$"));
  if (numRe.match(s).hasMatch()) return s;
  QString escaped = s;
  escaped.replace(QLatin1Char('\\'), QStringLiteral("\\\\"));
  escaped.replace(QLatin1Char('"'), QStringLiteral("\\\""));
  escaped.replace(QLatin1Char('\n'), QStringLiteral("\\n"));
  escaped.replace(QLatin1Char('\r'), QStringLiteral("\\r"));
  escaped.replace(QLatin1Char('\t'), QStringLiteral("\\t"));
  return QLatin1Char('"') + escaped + QLatin1Char('"');
}

int clampHyprInt(const QVariantMap& s, const QVariantMap& def, const char* key, int lo, int hi) {
  bool ok = false;
  const QVariant val = s.contains(QLatin1String(key)) ? s.value(QLatin1String(key)) : def.value(QLatin1String(key));
  const int n = static_cast<int>(std::llround(val.toDouble(&ok)));
  const int fb = def.value(QLatin1String(key)).toInt();
  return ok ? std::clamp(n, lo, hi) : fb;
}

double clampHyprReal(const QVariantMap& s, const QVariantMap& def, const char* key, double lo, double hi) {
  bool ok = false;
  const QVariant val = s.contains(QLatin1String(key)) ? s.value(QLatin1String(key)) : def.value(QLatin1String(key));
  double n = val.toDouble(&ok);
  const double fb = def.value(QLatin1String(key)).toDouble();
  if (!ok || !std::isfinite(n)) return fb;
  n = std::clamp(n, lo, hi);
  return std::round(n * 100.0) / 100.0;
}

bool hyprBoolVal(const QVariantMap& s, const QVariantMap& def, const char* key) {
  if (!s.contains(QLatin1String(key))) return def.value(QLatin1String(key)).toBool();
  const QVariant val = s.value(QLatin1String(key));
  if (val.typeId() == QMetaType::QString) {
    const QString low = val.toString().trimmed().toLower();
    return low == QStringLiteral("true") || low == QStringLiteral("1") || low == QStringLiteral("yes");
  }
  return val.toBool();
}

QVariantMap normalizeHyprThemeMap(const QVariantMap& s, const QVariantMap& def) {
  QVariantMap out;
  out.insert(QStringLiteral("active_opacity"), clampHyprReal(s, def, "active_opacity", 0.2, 1.0));
  out.insert(QStringLiteral("inactive_opacity"), clampHyprReal(s, def, "inactive_opacity", 0.2, 1.0));
  out.insert(QStringLiteral("blur_enabled"), hyprBoolVal(s, def, "blur_enabled"));
  out.insert(QStringLiteral("blur_size"), clampHyprInt(s, def, "blur_size", 1, 20));
  out.insert(QStringLiteral("blur_passes"), clampHyprInt(s, def, "blur_passes", 1, 6));
  out.insert(QStringLiteral("shadow_enabled"), hyprBoolVal(s, def, "shadow_enabled"));
  return out;
}

QVariantMap normalizeHyprGlobalMap(const QVariantMap& s, const QVariantMap& def) {
  QVariantMap out;
  out.insert(QStringLiteral("animations_enabled"), hyprBoolVal(s, def, "animations_enabled"));
  out.insert(QStringLiteral("follow_mouse"), clampHyprInt(s, def, "follow_mouse", 0, 3));
  out.insert(QStringLiteral("natural_scroll"), hyprBoolVal(s, def, "natural_scroll"));
  out.insert(QStringLiteral("vrr"), clampHyprInt(s, def, "vrr", 0, 2));
  out.insert(QStringLiteral("gaps_in"), clampHyprInt(s, def, "gaps_in", 0, 48));
  out.insert(QStringLiteral("gaps_out"), clampHyprInt(s, def, "gaps_out", 0, 64));
  out.insert(QStringLiteral("border_size"), clampHyprInt(s, def, "border_size", 0, 12));
  out.insert(QStringLiteral("rounding"), clampHyprInt(s, def, "rounding", 0, 24));
  double monitorScale = def.value(QStringLiteral("monitor_scale")).toDouble();
  if (s.contains(QStringLiteral("monitor_scale"))) {
    bool ok = false;
    const double n = s.value(QStringLiteral("monitor_scale")).toDouble(&ok);
    if (ok && std::isfinite(n)) {
      monitorScale = (n <= 0.05) ? 0.0 : (std::round(std::clamp(n, 0.5, 3.0) * 100.0) / 100.0);
    }
  }
  out.insert(QStringLiteral("monitor_scale"), monitorScale);
  return out;
}

QVariantMap normalizeHyprMap(const QVariantMap& s, const QVariantMap& def) {
  QVariantMap out = normalizeHyprThemeMap(s, def);
  const QVariantMap glob = normalizeHyprGlobalMap(s, def);
  for (auto it = glob.constBegin(); it != glob.constEnd(); ++it) {
    out.insert(it.key(), it.value());
  }
  return out;
}

bool isGlobalShellKey(const QString& key) {
  return key == QStringLiteral("icons.base")
      || key == QStringLiteral("cursor.theme")
      || key == QStringLiteral("cursor.size")
      || key == QStringLiteral("ui.scale")
      || key == QStringLiteral("font.base-size")
      || key == QStringLiteral("spacing.scale")
      || key == QStringLiteral("effects.animations")
      || key == QStringLiteral("bar.size-horizontal")
      || key == QStringLiteral("bar.size-vertical")
      || key == QStringLiteral("bar.font-size")
      || key == QStringLiteral("bar.icon-font")
      || key == QStringLiteral("panels.padding")
      || key == QStringLiteral("panels.max-height")
      || key == QStringLiteral("launcher.anchor")
      || key == QStringLiteral("launcher.x-offset")
      || key == QStringLiteral("launcher.y-offset")
      || key == QStringLiteral("launcher.matching")
      || key == QStringLiteral("launcher.animation")
      || key == QStringLiteral("launcher.font-size")
      || key == QStringLiteral("launcher.border-width")
      || key == QStringLiteral("screensaver.speed-ms")
      || key == QStringLiteral("screensaver.max-length")
      || key == QStringLiteral("screensaver.dim-brightness");
}

bool isRemovedFontOverrideKey(const QString& key) {
  return key == QStringLiteral("bar.font-family")
      || key == QStringLiteral("font.bar-family")
      || key == QStringLiteral("panels.font-family")
      || key == QStringLiteral("popups.font-family")
      || key == QStringLiteral("font.panels-family")
      || key == QStringLiteral("launcher.font-family")
      || key == QStringLiteral("font.launcher-family");
}

void appendMonitorScaleLuaLines(QStringList& lines, double mScale) {
  if (mScale <= 0.0) return;
  const QString scaleLit = QString::number(mScale, 'f', 2);
  lines.append({
    QStringLiteral("do"),
    QStringLiteral("\tlocal orig_monitor = hl.monitor"),
    QStringLiteral("\tlocal home = os.getenv(\"HOME\") or \"\""),
    QStringLiteral("\tlocal mon_path = home .. \"/.config/hyprvibe/monitors.lua\""),
    QStringLiteral("\tlocal f = io.open(mon_path, \"r\")"),
    QStringLiteral("\tif not f then"),
    QStringLiteral("\t\tmon_path = home .. \"/.config/hypr/config/monitors.lua\""),
    QStringLiteral("\t\tf = io.open(mon_path, \"r\")"),
    QStringLiteral("\tend"),
    QStringLiteral("\tif f then"),
    QStringLiteral("\t\tf:close()"),
    QStringLiteral("\t\thl.monitor = function(opts)"),
    QStringLiteral("\t\t\tif type(opts) == \"table\" then"),
    QStringLiteral("\t\t\t\topts.scale = ") + scaleLit,
    QStringLiteral("\t\t\tend"),
    QStringLiteral("\t\t\treturn orig_monitor(opts)"),
    QStringLiteral("\t\tend"),
    QStringLiteral("\t\tpcall(dofile, mon_path)"),
    QStringLiteral("\t\thl.monitor = orig_monitor"),
    QStringLiteral("\telse"),
    QStringLiteral("\t\torig_monitor({ output = \"\", mode = \"preferred\", position = \"auto\", scale = ") + scaleLit + QStringLiteral(" })"),
    QStringLiteral("\tend"),
    QStringLiteral("end"),
  });
}

}  // namespace

SystemCore::SystemCore(QObject* parent) : QObject(parent), m_pulse(this), m_dbus(this) {
  // Keep Qt's global pixmap cache compact (2 MB instead of 10 MB default).
  QPixmapCache::setCacheLimit(2048);

  connect(&m_pulse, &PulseEngine::stateUpdated, this, [this]() { emit audioStateChanged(); });
  connect(&m_dbus, &DBusEngine::powerProfileUpdated, this, [this]() { emit powerProfileChanged(); });
  connect(&m_dbus, &DBusEngine::bluetoothPairPrompt, this, &SystemCore::bluetoothPairPrompt);
  connect(&m_dbus, &DBusEngine::bluetoothPairFinished, this, &SystemCore::bluetoothPairFinished);
  connect(&m_dbus, &DBusEngine::wifiBandUpdated, this,
          [this](const QString& current, const QString& selected, const QStringList& available) {
            m_wifiBandCurrent = current;
            m_wifiBandSelected = selected.isEmpty() ? QStringLiteral("auto") : selected;
            m_wifiBandAvailable = available;
            emit wifiBandUpdated();
          });
  connect(&m_dbus, &DBusEngine::wifiBandSetFinished, this, &SystemCore::wifiBandSetFinished);
  connect(&m_dbus, &DBusEngine::wifiEnterpriseFinished, this, &SystemCore::wifiEnterpriseFinished);

  syncIconTheme();
  m_pulse.start();
  m_dbus.start();
}

QString SystemCore::syncIconTheme(const QString& iconThemeName, const QString& stateDirPath) {
  const QString homeDir = QDir::homePath();
  const QStringList iconDirs = resolveIconSearchDirs();

  QStringList searchPaths = QIcon::themeSearchPaths();
  for (int i = iconDirs.size() - 1; i >= 0; --i) {
    if (!searchPaths.contains(iconDirs[i])) {
      searchPaths.prepend(iconDirs[i]);
    }
  }
  QIcon::setThemeSearchPaths(searchPaths);
  if (QIcon::fallbackThemeName() != QStringLiteral("Adwaita")) {
    QIcon::setFallbackThemeName(QStringLiteral("Adwaita"));
  }

  QString cfgHome = qEnvironmentVariable("XDG_CONFIG_HOME").trimmed();
  if (cfgHome.isEmpty()) cfgHome = homeDir + QStringLiteral("/.config");

  QString resolved = iconThemeName.trimmed();
  if (resolved.isEmpty()) {
    const QString globalShellRaw = readFileText(cfgHome + QStringLiteral("/hyprvibe/global-shell.toml"));
    if (!globalShellRaw.isEmpty()) {
      const QVariantMap gs = parseShellToml(globalShellRaw);
      const QString candidate = gs.value(QStringLiteral("icons.base")).toString().trimmed();
      if (!candidate.isEmpty() && hasIconPackInstalled(candidate, iconDirs)) {
        resolved = candidate;
      }
    }
  }

  if (resolved.isEmpty()) {
    QString stateDir = stateDirPath.trimmed();
    if (stateDir.isEmpty()) {
      QString stateHome = qEnvironmentVariable("XDG_STATE_HOME").trimmed();
      if (stateHome.isEmpty()) stateHome = homeDir + QStringLiteral("/.local/state");
      stateDir = stateHome + QStringLiteral("/hyprvibe/current");
    }
    const QString iconsFile = stateDir + QStringLiteral("/theme/icons.theme");
    const QString candidate = readFileText(iconsFile).trimmed();
    if (!candidate.isEmpty() && hasIconPackInstalled(candidate, iconDirs)) {
      resolved = candidate;
    }
  }

  if (resolved.isEmpty()) {
    const QString gtkIni = readFileText(cfgHome + QStringLiteral("/gtk-3.0/settings.ini"));
    static const QRegularExpression gtkIconRe(QStringLiteral("^gtk-icon-theme-name\\s*=\\s*([^\\r\\n]+)"),
                                              QRegularExpression::MultilineOption);
    const QRegularExpressionMatch m = gtkIconRe.match(gtkIni);
    if (m.hasMatch()) {
      const QString candidate = m.captured(1).trimmed();
      if (!candidate.isEmpty() && hasIconPackInstalled(candidate, iconDirs)) {
        resolved = candidate;
      }
    }
  }

  if (resolved.isEmpty()) {
    resolved = QStringLiteral("Adwaita");
  }

  if (QIcon::themeName() != resolved) {
    QIcon::setThemeName(resolved);
    m_iconThemeGeneration++;
    emit iconThemeChanged();
  }
  return resolved;
}

QStringList SystemCore::listInstalledIconPacks() const {
  const QStringList iconDirs = resolveIconSearchDirs();
  QSet<QString> seen;
  bool hasAdwaita = false;
  QStringList others;

  for (const QString& rootDir : iconDirs) {
    QDir dir(rootDir);
    if (!dir.exists()) continue;
    const QStringList entries = dir.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
    for (const QString& name : entries) {
      if (seen.contains(name)) continue;
      if (!isSelectableIconPack(rootDir + QLatin1Char('/') + name, name)) continue;
      seen.insert(name);
      if (name == QStringLiteral("Adwaita")) hasAdwaita = true;
      else others.append(name);
    }
  }

  std::sort(others.begin(), others.end(), [](const QString& a, const QString& b) {
    return a.compare(b, Qt::CaseInsensitive) < 0;
  });

  QStringList out;
  if (hasAdwaita) out.append(QStringLiteral("Adwaita"));
  out.append(others);
  return out;
}

QVariantList SystemCore::listIconPackPickerItems(const QString& currentPack) const {
  const QStringList packs = listInstalledIconPacks();
  const QStringList iconDirs = resolveIconSearchDirs();
  const QString cur = currentPack.trimmed();

  QString fallbackFolder;
  for (const QString& fb : {QStringLiteral("Adwaita"), QStringLiteral("breeze"), QStringLiteral("hicolor")}) {
    fallbackFolder = quickResolveFolderIcon(fb, iconDirs);
    if (!fallbackFolder.isEmpty()) break;
  }

  QVariantList out;
  for (const QString& pack : packs) {
    const bool isActive = (cur.isEmpty() ? pack == QStringLiteral("Adwaita") : pack == cur);
    QString folderPath = quickResolveFolderIcon(pack, iconDirs);
    QString inheritsSummary;
    for (const QString& root : iconDirs) {
      const QString pdir = root + QLatin1Char('/') + pack;
      if (!QFileInfo::exists(pdir + QStringLiteral("/index.theme"))) continue;
      const ParsedIconIndex idx = parseIconIndexFile(pdir);
      if (!idx.inherits.isEmpty()) {
        inheritsSummary = QStringLiteral("Inherits ") + idx.inherits.mid(0, 3).join(QStringLiteral(", "));
      }
      if (folderPath.isEmpty()) {
        for (const QString& inh : idx.inherits) {
          folderPath = quickResolveFolderIcon(inh, iconDirs);
          if (!folderPath.isEmpty()) break;
        }
      }
      break;
    }
    if (folderPath.isEmpty()) folderPath = fallbackFolder;
    const QString detail = inheritsSummary.isEmpty() ? QStringLiteral("Stock icon theme") : inheritsSummary;
    QVariantMap row;
    row.insert(QStringLiteral("label"), pack);
    row.insert(QStringLiteral("subtext"), isActive ? (QStringLiteral("Active · ") + detail) : detail);
    row.insert(QStringLiteral("icon"), folderPath);
    row.insert(QStringLiteral("actionValue"), pack);
    row.insert(QStringLiteral("isActive"), isActive);
    row.insert(QStringLiteral("keywords"), pack + QLatin1Char(' ') + inheritsSummary);
    out.append(row);
  }
  return out;
}

void SystemCore::clearIconPreviewCache() const {
  m_iconPreviewCache.clear();
  m_cursorPreviewCache.clear();
  m_themeSubdirsCache.clear();
  m_themeInheritsCache.clear();
  m_iconCacheDirsKey.clear();
}

void SystemCore::trimMemory() {
  clearIconPreviewCache();
  QPixmapCache::clear();

  using MallctlFn = int (*)(const char*, void*, size_t*, void*, size_t);
  static const MallctlFn jeMallctl = reinterpret_cast<MallctlFn>(::dlsym(RTLD_DEFAULT, "mallctl"));
  if (jeMallctl) {
    jeMallctl("arena.4096.purge", nullptr, nullptr, nullptr, 0);
  }
  ::malloc_trim(0);

#if !defined(__SANITIZE_ADDRESS__)
  // RADV (Vulkan) dynamically links libLLVM.so even though graphics shaders compile via ACO.
  // Static initializers during dlopen fault ~85 MB of libLLVM .text/.rodata hugepages into RSS
  // that are never executed again. Safely advise the kernel to drop strictly clean, read-only,
  // file-backed pages (Private_Dirty==0 && Shared_Dirty==0 && Anonymous==0, never GNU_RELRO).
  struct CleanVma {
    uintptr_t start = 0;
    uintptr_t end = 0;
  };
  std::vector<CleanVma> targets;

  if (FILE* f = std::fopen("/proc/self/smaps", "r")) {
    char line[1024];
    bool inCandidate = false;
    uintptr_t curStart = 0;
    uintptr_t curEnd = 0;
    long curRss = 0;
    long curPrivDirty = -1;
    long curSharedDirty = -1;
    long curAnon = -1;

    auto flush = [&]() {
      if (inCandidate && curEnd > curStart && curRss > 0 &&
          curPrivDirty == 0 && curSharedDirty == 0 && curAnon == 0) {
        targets.push_back({curStart, curEnd});
      }
      inCandidate = false;
      curStart = curEnd = 0;
      curRss = 0;
      curPrivDirty = curSharedDirty = curAnon = -1;
    };

    while (std::fgets(line, sizeof(line), f)) {
      unsigned long long s = 0, e = 0, off = 0, inode = 0;
      char perms[8] = {};
      char dev[16] = {};
      int pathPos = 0;
      if (std::sscanf(line, "%llx-%llx %7s %llx %15s %llu %n",
                      &s, &e, perms, &off, dev, &inode, &pathPos) >= 6) {
        flush();
        if (inode > 0 && (std::strcmp(perms, "r-xp") == 0 || std::strcmp(perms, "r--p") == 0)) {
          const char* path = line + pathPos;
          if (std::strstr(path, "libLLVM.so") != nullptr) {
            inCandidate = true;
            curStart = static_cast<uintptr_t>(s);
            curEnd = static_cast<uintptr_t>(e);
          }
        }
        continue;
      }
      if (!inCandidate) continue;
      long val = 0;
      if (std::sscanf(line, "Rss: %ld kB", &val) == 1) curRss = val;
      else if (std::sscanf(line, "Private_Dirty: %ld kB", &val) == 1) curPrivDirty = val;
      else if (std::sscanf(line, "Shared_Dirty: %ld kB", &val) == 1) curSharedDirty = val;
      else if (std::sscanf(line, "Anonymous: %ld kB", &val) == 1) curAnon = val;
    }
    flush();
    std::fclose(f);
  }

  for (const CleanVma& v : targets) {
    void* addr = reinterpret_cast<void*>(v.start);
    const size_t len = static_cast<size_t>(v.end - v.start);
    ::madvise(addr, len, MADV_NOHUGEPAGE);
    ::madvise(addr, len, MADV_DONTNEED);
  }
#endif
}

QVariantList SystemCore::resolveIconPackPreview(const QString& packName) const {
  const QString target = packName.trimmed().isEmpty() ? QStringLiteral("Adwaita") : packName.trimmed();
  const QStringList iconDirs = resolveIconSearchDirs();
  const QString dirsKey = iconDirs.join(QLatin1Char(':'));
  if (m_iconCacheDirsKey != dirsKey) {
    clearIconPreviewCache();
    m_iconCacheDirsKey = dirsKey;
  }
  if (m_iconPreviewCache.contains(target)) {
    return m_iconPreviewCache.value(target);
  }

  auto ensureThemeSubdirs = [&](const QString& tname) {
    if (m_themeSubdirsCache.contains(tname)) return;
    QStringList existingSubdirs;
    QStringList inherits;
    bool gotInherits = false;
    for (const QString& root : iconDirs) {
      const QString pdir = root + QLatin1Char('/') + tname;
      if (!QFileInfo::exists(pdir + QStringLiteral("/index.theme"))) continue;
      const ParsedIconIndex parsed = parseIconIndexFile(pdir);
      if (!gotInherits) {
        inherits = parsed.inherits;
        gotInherits = true;
      }
      for (const QString& rel : parsed.orderedSubdirs) {
        const QString absSub = pdir + QLatin1Char('/') + rel;
        const QByteArray nativeSub = QFile::encodeName(absSub);
        if (::access(nativeSub.constData(), F_OK) == 0) {
          existingSubdirs.append(absSub);
        }
      }
    }
    m_themeSubdirsCache.insert(tname, existingSubdirs);
    m_themeInheritsCache.insert(tname, inherits);
  };

  QStringList chain;
  QStringList queue = {target};
  QSet<QString> visited;
  while (!queue.isEmpty() && chain.size() < 12) {
    const QString cur = queue.takeFirst();
    if (cur.isEmpty() || visited.contains(cur)) continue;
    visited.insert(cur);
    ensureThemeSubdirs(cur);
    chain.append(cur);
    for (const QString& inh : m_themeInheritsCache.value(cur)) {
      if (!visited.contains(inh)) queue.append(inh);
    }
  }
  for (const QString& fb : {QStringLiteral("Adwaita"), QStringLiteral("hicolor")}) {
    if (!visited.contains(fb)) {
      visited.insert(fb);
      ensureThemeSubdirs(fb);
      chain.append(fb);
    }
  }

  struct PreviewSpec {
    const char* label;
    bool preferPlaces;
    const char* specific[5];
    const char* fallback[3];
  };
  static const PreviewSpec kSpecs[] = {
    {"Folders", true, {"folder", "inode-directory", nullptr, nullptr, nullptr}, {"folder-open", nullptr, nullptr}},
    {"Home", true, {"user-home", "folder-home", nullptr, nullptr, nullptr}, {"folder", nullptr, nullptr}},
    {"Files", false, {"system-file-manager", "org.xfce.thunar", "thunar", "nautilus", nullptr}, {"folder", nullptr, nullptr}},
    {"Terminal", false, {"utilities-terminal", "foot", "Alacritty", "org.gnome.Terminal", nullptr}, {"application-x-executable", nullptr, nullptr}},
    {"LibreWolf", false, {"librewolf", "io.gitlab.librewolf-community", "firefox", nullptr, nullptr}, {"web-browser", "internet-web-browser", nullptr}},
    {"Spotify", false, {"spotify", "spotify-client", "spotify-launcher", nullptr, nullptr}, {"multimedia-audio-player", "audio-x-generic", nullptr}},
    {"LocalSend", false, {"localsend", "org.localsend.localsend_app", nullptr, nullptr, nullptr}, {"preferences-system-network", "network-workgroup", nullptr}},
    {"Steam", false, {"steam", "steam-native", "steam_tray_mono", nullptr, nullptr}, {"applications-games", "input-gaming", nullptr}},
    {"Settings", false, {"preferences-system", "preferences-desktop", nullptr, nullptr, nullptr}, {"emblem-system", nullptr, nullptr}},
    {"Editor", false, {"accessories-text-editor", "nvim", "neovim", "org.gnome.TextEditor", nullptr}, {"text-x-generic", nullptr, nullptr}},
    {"Music", false, {"audio-headphones", "multimedia-audio-player", "rmpc", nullptr, nullptr}, {"audio-x-generic", nullptr, nullptr}},
    {"Trash", true, {"user-trash", "user-trash-full", nullptr, nullptr, nullptr}, {"edit-delete", nullptr, nullptr}},
  };

  auto probeInSubdir = [](const QString& sub, const QString& iconName) -> QString {
    const QString base = sub + QLatin1Char('/') + iconName;
    for (const QLatin1String ext : {QLatin1String(".svg"), QLatin1String(".png")}) {
      const QString cand = base + ext;
      const QByteArray native = QFile::encodeName(cand);
      if (::access(native.constData(), R_OK) == 0) return cand;
    }
    return {};
  };

  auto matchesBucket = [](const QString& sub, bool preferPlaces) -> bool {
    const bool isPlace = sub.contains(QStringLiteral("/places")) ||
                         sub.contains(QStringLiteral("/filesystems"));
    return preferPlaces ? isPlace : (sub.contains(QStringLiteral("/apps")) ||
                                     sub.contains(QStringLiteral("/categories")) ||
                                     sub.contains(QStringLiteral("/devices")));
  };

  auto findFirst = [&](const char* const* names, bool preferPlaces) -> QPair<QString, QString> {
    for (const QString& t : chain) {
      const QStringList& subs = m_themeSubdirsCache[t];
      // Check preferred category bucket first across all sizes, then remaining subdirs
      for (int pass = 0; pass < 2; ++pass) {
        for (const QString& sub : subs) {
          const bool inBucket = matchesBucket(sub, preferPlaces);
          if ((pass == 0 && !inBucket) || (pass == 1 && inBucket)) continue;
          for (int i = 0; names[i] != nullptr; ++i) {
            const QString hit = probeInSubdir(sub, QString::fromLatin1(names[i]));
            if (!hit.isEmpty()) return {hit, t};
          }
        }
      }
    }
    return {};
  };

  QVariantList out;
  for (const PreviewSpec& sp : kSpecs) {
    QPair<QString, QString> match = findFirst(sp.specific, sp.preferPlaces);
    if (match.first.isEmpty()) match = findFirst(sp.fallback, sp.preferPlaces);
    QVariantMap item;
    item.insert(QStringLiteral("label"), QString::fromLatin1(sp.label));
    item.insert(QStringLiteral("path"), match.first);
    item.insert(QStringLiteral("provider"), match.second);
    item.insert(QStringLiteral("fromPack"), match.second == target);
    out.append(item);
  }
  m_iconPreviewCache.insert(target, out);
  return out;
}

namespace {

static bool readLe32(const QByteArray& data, qsizetype offset, uint32_t& out) {
  if (offset < 0 || offset + 4 > data.size()) return false;
  uint32_t raw = 0;
  std::memcpy(&raw, data.constData() + offset, 4);
  out = qFromLittleEndian(raw);
  return true;
}

// Decodes an XCursor binary file (Xcur) at the nominal size closest to targetSize (default 32px)
// into a compact base64 PNG data URI for crisp QML Image rendering.
static QString decodeXCursorToPngDataUri(const QString& filePath, int targetSize = 32) {
  QFile f(filePath);
  if (!f.open(QIODevice::ReadOnly)) return {};
  // Cap read to 8 MB to avoid pathological huge animated cursor packs stalling UI
  const QByteArray data = f.read(8 * 1024 * 1024);
  if (data.size() < 16) return {};
  if (std::memcmp(data.constData(), "Xcur", 4) != 0) return {};

  uint32_t headerSize = 0;
  uint32_t ntoc = 0;
  if (!readLe32(data, 4, headerSize) || !readLe32(data, 12, ntoc)) return {};
  if (headerSize < 16 || ntoc == 0 || ntoc > 65536) return {};
  if (static_cast<qsizetype>(headerSize) + static_cast<qsizetype>(ntoc) * 12 > data.size()) return {};

  constexpr uint32_t kImageType = 0xfffd0002u;
  uint32_t bestPos = 0;
  int bestScore = 1 << 30;
  bool found = false;

  for (uint32_t i = 0; i < ntoc; ++i) {
    const qsizetype off = static_cast<qsizetype>(headerSize) + static_cast<qsizetype>(i) * 12;
    uint32_t type = 0, subtype = 0, pos = 0;
    if (!readLe32(data, off, type) || !readLe32(data, off + 4, subtype) || !readLe32(data, off + 8, pos)) {
      break;
    }
    if (type != kImageType) continue;
    const int diff = std::abs(static_cast<int>(subtype) - targetSize);
    const int penalty = (static_cast<int>(subtype) < 24) ? 1000 : 0;
    const int score = diff + penalty;
    if (!found || score < bestScore) {
      found = true;
      bestScore = score;
      bestPos = pos;
    }
  }
  if (!found) return {};

  const qsizetype pos = static_cast<qsizetype>(bestPos);
  uint32_t cHeader = 0, cType = 0, w = 0, h = 0;
  if (!readLe32(data, pos, cHeader) || !readLe32(data, pos + 4, cType)
      || !readLe32(data, pos + 16, w) || !readLe32(data, pos + 20, h)) {
    return {};
  }
  if (cHeader < 36 || cType != kImageType || w == 0 || h == 0 || w > 256 || h > 256) return {};

  const qsizetype pixelOffset = pos + static_cast<qsizetype>(cHeader);
  const qsizetype byteCount = static_cast<qsizetype>(w) * static_cast<qsizetype>(h) * 4;
  if (pixelOffset + byteCount > data.size()) return {};

  QImage img(static_cast<int>(w), static_cast<int>(h), QImage::Format_ARGB32_Premultiplied);
  const char* src = data.constData() + pixelOffset;
  for (uint32_t y = 0; y < h; ++y) {
    uint32_t* dstRow = reinterpret_cast<uint32_t*>(img.scanLine(static_cast<int>(y)));
    for (uint32_t x = 0; x < w; ++x) {
      uint32_t px = 0;
      std::memcpy(&px, src + (static_cast<qsizetype>(y) * w + x) * 4, 4);
      dstRow[x] = qFromLittleEndian(px);
    }
  }

  QByteArray pngBytes;
  QBuffer buf(&pngBytes);
  if (!buf.open(QIODevice::WriteOnly)) return {};
  if (!img.save(&buf, "PNG")) return {};
  return QStringLiteral("data:image/png;base64,") + QString::fromLatin1(pngBytes.toBase64());
}

static QString findCursorFileInTheme(const QString& themeDir, const char* const* names) {
  const QString curDir = themeDir + QStringLiteral("/cursors");
  for (int i = 0; names[i] != nullptr; ++i) {
    const QString cand = curDir + QLatin1Char('/') + QString::fromLatin1(names[i]);
    const QByteArray native = QFile::encodeName(cand);
    if (::access(native.constData(), R_OK) == 0) return cand;
  }
  return {};
}

static QString locateCursorThemeDir(const QString& themeName, const QStringList& iconDirs) {
  for (const QString& root : iconDirs) {
    const QString cand = root + QLatin1Char('/') + themeName;
    if (QFileInfo::exists(cand + QStringLiteral("/cursors"))
        || QFileInfo::exists(cand + QStringLiteral("/hyprcursors"))) {
      return cand;
    }
  }
  return {};
}

static bool isSelectableCursorTheme(const QString& themeDir, const QString& name) {
  if (name.isEmpty() || name == QStringLiteral("default") || name == QStringLiteral("hicolor")) return false;
  const QDir curDir(themeDir + QStringLiteral("/cursors"));
  if (curDir.exists()) {
    const QStringList entries = curDir.entryList(QDir::Files | QDir::NoDotAndDotDot);
    if (!entries.isEmpty()) return true;
  }
  const QDir hyprDir(themeDir + QStringLiteral("/hyprcursors"));
  if (hyprDir.exists()) {
    const QStringList entries = hyprDir.entryList(QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot);
    if (!entries.isEmpty()) return true;
  }
  return false;
}

}  // namespace

QStringList SystemCore::listInstalledCursorThemes() const {
  const QStringList iconDirs = resolveIconSearchDirs();
  QSet<QString> seen;
  bool hasDefault = false;
  QStringList others;

  for (const QString& rootDir : iconDirs) {
    QDir dir(rootDir);
    if (!dir.exists()) continue;
    const QStringList entries = dir.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
    for (const QString& name : entries) {
      if (seen.contains(name)) continue;
      if (!isSelectableCursorTheme(rootDir + QLatin1Char('/') + name, name)) continue;
      seen.insert(name);
      if (name == QStringLiteral("Simp1e")) hasDefault = true;
      else others.append(name);
    }
  }

  std::sort(others.begin(), others.end(), [](const QString& a, const QString& b) {
    return a.compare(b, Qt::CaseInsensitive) < 0;
  });

  QStringList out;
  if (hasDefault) out.append(QStringLiteral("Simp1e"));
  out.append(others);
  return out;
}

QVariantList SystemCore::listCursorThemePickerItems(const QString& currentTheme) const {
  const QStringList themes = listInstalledCursorThemes();
  const QStringList iconDirs = resolveIconSearchDirs();
  const QString cur = currentTheme.trimmed().isEmpty() ? QStringLiteral("Simp1e") : currentTheme.trimmed();
  static const char* const kPointerNames[] = {"left_ptr", "default", "arrow", "top_left_arrow", nullptr};

  QVariantList out;
  for (const QString& name : themes) {
    const bool isActive = (name == cur);
    const QString tdir = locateCursorThemeDir(name, iconDirs);
    const bool hasXcur = QFileInfo::exists(tdir + QStringLiteral("/cursors"));
    const bool hasHypr = QFileInfo::exists(tdir + QStringLiteral("/hyprcursors"));
    int cursorCount = 0;
    if (hasXcur) {
      cursorCount = QDir(tdir + QStringLiteral("/cursors")).entryList(QDir::Files | QDir::NoDotAndDotDot).size();
    }

    QString previewUri;
    if (hasXcur) {
      const QString ptrFile = findCursorFileInTheme(tdir, kPointerNames);
      if (!ptrFile.isEmpty()) previewUri = decodeXCursorToPngDataUri(ptrFile, 32);
    }

    QString kind = hasHypr && hasXcur ? QStringLiteral("Hyprcursor + XCursor")
                 : (hasHypr ? QStringLiteral("Hyprcursor") : QStringLiteral("XCursor"));
    QString detail = cursorCount > 0 ? (kind + QStringLiteral(" · ") + QString::number(cursorCount) + QStringLiteral(" cursors")) : kind;

    QVariantMap row;
    row.insert(QStringLiteral("label"), name);
    row.insert(QStringLiteral("subtext"), isActive ? (QStringLiteral("Active · ") + detail) : detail);
    row.insert(QStringLiteral("icon"), previewUri);
    row.insert(QStringLiteral("actionValue"), name);
    row.insert(QStringLiteral("isActive"), isActive);
    row.insert(QStringLiteral("keywords"), name + QLatin1Char(' ') + kind);
    out.append(row);
  }
  return out;
}

QVariantList SystemCore::resolveCursorThemePreview(const QString& themeName) const {
  const QString target = themeName.trimmed().isEmpty() ? QStringLiteral("Simp1e") : themeName.trimmed();
  const QStringList iconDirs = resolveIconSearchDirs();
  const QString dirsKey = iconDirs.join(QLatin1Char(':'));
  if (m_iconCacheDirsKey != dirsKey) {
    clearIconPreviewCache();
    m_iconCacheDirsKey = dirsKey;
  }
  if (m_cursorPreviewCache.contains(target)) {
    return m_cursorPreviewCache.value(target);
  }

  const QString tdir = locateCursorThemeDir(target, iconDirs);
  struct CursorSpec {
    const char* label;
    const char* names[5];
  };
  static const CursorSpec kSpecs[] = {
    {"Pointer",   {"left_ptr", "default", "arrow", "top_left_arrow", nullptr}},
    {"Hand",      {"pointer", "hand2", "hand1", "pointing_hand", nullptr}},
    {"Text",      {"xterm", "text", "ibeam", nullptr, nullptr}},
    {"Wait",      {"watch", "wait", "left_ptr_watch", "progress", nullptr}},
    {"Crosshair", {"crosshair", "cross", "tcross", nullptr, nullptr}},
    {"Move",      {"fleur", "grabbing", "move", "all-scroll", nullptr}},
    {"Resize H",  {"ew-resize", "sb_h_double_arrow", "h_double_arrow", "size_hor", nullptr}},
    {"Resize V",  {"ns-resize", "sb_v_double_arrow", "v_double_arrow", "size_ver", nullptr}},
    {"Resize NW-SE", {"nwse-resize", "bd_double_arrow", "size_fdiag", nullptr, nullptr}},
    {"Resize NE-SW", {"nesw-resize", "fd_double_arrow", "size_bdiag", nullptr, nullptr}},
    {"Forbidden", {"not-allowed", "crossed_circle", "circle", "no-drop", nullptr}},
    {"Help",      {"help", "question_arrow", "left_ptr_help", nullptr, nullptr}},
  };

  QVariantList out;
  for (const CursorSpec& sp : kSpecs) {
    QString uri;
    if (!tdir.isEmpty()) {
      const QString f = findCursorFileInTheme(tdir, sp.names);
      if (!f.isEmpty()) uri = decodeXCursorToPngDataUri(f, 32);
    }
    QVariantMap item;
    item.insert(QStringLiteral("label"), QString::fromLatin1(sp.label));
    item.insert(QStringLiteral("path"), uri);
    item.insert(QStringLiteral("fromPack"), !uri.isEmpty());
    out.append(item);
  }
  m_cursorPreviewCache.insert(target, out);
  return out;
}

void SystemCore::refreshAudioState() { m_pulse.refreshState(); }
void SystemCore::setDefaultAudioSink(const QString& sinkName) { m_pulse.setDefaultSink(sinkName); }
void SystemCore::setDefaultAudioSource(const QString& sourceName) { m_pulse.setDefaultSource(sourceName); }

void SystemCore::refreshPowerProfile() { m_dbus.refreshPowerProfile(); }
bool SystemCore::setPowerProfile(const QString& profile) { return m_dbus.setPowerProfile(profile); }
void SystemCore::setBluetoothEnabled(bool enabled) { m_dbus.setBluetoothEnabled(enabled); }
void SystemCore::forgetBluetoothDevice(const QString& address) { m_dbus.forgetBluetoothDevice(address); }
void SystemCore::pairBluetoothDevice(const QString& address) { m_dbus.pairBluetoothDevice(address); }
void SystemCore::confirmBluetoothPair(const QString& response) { m_dbus.confirmBluetoothPair(response); }
void SystemCore::cancelBluetoothPair() { m_dbus.cancelBluetoothPair(); }
void SystemCore::refreshWifiBand() { m_dbus.refreshWifiBand(); }
void SystemCore::setWifiBand(const QString& targetBand) { m_dbus.setWifiBand(targetBand); }
void SystemCore::connectWifiEnterprise(const QString& ssid, const QString& identity, const QString& password) {
  m_dbus.connectWifiEnterprise(ssid, identity, password);
}

QVariantMap SystemCore::sampleCpu(const QString& procRoot, const QString& sysCpuRoot) {
  const QString pRoot = procRoot.isEmpty() ? QStringLiteral("/proc") : procRoot;
  const QString sRoot = sysCpuRoot.isEmpty() ? QStringLiteral("/sys/devices/system/cpu/cpufreq") : sysCpuRoot;

  if (!m_cpuPathsCached || sRoot != m_cachedSysCpuRoot) {
    m_cpuPathsCached = true;
    m_cachedSysCpuRoot = sRoot;
    m_cpuCurFreqPaths.clear();
    m_cachedMinGhz = 0.0;
    m_cachedMaxGhz = 0.0;

    QDir freqDir(sRoot);
    if (freqDir.exists()) {
      const QStringList policies = freqDir.entryList({QStringLiteral("policy*")}, QDir::Dirs | QDir::NoDotAndDotDot);
      double bestMinKhz = 1e12;
      double bestMaxKhz = 0.0;
      for (const QString& pol : policies) {
        const QString base = sRoot + QLatin1Char('/') + pol;
        m_cpuCurFreqPaths.append(base + QStringLiteral("/scaling_cur_freq"));
        double khz = 0.0;
        if (readDoubleFile(base + QStringLiteral("/cpuinfo_min_freq"), khz) && khz > 0.0) {
          bestMinKhz = std::min(bestMinKhz, khz);
        } else if (readDoubleFile(base + QStringLiteral("/scaling_min_freq"), khz) && khz > 0.0) {
          bestMinKhz = std::min(bestMinKhz, khz);
        }
        if (readDoubleFile(base + QStringLiteral("/cpuinfo_max_freq"), khz) && khz > 0.0) {
          bestMaxKhz = std::max(bestMaxKhz, khz);
        } else if (readDoubleFile(base + QStringLiteral("/scaling_max_freq"), khz) && khz > 0.0) {
          bestMaxKhz = std::max(bestMaxKhz, khz);
        }
      }
      if (bestMinKhz < 1e12) m_cachedMinGhz = bestMinKhz / 1000000.0;
      if (bestMaxKhz > 0.0) m_cachedMaxGhz = bestMaxKhz / 1000000.0;
    }
  }

  double curSumGhz = 0.0;
  double peakGhz = 0.0;
  int curCount = 0;
  for (const QString& curPath : std::as_const(m_cpuCurFreqPaths)) {
    double khz = 0.0;
    if (readDoubleFile(curPath, khz) && khz > 0.0) {
      const double ghz = khz / 1000000.0;
      curSumGhz += ghz;
      if (ghz > peakGhz) peakGhz = ghz;
      curCount++;
    }
  }
  if (!m_cpuCurFreqPaths.isEmpty() && curCount == 0) {
    // Invalidate stale policy cache if sysfs cpufreq topology changed
    m_cpuPathsCached = false;
  }
  const double minGhz = m_cachedMinGhz;
  const double maxGhz = m_cachedMaxGhz;

  double avgGhz = curCount > 0 ? (curSumGhz / curCount) : 0.0;
  double curGhz = avgGhz;
  if (curGhz <= 0.0) {
    QByteArray infoRaw;
    if (readSmallFile(pRoot + QStringLiteral("/cpuinfo"), infoRaw)) {
      double mhzSum = 0.0;
      double mhzPeak = 0.0;
      int mhzCount = 0;
      qsizetype pos = 0;
      while (pos < infoRaw.size()) {
        const qsizetype nl = infoRaw.indexOf('\n', pos);
        const qsizetype end = nl >= 0 ? nl : infoRaw.size();
        const QByteArrayView line(infoRaw.constData() + pos, end - pos);
        pos = end + 1;
        if (!line.startsWith("cpu MHz")) continue;
        const qsizetype colon = line.indexOf(':');
        if (colon < 0) continue;
        bool ok = false;
        const double mhz = line.sliced(colon + 1).trimmed().toDouble(&ok);
        if (ok && mhz > 0.0) {
          mhzSum += mhz;
          if (mhz > mhzPeak) mhzPeak = mhz;
          mhzCount++;
        }
      }
      if (mhzCount > 0) {
        curGhz = (mhzSum / mhzCount) / 1000.0;
        peakGhz = mhzPeak / 1000.0;
      }
    }
  }

  double usageRatio = -1.0;
  QVariantList coreUsages;
  QByteArray statRaw;
  if (readSmallFile(pRoot + QStringLiteral("/stat"), statRaw)) {
    auto parseStatTotals = [](const char* p, const char* pEnd, uint64_t& totalOut, uint64_t& idleOut) -> bool {
      uint64_t cols[8] = {};
      int count = 0;
      while (p < pEnd && count < 8) {
        while (p < pEnd && (*p == ' ' || *p == '\t')) ++p;
        if (p >= pEnd) break;
        uint64_t v = 0;
        bool hasDigit = false;
        while (p < pEnd && *p >= '0' && *p <= '9') {
          v = v * 10ULL + static_cast<uint64_t>(*p - '0');
          hasDigit = true;
          ++p;
        }
        if (!hasDigit) break;
        cols[count++] = v;
        while (p < pEnd && *p != ' ' && *p != '\t') ++p;
      }
      if (count < 8) return false;
      totalOut = 0;
      for (int i = 0; i < 8; ++i) totalOut += cols[i];
      idleOut = cols[3] + cols[4];
      return true;
    };

    qsizetype pos = 0;
    while (pos < statRaw.size()) {
      const qsizetype nl = statRaw.indexOf('\n', pos);
      const qsizetype end = nl >= 0 ? nl : statRaw.size();
      const char* p = statRaw.constData() + pos;
      const char* pEnd = statRaw.constData() + end;
      const qsizetype lineLen = end - pos;
      pos = end + 1;

      if (lineLen < 4 || std::strncmp(p, "cpu", 3) != 0) {
        if (coreUsages.isEmpty() && m_prevCpuTotal == 0) continue;
        break;
      }

      if (p[3] == ' ') {
        uint64_t total = 0;
        uint64_t idleAll = 0;
        if (parseStatTotals(p + 4, pEnd, total, idleAll)) {
          if (m_prevCpuTotal > 0 && total > m_prevCpuTotal) {
            const double diffTotal = static_cast<double>(total - m_prevCpuTotal);
            const double diffIdle = idleAll >= m_prevCpuIdle ? static_cast<double>(idleAll - m_prevCpuIdle) : 0.0;
            usageRatio = std::clamp((diffTotal - diffIdle) / diffTotal, 0.0, 1.0);
          }
          m_prevCpuTotal = total;
          m_prevCpuIdle = idleAll;
        }
      } else if (p[3] >= '0' && p[3] <= '9') {
        const char* numP = p + 3;
        int coreIdx = 0;
        while (numP < pEnd && *numP >= '0' && *numP <= '9') {
          coreIdx = coreIdx * 10 + (*numP - '0');
          ++numP;
        }
        if (numP >= pEnd || *numP != ' ') continue;
        uint64_t total = 0;
        uint64_t idleAll = 0;
        if (!parseStatTotals(numP + 1, pEnd, total, idleAll)) continue;

        if (coreIdx >= m_prevCoreTotals.size()) {
          m_prevCoreTotals.resize(coreIdx + 1, 0);
          m_prevCoreIdles.resize(coreIdx + 1, 0);
        }
        int pct = 0;
        const uint64_t prevTotal = m_prevCoreTotals[coreIdx];
        const uint64_t prevIdle = m_prevCoreIdles[coreIdx];
        if (prevTotal > 0 && total > prevTotal) {
          const double diffTotal = static_cast<double>(total - prevTotal);
          const double diffIdle = idleAll >= prevIdle ? static_cast<double>(idleAll - prevIdle) : 0.0;
          pct = static_cast<int>(std::llround(std::clamp((diffTotal - diffIdle) / diffTotal, 0.0, 1.0) * 100.0));
        }
        m_prevCoreTotals[coreIdx] = total;
        m_prevCoreIdles[coreIdx] = idleAll;
        coreUsages.append(pct);
      }
    }
  }

  QVariantMap res;
  res.insert(QStringLiteral("valid"), curGhz > 0.0 || usageRatio >= 0.0);
  res.insert(QStringLiteral("curGhz"), curGhz);
  res.insert(QStringLiteral("peakGhz"), peakGhz);
  res.insert(QStringLiteral("minGhz"), minGhz);
  res.insert(QStringLiteral("maxGhz"), maxGhz);
  res.insert(QStringLiteral("frequency"), curGhz > 0.0 ? (QString::number(curGhz, 'f', 1) + QStringLiteral(" GHz")) : QStringLiteral("— GHz"));
  res.insert(QStringLiteral("hasUsage"), usageRatio >= 0.0);
  res.insert(QStringLiteral("coreUsages"), coreUsages);
  if (usageRatio >= 0.0) {
    res.insert(QStringLiteral("usageRatio"), usageRatio);
    res.insert(QStringLiteral("usage"), QString::number(std::llround(usageRatio * 100.0)) + QStringLiteral("%"));
  } else {
    res.insert(QStringLiteral("usageRatio"), 0.0);
    res.insert(QStringLiteral("usage"), QStringLiteral("0%"));
  }
  return res;
}

QVariantMap SystemCore::readMemory(const QString& meminfoPath) const {
  const QString path = meminfoPath.isEmpty() ? QStringLiteral("/proc/meminfo") : meminfoPath;
  QByteArray raw;
  if (!readSmallFile(path, raw)) return {{QStringLiteral("valid"), false}};

  double memTotal = 0.0;
  double memAvail = -1.0;
  double memFree = 0.0;
  double buffers = 0.0;
  double cached = 0.0;
  double swapTotal = 0.0;
  double swapFree = 0.0;

  qsizetype pos = 0;
  while (pos < raw.size()) {
    const qsizetype nl = raw.indexOf('\n', pos);
    const qsizetype end = nl >= 0 ? nl : raw.size();
    const QByteArrayView line(raw.constData() + pos, end - pos);
    pos = end + 1;

    const qsizetype colon = line.indexOf(':');
    if (colon <= 0) continue;
    const QByteArrayView key = line.first(colon);

    QByteArrayView rest = line.sliced(colon + 1).trimmed();
    const qsizetype sp = rest.indexOf(' ');
    if (sp > 0) rest = rest.first(sp);
    if (rest.isEmpty()) continue;

    bool ok = false;
    const double kb = rest.toDouble(&ok);
    if (!ok) continue;

    if (key == "MemTotal") memTotal = kb;
    else if (key == "MemAvailable") memAvail = kb;
    else if (key == "MemFree") memFree = kb;
    else if (key == "Buffers") buffers = kb;
    else if (key == "Cached") cached = kb;
    else if (key == "SwapTotal") swapTotal = kb;
    else if (key == "SwapFree") swapFree = kb;
  }

  if (memTotal <= 0.0) return {{QStringLiteral("valid"), false}};
  if (memAvail < 0.0) memAvail = memFree + buffers + cached;

  const double divGb = 1024.0 * 1024.0;
  const double usedGb = std::max(0.0, (memTotal - memAvail) / divGb);
  const double totalGb = memTotal / divGb;
  const double swapUsedGb = std::max(0.0, (swapTotal - swapFree) / divGb);
  const double swapTotalGb = std::max(0.0, swapTotal / divGb);

  const QString text = QString::number(usedGb, 'f', 1) + QStringLiteral(" GB");
  const QString tooltip = QStringLiteral("Used: ") + QString::number(usedGb, 'f', 1)
      + QStringLiteral("G / ") + QString::number(totalGb, 'f', 1)
      + QStringLiteral("G\nSwap: ") + QString::number(swapUsedGb, 'f', 1)
      + QStringLiteral("G / ") + QString::number(swapTotalGb, 'f', 1) + QStringLiteral("G");

  QVariantMap res;
  res.insert(QStringLiteral("valid"), true);
  res.insert(QStringLiteral("usedGb"), usedGb);
  res.insert(QStringLiteral("totalGb"), totalGb);
  res.insert(QStringLiteral("text"), text);
  res.insert(QStringLiteral("tooltip"), tooltip);
  return res;
}

QVariantMap SystemCore::readBacklight(const QString& backlightRoot) const {
  QString root = backlightRoot;
  if (root.isEmpty()) {
    const QByteArray envPath = qgetenv("HYPRVIBE_BACKLIGHT_PATH");
    root = envPath.isEmpty() ? QStringLiteral("/sys/class/backlight") : QString::fromUtf8(envPath);
  }
  QDir dir(root);
  if (!dir.exists()) return {{QStringLiteral("available"), false}, {QStringLiteral("percent"), 40}};

  const QStringList entries = dir.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
  for (const QString& name : entries) {
    const QString devDir = root + QLatin1Char('/') + name;
    qint64 cur = 0;
    qint64 maxVal = 0;
    if (readInt64File(devDir + QStringLiteral("/brightness"), cur) &&
        readInt64File(devDir + QStringLiteral("/max_brightness"), maxVal) && maxVal > 0) {
      const int pct = std::clamp(static_cast<int>(std::llround((static_cast<double>(cur) * 100.0) / static_cast<double>(maxVal))), 0, 100);
      return {
        {QStringLiteral("available"), true},
        {QStringLiteral("percent"), pct},
        {QStringLiteral("raw"), cur},
        {QStringLiteral("maxRaw"), maxVal},
        {QStringLiteral("device"), name}
      };
    }
  }
  return {{QStringLiteral("available"), false}, {QStringLiteral("percent"), 40}};
}

bool SystemCore::setBacklightRaw(qint64 raw, const QString& deviceName, const QString& backlightRoot, bool synchronous) const {
  QString root = backlightRoot;
  if (root.isEmpty()) {
    const QByteArray envPath = qgetenv("HYPRVIBE_BACKLIGHT_PATH");
    root = envPath.isEmpty() ? QStringLiteral("/sys/class/backlight") : QString::fromUtf8(envPath);
  }
  QDir dir(root);
  if (!dir.exists()) return false;

  const QStringList entries = dir.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
  QString resolvedName;
  qint64 maxVal = 0;
  for (const QString& name : entries) {
    if (!deviceName.isEmpty() && name != deviceName) continue;
    const QString devDir = root + QLatin1Char('/') + name;
    if (readInt64File(devDir + QStringLiteral("/max_brightness"), maxVal) && maxVal > 0) {
      resolvedName = name;
      break;
    }
  }
  if (resolvedName.isEmpty() && !deviceName.isEmpty()) {
    for (const QString& name : entries) {
      const QString devDir = root + QLatin1Char('/') + name;
      if (readInt64File(devDir + QStringLiteral("/max_brightness"), maxVal) && maxVal > 0) {
        resolvedName = name;
        break;
      }
    }
  }
  if (resolvedName.isEmpty() || maxVal <= 0) return false;

  const qint64 targetRaw = std::clamp<qint64>(raw, 0, maxVal);
  const QString devDir = root + QLatin1Char('/') + resolvedName;
  QFile f(devDir + QStringLiteral("/brightness"));
  if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
    f.write(QByteArray::number(targetRaw));
    f.close();
    return true;
  }

  if (!backlightRoot.isEmpty() || !qgetenv("HYPRVIBE_BACKLIGHT_PATH").isEmpty()) return false;

  // Non-introspecting systemd-logind SetBrightness over system DBus (zero QDBusInterface Introspect overhead)
  QDBusConnection sysBus = QDBusConnection::systemBus();
  if (sysBus.isConnected()) {
    QDBusMessage msg = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.login1"),
        QStringLiteral("/org/freedesktop/login1/session/auto"),
        QStringLiteral("org.freedesktop.login1.Session"),
        QStringLiteral("SetBrightness"));
    msg << QStringLiteral("backlight") << resolvedName << static_cast<quint32>(targetRaw);
    if (synchronous) {
      const QDBusMessage reply = sysBus.call(msg, QDBus::Block, 500);
      return reply.type() != QDBusMessage::ErrorMessage;
    }
    sysBus.asyncCall(msg);
    return true;
  }

  return QProcess::startDetached(
      QStringLiteral("brightnessctl"),
      {QStringLiteral("-d"), resolvedName, QStringLiteral("set"), QString::number(targetRaw), QStringLiteral("-q")});
}

bool SystemCore::setBacklightPercent(int percent, const QString& backlightRoot) const {
  const int target = std::clamp(percent, 1, 100);
  QString root = backlightRoot;
  if (root.isEmpty()) {
    const QByteArray envPath = qgetenv("HYPRVIBE_BACKLIGHT_PATH");
    root = envPath.isEmpty() ? QStringLiteral("/sys/class/backlight") : QString::fromUtf8(envPath);
  }
  QDir dir(root);
  if (dir.exists()) {
    const QStringList entries = dir.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
    for (const QString& name : entries) {
      const QString devDir = root + QLatin1Char('/') + name;
      qint64 maxVal = 0;
      if (readInt64File(devDir + QStringLiteral("/max_brightness"), maxVal) && maxVal > 0) {
        const qint64 raw = std::clamp<qint64>(std::llround(static_cast<double>(target) * maxVal / 100.0), 1, maxVal);
        QFile f(devDir + QStringLiteral("/brightness"));
        if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
          f.write(QByteArray::number(raw));
          f.close();
          return true;
        }
        break;
      }
    }
  }
  if (!backlightRoot.isEmpty()) return false;
  return QProcess::startDetached(QStringLiteral("brightnessctl"), {QStringLiteral("set"), QString::number(target) + QLatin1Char('%')});
}

QVariantMap SystemCore::readBatterySysfs(const QString& powerSupplyRoot) const {
  QString root = powerSupplyRoot;
  if (root.isEmpty()) {
    const QByteArray envPath = qgetenv("HYPRVIBE_POWER_SUPPLY_PATH");
    root = envPath.isEmpty() ? QStringLiteral("/sys/class/power_supply") : QString::fromUtf8(envPath);
  }

  bool acOnline = false;
  double rateWatts = 0.0;
  bool hasRate = false;
  double capacityWh = 0.0;
  bool hasCapacity = false;
  qint64 cycles = -1;
  int thresholdStart = -1;
  int thresholdEnd = -1;

  QDir dir(root);
  if (dir.exists()) {
    const QStringList supplies = dir.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
    for (const QString& name : supplies) {
      const QString sDir = root + QLatin1Char('/') + name;
      QByteArray typeRaw;
      readSmallFile(sDir + QStringLiteral("/type"), typeRaw);
      const QString supplyType = QString::fromUtf8(typeRaw).trimmed();

      if (supplyType == QStringLiteral("Mains")) {
        qint64 online = 0;
        if (readInt64File(sDir + QStringLiteral("/online"), online) && online == 1) acOnline = true;
        continue;
      }

      if (supplyType == QStringLiteral("Battery") || name.startsWith(QStringLiteral("BAT")) || name.startsWith(QStringLiteral("CMB"))) {
        if (!hasRate) {
          double val = 0.0;
          if (readDoubleFile(sDir + QStringLiteral("/power_now"), val)) {
            rateWatts = std::abs(val) / 1000000.0;
            hasRate = true;
          } else {
            double amps = 0.0, volts = 0.0;
            if (readDoubleFile(sDir + QStringLiteral("/current_now"), amps) &&
                readDoubleFile(sDir + QStringLiteral("/voltage_now"), volts)) {
              rateWatts = std::abs(amps * volts) / 1000000000000.0;
              hasRate = true;
            }
          }
        }
        if (!hasCapacity) {
          double ef = 0.0;
          if (readDoubleFile(sDir + QStringLiteral("/energy_full"), ef) && ef > 0.0) {
            capacityWh = ef / 1000000.0;
            hasCapacity = true;
          } else {
            double cf = 0.0, vn = 0.0;
            if (readDoubleFile(sDir + QStringLiteral("/charge_full"), cf) &&
                readDoubleFile(sDir + QStringLiteral("/voltage_now"), vn) && cf > 0.0 && vn > 0.0) {
              capacityWh = (cf * vn) / 1000000000000.0;
              hasCapacity = true;
            }
          }
        }
        if (cycles < 0) {
          qint64 c = -1;
          if (readInt64File(sDir + QStringLiteral("/cycle_count"), c) && c >= 0) cycles = c;
        }
        if (thresholdEnd < 0) {
          qint64 te = -1;
          if (readInt64File(sDir + QStringLiteral("/charge_control_end_threshold"), te) && te > 0) {
            thresholdEnd = static_cast<int>(te);
          }
        }
        if (thresholdStart < 0) {
          qint64 ts = -1;
          if (readInt64File(sDir + QStringLiteral("/charge_control_start_threshold"), ts) && ts >= 0) {
            thresholdStart = static_cast<int>(ts);
          }
        }
      }
    }
  }

  if (thresholdEnd < 0 && powerSupplyRoot.isEmpty()) {
    const QStringList candidates = {
      QStringLiteral("/sys/bus/platform/drivers/ideapad_acpi/VPC2004:00/conservation_mode"),
      QStringLiteral("/sys/devices/platform/ideapad_acpi/VPC2004:00/conservation_mode")
    };
    for (const QString& cand : candidates) {
      qint64 v = 0;
      if (readInt64File(cand, v) && v == 1) {
        thresholdEnd = 60;
        break;
      }
    }
  }

  QString rateStr = QString::number(rateWatts, 'f', 1);
  if (rateStr.endsWith(QStringLiteral(".0"))) rateStr.chop(2);
  rateStr += QLatin1Char('W');

  QString thresholdStr;
  if (thresholdEnd > 0) {
    if (thresholdStart >= 0 && thresholdStart != thresholdEnd) {
      thresholdStr = QString::number(thresholdStart) + QLatin1Char('-') + QString::number(thresholdEnd) + QLatin1Char('%');
    } else {
      thresholdStr = QString::number(thresholdEnd) + QLatin1Char('%');
    }
  }

  QVariantMap res;
  res.insert(QStringLiteral("acOnline"), acOnline);
  res.insert(QStringLiteral("hasRate"), hasRate);
  res.insert(QStringLiteral("rateWatts"), rateWatts);
  res.insert(QStringLiteral("rate"), rateStr);
  res.insert(QStringLiteral("chargeIdle"), rateWatts <= 0.2);
  res.insert(QStringLiteral("size"), hasCapacity ? (QString::number(std::llround(capacityWh)) + QStringLiteral("Wh")) : QString());
  res.insert(QStringLiteral("cycles"), cycles >= 0 ? QString::number(cycles) : QString());
  res.insert(QStringLiteral("thresholdEnd"), thresholdEnd);
  res.insert(QStringLiteral("threshold"), thresholdStr);
  return res;
}

bool SystemCore::isMpdListening(const QString& procNetTcpPath, const QString& runtimeDir) const {
  const QString rt = runtimeDir.isEmpty() ? QString::fromUtf8(qgetenv("XDG_RUNTIME_DIR")) : runtimeDir;
  if (!rt.isEmpty()) {
    const QByteArray sockPath = QFile::encodeName(rt + QStringLiteral("/mpd/socket"));
    if (::access(sockPath.constData(), F_OK) == 0) return true;
  }
  const QString tcpPath = procNetTcpPath.isEmpty() ? QStringLiteral("/proc/net/tcp") : procNetTcpPath;
  QByteArray raw;
  if (readSmallFile(tcpPath, raw)) {
    // Port 6600 == 0x19C8, LISTEN state == "0A" must both match on the SAME socket line
    qsizetype pos = 0;
    while (pos < raw.size()) {
      const qsizetype nl = raw.indexOf('\n', pos);
      const qsizetype end = nl >= 0 ? nl : raw.size();
      const QByteArrayView line(raw.constData() + pos, end - pos);
      pos = end + 1;
      if (line.contains(":19C8 ") && line.contains(" 0A ")) return true;
    }
  }
  return false;
}

QVariantMap SystemCore::queryMpdStatus(const QString& runtimeDir) const {
  QVariantMap out = {
    {QStringLiteral("state"), QStringLiteral("Stop")},
    {QStringLiteral("file"), QString()},
    {QStringLiteral("title"), QString()},
    {QStringLiteral("artist"), QString()},
  };

  auto openUnix = [](const QByteArray& path) -> int {
    if (path.isEmpty() || static_cast<size_t>(path.size()) >= sizeof(sockaddr_un::sun_path)) return -1;
    const int fd = ::socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return -1;
    sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    std::memcpy(addr.sun_path, path.constData(), static_cast<size_t>(path.size()) + 1);
    if (::connect(fd, reinterpret_cast<const sockaddr*>(&addr), sizeof(addr)) == 0) return fd;
    ::close(fd);
    return -1;
  };

  const QString rt = runtimeDir.isEmpty() ? QString::fromUtf8(qgetenv("XDG_RUNTIME_DIR")) : runtimeDir;
  int fd = rt.isEmpty() ? -1 : openUnix(QFile::encodeName(rt + QStringLiteral("/mpd/socket")));

  if (fd < 0 && runtimeDir.isEmpty() && isMpdListening(QString(), QString())) {
    const int tfd = ::socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (tfd >= 0) {
      sockaddr_in sin{};
      sin.sin_family = AF_INET;
      sin.sin_port = htons(6600);
      sin.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
      if (::connect(tfd, reinterpret_cast<const sockaddr*>(&sin), sizeof(sin)) == 0) {
        fd = tfd;
      } else {
        ::close(tfd);
      }
    }
  }
  if (fd < 0) return out;

  const timeval tv{0, 150000};
  ::setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
  ::setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

  static constexpr char kCmd[] = "status\ncurrentsong\nclose\n";
  size_t sent = 0;
  const size_t total = sizeof(kCmd) - 1;
  while (sent < total) {
    const ssize_t w = ::write(fd, kCmd + sent, total - sent);
    if (w <= 0) {
      ::close(fd);
      return out;
    }
    sent += static_cast<size_t>(w);
  }

  QByteArray resp;
  resp.reserve(1024);
  char buf[1024];
  ssize_t n = 0;
  while ((n = ::read(fd, buf, sizeof(buf))) > 0) {
    resp.append(buf, static_cast<qsizetype>(n));
    if (resp.size() >= 16384) break;
  }
  ::close(fd);

  qsizetype pos = 0;
  while (pos < resp.size()) {
    const qsizetype nl = resp.indexOf('\n', pos);
    const qsizetype end = nl >= 0 ? nl : resp.size();
    const QByteArrayView line(resp.constData() + pos, end - pos);
    pos = end + 1;
    if (line.startsWith("state: ")) {
      const QString st = QString::fromUtf8(line.sliced(7)).trimmed().toLower();
      if (st == QLatin1String("play")) out[QStringLiteral("state")] = QStringLiteral("Play");
      else if (st == QLatin1String("pause")) out[QStringLiteral("state")] = QStringLiteral("Pause");
      else out[QStringLiteral("state")] = QStringLiteral("Stop");
    } else if (line.startsWith("file: ")) {
      out[QStringLiteral("file")] = QString::fromUtf8(line.sliced(6)).trimmed();
    } else if (line.startsWith("Title: ")) {
      out[QStringLiteral("title")] = QString::fromUtf8(line.sliced(7)).trimmed();
    } else if (line.startsWith("Artist: ")) {
      out[QStringLiteral("artist")] = QString::fromUtf8(line.sliced(8)).trimmed();
    }
  }
  return out;
}

static QString normalizeFontFamilyCandidate(QString s) {
  s = s.trimmed();
  const int br = s.lastIndexOf(QLatin1String(" ["));
  if (br > 0 && s.endsWith(QLatin1Char(']'))) {
    s = s.left(br).trimmed();
  }
  static const QLatin1String kStripSuffixes[] = {
    QLatin1String(" ExtraLight"), QLatin1String(" SemiBold"), QLatin1String(" ExtraBold"),
    QLatin1String(" DemiBold"), QLatin1String(" SemiCondensed"), QLatin1String(" Condensed"),
    QLatin1String(" SemiWide"), QLatin1String(" Regular"), QLatin1String(" Light"),
    QLatin1String(" Medium"), QLatin1String(" Thin"), QLatin1String(" Book"),
    QLatin1String(" Text"), QLatin1String(" Bold"), QLatin1String(" Black"),
    QLatin1String(" Heavy"), QLatin1String(" Wide"), QLatin1String(" Blk"),
    QLatin1String(" ExtBd"), QLatin1String(" ExtLt"), QLatin1String(" Med"),
    QLatin1String(" SemBd"), QLatin1String(" Cond"), QLatin1String(" SemCond"),
    QLatin1String(" SemiCond"), QLatin1String(" Condensed"), QLatin1String(" Text"),
    QLatin1String(" Book"),
  };
  bool changed = true;
  while (changed) {
    changed = false;
    for (const auto& suf : kStripSuffixes) {
      if (s.endsWith(suf, Qt::CaseInsensitive)) {
        s.chop(suf.size());
        s = s.trimmed();
        changed = true;
        break;
      }
    }
  }
  return s;
}

static bool isExcludedFontFamily(const QString& s) {
  if (s.isEmpty()) return true;
  const QString low = s.toLower();
  if (low.startsWith(QLatin1String("noto"))) {
    static const QSet<QString> kAllowedNoto = {
      QStringLiteral("noto sans"),
      QStringLiteral("noto serif"),
      QStringLiteral("noto sans mono"),
      QStringLiteral("notosans nerd font"),
      QStringLiteral("notoserif nerd font"),
    };
    if (!kAllowedNoto.contains(low)) return true;
  }
  // Exclude icon-only, symbol-only, math-only, emoji, and player-texture fonts from UI font pickers
  static const QSet<QString> kNonTextFonts = {
    QStringLiteral("fontawesome"),
    QStringLiteral("font awesome"),
    QStringLiteral("icomoon"),
    QStringLiteral("opensymbol"),
    QStringLiteral("webdings"),
    QStringLiteral("wingdings"),
    QStringLiteral("dingbats"),
    QStringLiteral("droid sans fallback"),
  };
  if (kNonTextFonts.contains(low)
      || low.startsWith(QLatin1String("symbols nerd font"))
      || low.startsWith(QLatin1String("uosc"))
      || low.startsWith(QLatin1String("stix"))
      || low.startsWith(QLatin1String("mathjax"))
      || low.startsWith(QLatin1String("standard symbols"))
      || low.contains(QLatin1String(" math "))
      || low.endsWith(QLatin1String(" math"))
      || low.contains(QLatin1String("emoji"))
      || low.contains(QLatin1String("powerline"))) {
    return true;
  }
  if (low.endsWith(QLatin1String(" nerd font mono"))
      || low.endsWith(QLatin1String(" nerd font propo"))
      || low.endsWith(QLatin1String(" nf"))
      || low.endsWith(QLatin1String(" nfm"))
      || low.endsWith(QLatin1String(" nfp"))
      || low.contains(QLatin1String("nl nerd font"))
      || low.contains(QLatin1String("nl nf"))) {
    return true;
  }
  return false;
}

QStringList SystemCore::curateFontFamilies(const QStringList& raw) {
  QStringList out;
  QSet<QString> seen;
  for (const QString& item : raw) {
    const QString fam = normalizeFontFamilyCandidate(item);
    if (isExcludedFontFamily(fam)) continue;
    const QString key = fam.toLower();
    if (seen.contains(key)) continue;
    seen.insert(key);
    out.append(fam);
  }
  out.sort(Qt::CaseInsensitive);
  return out;
}

QStringList SystemCore::listFontFamilies() const {
  return curateFontFamilies(QFontDatabase::families());
}

QString SystemCore::monospaceFontFamily() const {
  const QString fam = QFontDatabase::systemFont(QFontDatabase::FixedFont).family().trimmed();
  return fam.isEmpty() ? QStringLiteral("JetBrainsMono Nerd Font") : fam;
}

QString SystemCore::iconFontFamily() const {
  const QStringList installed = QFontDatabase::families();
  for (const QString& cand : {QStringLiteral("Symbols Nerd Font"),
                              QStringLiteral("Symbols Nerd Font Mono"),
                              QStringLiteral("JetBrainsMono Nerd Font")}) {
    for (const QString& f : installed) {
      if (f.compare(cand, Qt::CaseInsensitive) == 0) return f;
    }
  }
  return QStringLiteral("JetBrainsMono Nerd Font");
}

QStringList SystemCore::listThemes(const QString& repoThemesDir, const QString& userThemesDir) const {
  QStringList out;
  QSet<QString> seen;
  for (const QString& dirPath : {repoThemesDir, userThemesDir}) {
    if (dirPath.isEmpty()) continue;
    QDir dir(dirPath);
    if (!dir.exists()) continue;
    const QStringList subs = dir.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
    for (const QString& slug : subs) {
      if (seen.contains(slug)) continue;
      if (QFileInfo::exists(dirPath + QLatin1Char('/') + slug + QStringLiteral("/colors.toml"))) {
        seen.insert(slug);
        out.append(slug);
      }
    }
  }
  return out;
}

bool SystemCore::pathExists(const QString& path) const {
  if (path.isEmpty()) return false;
  const QByteArray p = QFile::encodeName(path);
  return ::access(p.constData(), F_OK) == 0;
}

bool SystemCore::ensureDir(const QString& path) const {
  if (path.isEmpty()) return false;
  return QDir().mkpath(path);
}

QString SystemCore::readFileText(const QString& path) const {
  QFile f(path);
  if (!f.open(QIODevice::ReadOnly)) return {};
  return QString::fromUtf8(f.readAll());
}

bool SystemCore::writeFileAtomic(const QString& path, const QString& content) const {
  if (path.isEmpty()) return false;
  QFileInfo fi(path);
  QDir().mkpath(fi.absolutePath());
  QSaveFile out(path);
  if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate)) return false;
  out.write(content.toUtf8());
  return out.commit();
}

bool SystemCore::deleteFileIfExists(const QString& path) const {
  if (path.isEmpty()) return false;
  if (!QFileInfo::exists(path)) return true;
  return QFile::remove(path);
}

QString SystemCore::resolveThemeDir(const QString& repoThemesDir,
                                    const QString& userThemesDir,
                                    const QString& themeName) const {
  const QString name = themeName.trimmed();
  if (name.isEmpty()) return {};
  const QStringList roots = {userThemesDir, repoThemesDir};
  for (const QString& dirPath : roots) {
    if (dirPath.isEmpty()) continue;
    const QString candidate = dirPath + QLatin1Char('/') + name;
    if (QFileInfo::exists(candidate + QStringLiteral("/colors.toml"))) {
      return candidate;
    }
  }
  return {};
}

QVariantMap SystemCore::loadThemeBaseValues(const QString& repoThemesDir,
                                            const QString& userThemesDir,
                                            const QString& themeName) const {
  QVariantMap out = {
    {QStringLiteral("roles.heading"), QStringLiteral("JetBrainsMono Nerd Font")},
    {QStringLiteral("roles.body"), QStringLiteral("JetBrainsMono Nerd Font")},
    {QStringLiteral("roles.mono"), QStringLiteral("JetBrainsMono Nerd Font")},
    {QStringLiteral("roles.clock"), QStringLiteral("JetBrainsMono Nerd Font")},
    {QStringLiteral("apps.terminal"), QStringLiteral("JetBrainsMono Nerd Font")},
    {QStringLiteral("apps.gtk"), QStringLiteral("JetBrainsMono Nerd Font")},
  };
  const QString themeDir = resolveThemeDir(repoThemesDir, userThemesDir, themeName);
  if (themeDir.isEmpty()) return out;

  const QString fontsRaw = readFileText(themeDir + QStringLiteral("/fonts.toml"));
  if (!fontsRaw.isEmpty()) {
    const QVariantMap fp = parseShellToml(fontsRaw);
    for (auto it = fp.constBegin(); it != fp.constEnd(); ++it) {
      if ((it.key().startsWith(QStringLiteral("roles.")) || it.key().startsWith(QStringLiteral("apps."))) &&
          !it.value().toString().trimmed().isEmpty()) {
        out.insert(it.key(), it.value().toString().trimmed());
      }
    }
  }

  const QString defaultsRaw = readFileText(themeDir + QStringLiteral("/defaults.toml"));
  if (!defaultsRaw.isEmpty()) {
    const QVariantMap dp = parseShellToml(defaultsRaw);
    for (auto it = dp.constBegin(); it != dp.constEnd(); ++it) {
      out.insert(it.key(), it.value());
    }
  }
  return out;
}

bool SystemCore::migrateLegacySettings(const QString& hvConfigDir,
                                       const QString& activeTheme) const {
  if (hvConfigDir.isEmpty()) return false;
  const QString legacyShellPath = hvConfigDir + QStringLiteral("/shell.toml");
  const QString legacyHyprPath = hvConfigDir + QStringLiteral("/hypr-overrides.lua");
  const QString globalShellPath = hvConfigDir + QStringLiteral("/global-shell.toml");
  const QString globalHyprPath = hvConfigDir + QStringLiteral("/hypr-global.lua");
  const QString themeName = activeTheme.trimmed().isEmpty() ? QStringLiteral("monochrome") : activeTheme.trimmed();
  const QString themeOvDir = hvConfigDir + QStringLiteral("/theme-overrides/") + themeName;
  const QString themeTomlPath = themeOvDir + QStringLiteral("/theme.toml");
  const QString themeFontsPath = themeOvDir + QStringLiteral("/fonts.toml");

  bool migrated = false;

  QVariantMap globalShell = pathExists(globalShellPath) ? parseShellToml(readFileText(globalShellPath)) : QVariantMap{};
  QVariantMap themeShell = pathExists(themeTomlPath) ? parseShellToml(readFileText(themeTomlPath)) : QVariantMap{};
  QVariantMap themeFonts = pathExists(themeFontsPath) ? parseShellToml(readFileText(themeFontsPath)) : QVariantMap{};

  if (pathExists(legacyShellPath)) {
    const QVariantMap legacyMap = parseShellToml(readFileText(legacyShellPath));
    bool touchedGlobal = false;
    bool touchedTheme = false;
    bool touchedFonts = false;
    for (auto it = legacyMap.constBegin(); it != legacyMap.constEnd(); ++it) {
      const QString& k = it.key();
      if (isRemovedFontOverrideKey(k)) continue;
      if (k == QStringLiteral("font.family")) {
        const QString fam = it.value().toString().trimmed();
        if (!fam.isEmpty()) {
          if (!themeFonts.contains(QStringLiteral("roles.heading"))) {
            themeFonts.insert(QStringLiteral("roles.heading"), fam);
            touchedFonts = true;
          }
          if (!themeFonts.contains(QStringLiteral("roles.body"))) {
            themeFonts.insert(QStringLiteral("roles.body"), fam);
            touchedFonts = true;
          }
          if (!themeFonts.contains(QStringLiteral("roles.mono"))) {
            themeFonts.insert(QStringLiteral("roles.mono"), fam);
            touchedFonts = true;
          }
          if (!themeFonts.contains(QStringLiteral("roles.clock"))) {
            themeFonts.insert(QStringLiteral("roles.clock"), fam);
            touchedFonts = true;
          }
        }
        continue;
      }
      if (isGlobalShellKey(k)) {
        if (!globalShell.contains(k)) {
          globalShell.insert(k, it.value());
          touchedGlobal = true;
        }
      } else {
        if (!themeShell.contains(k)) {
          themeShell.insert(k, it.value());
          touchedTheme = true;
        }
      }
    }
    bool ok = true;
    if (touchedGlobal && !pathExists(globalShellPath)) {
      ok = ok && writeFileAtomic(globalShellPath, renderShellToml(globalShell));
    }
    if (touchedFonts) {
      ok = ok && writeFileAtomic(themeFontsPath, renderShellToml(themeFonts));
    }
    if (touchedTheme) {
      ok = ok && writeFileAtomic(themeTomlPath, renderShellToml(themeShell));
    }
    if (ok) {
      QFile::remove(legacyShellPath + QStringLiteral(".legacy-bak"));
      QFile::rename(legacyShellPath, legacyShellPath + QStringLiteral(".legacy-bak"));
      migrated = true;
    }
  }

  if (pathExists(legacyHyprPath)) {
    const QVariantMap legacyHypr = parseHyprOverrides(readFileText(legacyHyprPath));
    const QVariantMap themeDefs = defaultHyprTheme();
    const QVariantMap globVals = normalizeHyprGlobalMap(legacyHypr, defaultHyprGlobal());
    bool ok = true;
    if (!pathExists(globalHyprPath)) {
      ok = ok && writeFileAtomic(globalHyprPath, renderHyprGlobal(globVals));
    }
    bool touchedTheme = false;
    for (auto it = themeDefs.constBegin(); it != themeDefs.constEnd(); ++it) {
      const QVariant legacyVal = legacyHypr.value(it.key());
      if (legacyVal != it.value()) {
        const QString tk = QStringLiteral("hyprland.") + it.key();
        if (!themeShell.contains(tk)) {
          themeShell.insert(tk, legacyVal);
          touchedTheme = true;
        }
      }
    }
    if (touchedTheme) {
      ok = ok && writeFileAtomic(themeTomlPath, renderShellToml(themeShell));
    }
    if (ok) {
      QFile::remove(legacyHyprPath + QStringLiteral(".legacy-bak"));
      QFile::rename(legacyHyprPath, legacyHyprPath + QStringLiteral(".legacy-bak"));
      migrated = true;
    }
  }

  return migrated;
}

QVariantMap SystemCore::parseShellToml(const QString& raw) const {
  QVariantMap parsed;
  if (raw.isEmpty()) return parsed;

  static const QRegularExpression secRe(QStringLiteral("^\\[([A-Za-z0-9_.-]+)\\]\\s*(?:#.*)?$"));
  static const QRegularExpression dquoteRe(QStringLiteral("^([A-Za-z0-9_-]+)\\s*=\\s*\"((?:[^\"\\\\]|\\\\.)*)\"\\s*(?:#.*)?$"));
  static const QRegularExpression squoteRe(QStringLiteral("^([A-Za-z0-9_-]+)\\s*=\\s*'([^']*)'\\s*(?:#.*)?$"));
  static const QRegularExpression numRe(QStringLiteral("^([A-Za-z0-9_-]+)\\s*=\\s*(-?\\d+(?:\\.\\d+)?)\\s*(?:#.*)?$"));
  static const QRegularExpression widthRe(QStringLiteral("^([A-Za-z0-9_-]+)\\s*=\\s*(-?\\d+(?:\\.\\d+)?(?:\\s+-?\\d+(?:\\.\\d+)?){1,3})\\s*(?:#.*)?$"));
  static const QRegularExpression bareRe(QStringLiteral("^([A-Za-z0-9_-]+)\\s*=\\s*([A-Za-z][A-Za-z0-9_-]*)\\s*(?:#.*)?$"));

  QString section;
  const QStringList lines = raw.split(QLatin1Char('\n'));
  for (const QString& rawLine : lines) {
    const QString line = rawLine.trimmed();
    if (line.isEmpty() || line.startsWith(QLatin1Char('#'))) continue;
    const QRegularExpressionMatch sm = secRe.match(line);
    if (sm.hasMatch()) {
      section = sm.captured(1);
      continue;
    }
    if (section.isEmpty()) continue;

    QRegularExpressionMatch m = dquoteRe.match(line);
    if (m.hasMatch()) {
      const QString rawVal = m.captured(2);
      QString val;
      val.reserve(rawVal.size());
      for (int idx = 0; idx < rawVal.size(); ++idx) {
        const QChar ch = rawVal.at(idx);
        if (ch == QLatin1Char('\\') && idx + 1 < rawVal.size()) {
          val.append(rawVal.at(++idx));
        } else {
          val.append(ch);
        }
      }
      parsed.insert(section + QLatin1Char('.') + m.captured(1), val);
      continue;
    }

    m = squoteRe.match(line);
    if (!m.hasMatch()) m = numRe.match(line);
    if (!m.hasMatch()) m = widthRe.match(line);
    if (!m.hasMatch()) m = bareRe.match(line);
    if (m.hasMatch()) {
      parsed.insert(section + QLatin1Char('.') + m.captured(1), m.captured(2));
    }
  }
  return parsed;
}

QString SystemCore::renderShellToml(const QVariantMap& values) const {
  static const QStringList order = {
    QStringLiteral("ui"), QStringLiteral("roles"), QStringLiteral("apps"), QStringLiteral("font"),
    QStringLiteral("spacing"), QStringLiteral("corner"), QStringLiteral("effects"),
    QStringLiteral("bar"), QStringLiteral("panels"), QStringLiteral("launcher"), QStringLiteral("screensaver"), QStringLiteral("hyprland")
  };

  QMap<QString, QList<QPair<QString, QString>>> sections;
  for (auto it = values.constBegin(); it != values.constEnd(); ++it) {
    const QVariant val = it.value();
    if (!val.isValid() || val.isNull() || val.toString().trimmed().isEmpty()) continue;
    const int dot = it.key().indexOf(QLatin1Char('.'));
    if (dot <= 0 || dot == it.key().size() - 1) continue;
    const QString sec = it.key().left(dot);
    const QString key = it.key().mid(dot + 1);
    sections[sec].append({key, formatTomlScalar(val)});
  }

  if (sections.isEmpty()) {
    return QStringLiteral("# HyprVibe user overrides (managed by Settings GUI)\n");
  }

  QStringList allSections = sections.keys();
  std::sort(allSections.begin(), allSections.end(), [&](const QString& a, const QString& b) {
    const int ia = order.indexOf(a);
    const int ib = order.indexOf(b);
    if (ia >= 0 && ib >= 0) return ia < ib;
    if (ia >= 0) return true;
    if (ib >= 0) return false;
    return a < b;
  });

  QStringList lines = {QStringLiteral("# HyprVibe user overrides (managed by Settings GUI)"), QString()};
  for (const QString& sec : allSections) {
    lines.append(QLatin1Char('[') + sec + QLatin1Char(']'));
    auto& pairs = sections[sec];
    std::sort(pairs.begin(), pairs.end(), [](const auto& x, const auto& y) { return x.first < y.first; });
    for (const auto& kv : pairs) {
      lines.append(kv.first + QStringLiteral(" = ") + kv.second);
    }
    lines.append(QString());
  }
  return lines.join(QLatin1Char('\n'));
}

QVariantMap SystemCore::defaultHyprTheme() const {
  return {
    {QStringLiteral("active_opacity"), 1.0},
    {QStringLiteral("inactive_opacity"), 0.8},
    {QStringLiteral("blur_enabled"), true},
    {QStringLiteral("blur_size"), 6},
    {QStringLiteral("blur_passes"), 2},
    {QStringLiteral("shadow_enabled"), true}
  };
}

QVariantMap SystemCore::defaultHyprGlobal() const {
  return {
    {QStringLiteral("animations_enabled"), true},
    {QStringLiteral("follow_mouse"), 1},
    {QStringLiteral("natural_scroll"), true},
    {QStringLiteral("vrr"), 2},
    {QStringLiteral("monitor_scale"), 0.0},
    {QStringLiteral("gaps_in"), 3},
    {QStringLiteral("gaps_out"), 5},
    {QStringLiteral("border_size"), 2},
    {QStringLiteral("rounding"), 0}
  };
}

QVariantMap SystemCore::normalizeHyprTheme(const QVariantMap& raw) const {
  return normalizeHyprThemeMap(raw, defaultHyprTheme());
}

QVariantMap SystemCore::defaultHyprOverrides() const {
  QVariantMap merged = defaultHyprTheme();
  const QVariantMap glob = defaultHyprGlobal();
  for (auto it = glob.constBegin(); it != glob.constEnd(); ++it) {
    merged.insert(it.key(), it.value());
  }
  return merged;
}

QVariantMap SystemCore::parseHyprGlobal(const QString& raw) const {
  const QVariantMap def = defaultHyprGlobal();
  static const QRegularExpression metaRe(QStringLiteral("^--\\s*hyprvibe-settings:\\s*(\\{[^\\n]*\\})"), QRegularExpression::MultilineOption);
  const QRegularExpressionMatch m = metaRe.match(raw);
  if (m.hasMatch()) {
    const QJsonDocument doc = QJsonDocument::fromJson(m.captured(1).toUtf8());
    if (doc.isObject()) {
      return normalizeHyprGlobalMap(doc.object().toVariantMap(), def);
    }
  }
  return def;
}

QString SystemCore::renderHyprGlobal(const QVariantMap& rawState) const {
  const QVariantMap s = normalizeHyprGlobalMap(rawState, defaultHyprGlobal());
  const QByteArray jsonMeta = QJsonDocument(QJsonObject::fromVariantMap(s)).toJson(QJsonDocument::Compact);

  QStringList lines = {
    QStringLiteral("-- Auto-generated by HyprVibe Settings GUI (git-untracked global hardware/input overrides)"),
    QStringLiteral("-- hyprvibe-settings: ") + QString::fromUtf8(jsonMeta),
    QStringLiteral("hl.config({"),
    QStringLiteral("\tgeneral = {"),
    QStringLiteral("\t\tgaps_in = ") + QString::number(s.value(QStringLiteral("gaps_in")).toInt()) + QLatin1Char(','),
    QStringLiteral("\t\tgaps_out = ") + QString::number(s.value(QStringLiteral("gaps_out")).toInt()) + QLatin1Char(','),
    QStringLiteral("\t\tborder_size = ") + QString::number(s.value(QStringLiteral("border_size")).toInt()) + QLatin1Char(','),
    QStringLiteral("\t},"),
    QStringLiteral("\tdecoration = {"),
    QStringLiteral("\t\trounding = ") + QString::number(s.value(QStringLiteral("rounding")).toInt()) + QLatin1Char(','),
    QStringLiteral("\t},"),
    QStringLiteral("\tanimations = {"),
    QStringLiteral("\t\tenabled = ") + (s.value(QStringLiteral("animations_enabled")).toBool() ? QStringLiteral("true") : QStringLiteral("false")) + QLatin1Char(','),
    QStringLiteral("\t},"),
    QStringLiteral("\tmisc = {"),
    QStringLiteral("\t\tvrr = ") + QString::number(s.value(QStringLiteral("vrr")).toInt()) + QLatin1Char(','),
    QStringLiteral("\t},"),
    QStringLiteral("\tinput = {"),
    QStringLiteral("\t\tfollow_mouse = ") + QString::number(s.value(QStringLiteral("follow_mouse")).toInt()) + QLatin1Char(','),
    QStringLiteral("\t\ttouchpad = {"),
    QStringLiteral("\t\t\tnatural_scroll = ") + (s.value(QStringLiteral("natural_scroll")).toBool() ? QStringLiteral("true") : QStringLiteral("false")) + QLatin1Char(','),
    QStringLiteral("\t\t},"),
    QStringLiteral("\t},"),
    QStringLiteral("})"),
  };
  appendMonitorScaleLuaLines(lines, s.value(QStringLiteral("monitor_scale")).toDouble());
  lines.append(QString());
  return lines.join(QLatin1Char('\n'));
}

QVariantMap SystemCore::parseHyprOverrides(const QString& raw) const {
  const QVariantMap def = defaultHyprOverrides();
  static const QRegularExpression metaRe(QStringLiteral("^--\\s*hyprvibe-settings:\\s*(\\{[^\\n]*\\})"), QRegularExpression::MultilineOption);
  const QRegularExpressionMatch m = metaRe.match(raw);
  if (m.hasMatch()) {
    const QJsonDocument doc = QJsonDocument::fromJson(m.captured(1).toUtf8());
    if (doc.isObject()) {
      return normalizeHyprMap(doc.object().toVariantMap(), def);
    }
  }
  return def;
}

QString SystemCore::renderHyprOverrides(const QVariantMap& rawState) const {
  const QVariantMap s = normalizeHyprMap(rawState, defaultHyprOverrides());
  const QByteArray jsonMeta = QJsonDocument(QJsonObject::fromVariantMap(s)).toJson(QJsonDocument::Compact);

  QStringList lines = {
    QStringLiteral("-- Auto-generated by HyprVibe Settings GUI (git-untracked user overrides)"),
    QStringLiteral("-- hyprvibe-settings: ") + QString::fromUtf8(jsonMeta),
    QStringLiteral("hl.config({"),
    QStringLiteral("\tgeneral = {"),
    QStringLiteral("\t\tgaps_in = ") + QString::number(s.value(QStringLiteral("gaps_in")).toInt()) + QLatin1Char(','),
    QStringLiteral("\t\tgaps_out = ") + QString::number(s.value(QStringLiteral("gaps_out")).toInt()) + QLatin1Char(','),
    QStringLiteral("\t\tborder_size = ") + QString::number(s.value(QStringLiteral("border_size")).toInt()) + QLatin1Char(','),
    QStringLiteral("\t},"),
    QStringLiteral("\tdecoration = {"),
    QStringLiteral("\t\trounding = ") + QString::number(s.value(QStringLiteral("rounding")).toInt()) + QLatin1Char(','),
    QStringLiteral("\t\tactive_opacity = ") + QString::number(s.value(QStringLiteral("active_opacity")).toDouble(), 'f', 2) + QLatin1Char(','),
    QStringLiteral("\t\tinactive_opacity = ") + QString::number(s.value(QStringLiteral("inactive_opacity")).toDouble(), 'f', 2) + QLatin1Char(','),
    QStringLiteral("\t\tblur = {"),
    QStringLiteral("\t\t\tenabled = ") + (s.value(QStringLiteral("blur_enabled")).toBool() ? QStringLiteral("true") : QStringLiteral("false")) + QLatin1Char(','),
    QStringLiteral("\t\t\tsize = ") + QString::number(s.value(QStringLiteral("blur_size")).toInt()) + QLatin1Char(','),
    QStringLiteral("\t\t\tpasses = ") + QString::number(s.value(QStringLiteral("blur_passes")).toInt()) + QLatin1Char(','),
    QStringLiteral("\t\t},"),
    QStringLiteral("\t\tshadow = {"),
    QStringLiteral("\t\t\tenabled = ") + (s.value(QStringLiteral("shadow_enabled")).toBool() ? QStringLiteral("true") : QStringLiteral("false")) + QLatin1Char(','),
    QStringLiteral("\t\t},"),
    QStringLiteral("\t},"),
    QStringLiteral("\tanimations = {"),
    QStringLiteral("\t\tenabled = ") + (s.value(QStringLiteral("animations_enabled")).toBool() ? QStringLiteral("true") : QStringLiteral("false")) + QLatin1Char(','),
    QStringLiteral("\t},"),
    QStringLiteral("\tmisc = {"),
    QStringLiteral("\t\tvrr = ") + QString::number(s.value(QStringLiteral("vrr")).toInt()) + QLatin1Char(','),
    QStringLiteral("\t},"),
    QStringLiteral("\tinput = {"),
    QStringLiteral("\t\tfollow_mouse = ") + QString::number(s.value(QStringLiteral("follow_mouse")).toInt()) + QLatin1Char(','),
    QStringLiteral("\t\ttouchpad = {"),
    QStringLiteral("\t\t\tnatural_scroll = ") + (s.value(QStringLiteral("natural_scroll")).toBool() ? QStringLiteral("true") : QStringLiteral("false")) + QLatin1Char(','),
    QStringLiteral("\t\t},"),
    QStringLiteral("\t},"),
    QStringLiteral("})"),
  };
  appendMonitorScaleLuaLines(lines, s.value(QStringLiteral("monitor_scale")).toDouble());
  lines.append(QString());
  return lines.join(QLatin1Char('\n'));
}

bool SystemCore::layoutHasWidget(const QVariantMap& layout, const QString& region, const QString& widgetId) const {
  const QVariantList list = layout.value(region).toList();
  for (const QVariant& entry : list) {
    if (entryIdOf(entry) == widgetId) return true;
  }
  return false;
}

QVariantMap SystemCore::toggleBarWidget(const QVariantMap& layout, const QString& region, const QString& widgetId, bool enabled) const {
  QVariantMap next = layout;
  QVariantList list = next.value(region).toList();
  int existsAt = -1;
  for (int i = 0; i < list.size(); ++i) {
    if (entryIdOf(list[i]) == widgetId) {
      existsAt = i;
      break;
    }
  }
  if (enabled && existsAt < 0) {
    list.append(QVariantMap{{QStringLiteral("id"), widgetId}});
  } else if (!enabled && existsAt >= 0) {
    list.removeAt(existsAt);
  }
  next.insert(region, list);
  return next;
}

QVariantMap SystemCore::moveBarWidget(const QVariantMap& layout, const QString& region, int fromIndex, int toIndex) const {
  QVariantMap next = layout;
  QVariantList list = next.value(region).toList();
  if (fromIndex >= 0 && fromIndex < list.size() && toIndex >= 0 && toIndex < list.size() && fromIndex != toIndex) {
    list.move(fromIndex, toIndex);
    next.insert(region, list);
  }
  return next;
}
