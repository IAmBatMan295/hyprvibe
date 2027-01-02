#include "AssetPreviewEngine.hpp"
#include "ConfigCodec.hpp"

#include <QBuffer>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QIcon>
#include <QImage>
#include <QRegularExpression>
#include <QSet>
#include <QtEndian>
#include <algorithm>
#include <cmath>
#include <cstring>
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

bool readLe32(const QByteArray& data, qsizetype offset, uint32_t& out) {
  if (offset < 0 || offset + 4 > data.size()) return false;
  uint32_t raw = 0;
  std::memcpy(&raw, data.constData() + offset, 4);
  out = qFromLittleEndian(raw);
  return true;
}

QString decodeXCursorToPngDataUri(const QString& filePath, int targetSize = 32) {
  QFile f(filePath);
  if (!f.open(QIODevice::ReadOnly)) return {};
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

QString findCursorFileInTheme(const QString& themeDir, const char* const* names) {
  const QString curDir = themeDir + QStringLiteral("/cursors");
  for (int i = 0; names[i] != nullptr; ++i) {
    const QString cand = curDir + QLatin1Char('/') + QString::fromLatin1(names[i]);
    const QByteArray native = QFile::encodeName(cand);
    if (::access(native.constData(), R_OK) == 0) return cand;
  }
  return {};
}

bool isSelectableCursorTheme(const QString& themeDir, const QString& name) {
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

QString locateCursorThemeDir(const QString& themeName, const QStringList& iconDirs) {
  for (const QString& root : iconDirs) {
    const QString cand = root + QLatin1Char('/') + themeName;
    if (isSelectableCursorTheme(cand, themeName)) {
      return cand;
    }
  }
  return {};
}

}  // namespace

void AssetPreviewEngine::syncCacheDirsKey(const QStringList& iconDirs) const {
  const QString dirsKey = iconDirs.join(QLatin1Char(':'));
  if (m_iconCacheDirsKey != dirsKey) {
    clearIconPreviewCache();
    m_iconCacheDirsKey = dirsKey;
  }
}

const AssetPreviewEngine::ParsedIconIndex& AssetPreviewEngine::cachedIconIndex(const QString& packDir) const {
  const auto it = m_parsedIndexCache.constFind(packDir);
  if (it != m_parsedIndexCache.constEnd()) {
    return it.value();
  }

  ParsedIconIndex res;
  QFile idxFile(packDir + QStringLiteral("/index.theme"));
  if (idxFile.open(QIODevice::ReadOnly)) {
    ++m_indexParseCount;
    const QString idxText = QString::fromUtf8(idxFile.readAll());

    struct SubdirMeta {
      QString rel;
      int score = 9999;
    };
    QHash<QString, SubdirMeta> secMeta;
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
  }
  return m_parsedIndexCache.insert(packDir, std::move(res)).value();
}

bool AssetPreviewEngine::isSelectableIconPack(const QString& packDir, const QString& dirName) const {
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

  const ParsedIconIndex& parsed = cachedIconIndex(packDir);
  if (!parsed.seenHeader) return false;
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

QString AssetPreviewEngine::cachedCursorPngDataUri(const QString& filePath, int targetSize) const {
  const QString key = QString::number(targetSize) + QLatin1Char(':') + filePath;
  const auto it = m_xcursorPngCache.constFind(key);
  if (it != m_xcursorPngCache.constEnd()) {
    return it.value();
  }
  const QString uri = decodeXCursorToPngDataUri(filePath, targetSize);
  m_xcursorPngCache.insert(key, uri);
  return uri;
}

QString AssetPreviewEngine::defaultIconPack(const QString& preferredPack,
                                            const QString& fallbackPack) const {
  const QStringList iconDirs = resolveIconSearchDirs();
  if (hasIconPackInstalled(preferredPack, iconDirs)) {
    return preferredPack;
  }
  return fallbackPack;
}

QString AssetPreviewEngine::syncIconTheme(const ConfigCodec& config,
                                          const QString& iconThemeName,
                                          const QString& stateDirPath,
                                          bool* changedOut) {
  if (changedOut) *changedOut = false;
  const QVariantMap canon = config.canonicalDefaults();
  const QString prefPack = canon.value(QStringLiteral("desktop.icon-pack"), QStringLiteral("Flat-Remix-Grey-Dark")).toString();
  const QString fbPack = canon.value(QStringLiteral("desktop.icon-fallback"), QStringLiteral("Adwaita")).toString();
  const QString homeDir = QDir::homePath();
  const QStringList iconDirs = resolveIconSearchDirs();

  QStringList searchPaths = QIcon::themeSearchPaths();
  for (int i = iconDirs.size() - 1; i >= 0; --i) {
    if (!searchPaths.contains(iconDirs[i])) {
      searchPaths.prepend(iconDirs[i]);
    }
  }
  QIcon::setThemeSearchPaths(searchPaths);
  if (QIcon::fallbackThemeName() != fbPack) {
    QIcon::setFallbackThemeName(fbPack);
  }

  QString cfgHome = qEnvironmentVariable("XDG_CONFIG_HOME").trimmed();
  if (cfgHome.isEmpty()) cfgHome = homeDir + QStringLiteral("/.config");

  QString resolved = iconThemeName.trimmed();
  if (resolved.isEmpty()) {
    const QString globalShellRaw = config.readFileText(cfgHome + QStringLiteral("/hyprvibe/global-shell.toml"));
    if (!globalShellRaw.isEmpty()) {
      const QVariantMap gs = config.parseShellToml(globalShellRaw);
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
    const QString candidate = config.readFileText(iconsFile).trimmed();
    if (!candidate.isEmpty() && hasIconPackInstalled(candidate, iconDirs)) {
      resolved = candidate;
    }
  }

  if (resolved.isEmpty() && hasIconPackInstalled(prefPack, iconDirs)) {
    resolved = prefPack;
  }

  if (resolved.isEmpty()) {
    const QString gtkIni = config.readFileText(cfgHome + QStringLiteral("/gtk-3.0/settings.ini"));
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
    resolved = fbPack;
  }

  if (QIcon::themeName() != resolved) {
    QIcon::setThemeName(resolved);
    if (changedOut) *changedOut = true;
  }
  return resolved;
}

QStringList AssetPreviewEngine::listInstalledIconPacks(const QString& preferredPack,
                                                       const QString& fallbackPack) const {
  const QStringList iconDirs = resolveIconSearchDirs();
  syncCacheDirsKey(iconDirs);
  QSet<QString> seen;
  bool hasDefault = false;
  bool hasFallback = false;
  QStringList others;

  for (const QString& rootDir : iconDirs) {
    QDir dir(rootDir);
    if (!dir.exists()) continue;
    const QStringList entries = dir.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
    for (const QString& name : entries) {
      if (seen.contains(name)) continue;
      if (!isSelectableIconPack(rootDir + QLatin1Char('/') + name, name)) continue;
      seen.insert(name);
      if (name == preferredPack) hasDefault = true;
      else if (name == fallbackPack) hasFallback = true;
      else others.append(name);
    }
  }

  std::sort(others.begin(), others.end(), [](const QString& a, const QString& b) {
    return a.compare(b, Qt::CaseInsensitive) < 0;
  });

  QStringList out;
  if (hasDefault) out.append(preferredPack);
  if (hasFallback && fallbackPack != preferredPack) out.append(fallbackPack);
  out.append(others);
  return out;
}

QVariantList AssetPreviewEngine::listIconPackPickerItems(const QString& currentPack,
                                                         const QString& preferredPack,
                                                         const QString& fallbackPack) const {
  const QStringList packs = listInstalledIconPacks(preferredPack, fallbackPack);
  const QStringList iconDirs = resolveIconSearchDirs();
  const QString cur = currentPack.trimmed();

  QString fallbackFolder;
  for (const QString& fb : {fallbackPack, QStringLiteral("breeze"), QStringLiteral("hicolor")}) {
    fallbackFolder = quickResolveFolderIcon(fb, iconDirs);
    if (!fallbackFolder.isEmpty()) break;
  }

  QVariantList out;
  const QString defPack = defaultIconPack(preferredPack, fallbackPack);
  for (const QString& pack : packs) {
    const bool isActive = (cur.isEmpty() ? pack == defPack : pack == cur);
    QString folderPath = quickResolveFolderIcon(pack, iconDirs);
    QString inheritsSummary;
    for (const QString& root : iconDirs) {
      const QString pdir = root + QLatin1Char('/') + pack;
      if (!QFileInfo::exists(pdir + QStringLiteral("/index.theme"))) continue;
      const ParsedIconIndex& idx = cachedIconIndex(pdir);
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

void AssetPreviewEngine::clearIconPreviewCache() const {
  m_parsedIndexCache.clear();
  m_iconPreviewCache.clear();
  m_cursorPreviewCache.clear();
  m_xcursorPngCache.clear();
  m_themeSubdirsCache.clear();
  m_themeInheritsCache.clear();
  m_iconCacheDirsKey.clear();
}

QVariantList AssetPreviewEngine::resolveIconPackPreview(const QString& packName,
                                                        const QString& preferredPack,
                                                        const QString& fallbackPack) const {
  const QString target = packName.trimmed().isEmpty() ? defaultIconPack(preferredPack, fallbackPack) : packName.trimmed();
  const QStringList iconDirs = resolveIconSearchDirs();
  syncCacheDirsKey(iconDirs);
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
      const ParsedIconIndex& parsed = cachedIconIndex(pdir);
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
  for (const QString& fb : {fallbackPack, QStringLiteral("hicolor")}) {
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

QStringList AssetPreviewEngine::listInstalledCursorThemes(const QString& preferredTheme) const {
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
      if (name == preferredTheme) hasDefault = true;
      else others.append(name);
    }
  }

  std::sort(others.begin(), others.end(), [](const QString& a, const QString& b) {
    return a.compare(b, Qt::CaseInsensitive) < 0;
  });

  QStringList out;
  if (hasDefault) out.append(preferredTheme);
  out.append(others);
  return out;
}

QVariantList AssetPreviewEngine::listCursorThemePickerItems(const QString& currentTheme,
                                                            const QString& preferredTheme) const {
  const QStringList themes = listInstalledCursorThemes(preferredTheme);
  const QStringList iconDirs = resolveIconSearchDirs();
  syncCacheDirsKey(iconDirs);
  const QString cur = currentTheme.trimmed().isEmpty() ? preferredTheme : currentTheme.trimmed();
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
      if (!ptrFile.isEmpty()) previewUri = cachedCursorPngDataUri(ptrFile, 32);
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

QVariantList AssetPreviewEngine::resolveCursorThemePreview(const QString& themeName,
                                                           const QString& preferredTheme) const {
  const QString target = themeName.trimmed().isEmpty() ? preferredTheme : themeName.trimmed();
  const QStringList iconDirs = resolveIconSearchDirs();
  syncCacheDirsKey(iconDirs);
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
      if (!f.isEmpty()) uri = cachedCursorPngDataUri(f, 32);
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
