#include "ConfigCodec.hpp"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMap>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <algorithm>
#include <cmath>
#include <sys/stat.h>
#include <unistd.h>

namespace {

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

bool hyprBoolVal(const QVariantMap& s, const QVariantMap& def, const char* key) {
  if (!s.contains(QLatin1String(key))) return def.value(QLatin1String(key)).toBool();
  const QVariant val = s.value(QLatin1String(key));
  if (val.typeId() == QMetaType::QString) {
    const QString low = val.toString().trimmed().toLower();
    return low == QStringLiteral("true") || low == QStringLiteral("1") || low == QStringLiteral("yes");
  }
  return val.toBool();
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

void appendMonitorScaleLuaLines(QStringList& lines, double mScale) {
  if (mScale <= 0.0) return;
  const QString scaleLit = QString::number(mScale, 'f', 2);
  lines.append({
    QStringLiteral("if type(hyprvibe_apply_monitor_scale) == \"function\" then"),
    QStringLiteral("\thyprvibe_apply_monitor_scale(") + scaleLit + QStringLiteral(")"),
    QStringLiteral("else"),
    QStringLiteral("\thl.monitor({ output = \"\", mode = \"preferred\", position = \"auto\", scale = ") + scaleLit + QStringLiteral(" })"),
    QStringLiteral("end"),
  });
}

QVariantMap builtinFallbackDefaults() {
  return {
    {QStringLiteral("fonts.family"), QStringLiteral("JetBrainsMono Nerd Font")},
    {QStringLiteral("sizes.heading"), QStringLiteral("18")},
    {QStringLiteral("sizes.body"), QStringLiteral("15")},
    {QStringLiteral("sizes.mono"), QStringLiteral("15")},
    {QStringLiteral("sizes.clock"), QStringLiteral("16")},
    {QStringLiteral("sizes.terminal"), QStringLiteral("13")},
    {QStringLiteral("sizes.gtk"), QStringLiteral("12")},
    {QStringLiteral("desktop.icon-pack"), QStringLiteral("Flat-Remix-Grey-Dark")},
    {QStringLiteral("desktop.icon-fallback"), QStringLiteral("Adwaita")},
    {QStringLiteral("desktop.cursor-theme"), QStringLiteral("Simp1e")},
    {QStringLiteral("desktop.cursor-size"), QStringLiteral("26")},
    {QStringLiteral("surfaces.bar-transparent"), QStringLiteral("false")},
    {QStringLiteral("surfaces.panels-alpha"), QStringLiteral("0.85")},
    {QStringLiteral("surfaces.launcher-alpha"), QStringLiteral("0.85")},
    {QStringLiteral("surfaces.polkit-alpha"), QStringLiteral("0.85")},
    {QStringLiteral("effects.enabled"), QStringLiteral("false")},
    {QStringLiteral("effects.bar-glitch"), QStringLiteral("none")},
    {QStringLiteral("hypr-global.gaps-in"), QStringLiteral("3")},
    {QStringLiteral("hypr-global.gaps-out"), QStringLiteral("5")},
    {QStringLiteral("hypr-global.border-size"), QStringLiteral("2")},
    {QStringLiteral("hypr-global.rounding"), QStringLiteral("0")},
    {QStringLiteral("hypr-global.animations-enabled"), QStringLiteral("true")},
    {QStringLiteral("hypr-global.follow-mouse"), QStringLiteral("1")},
    {QStringLiteral("hypr-global.natural-scroll"), QStringLiteral("true")},
    {QStringLiteral("hypr-global.vrr"), QStringLiteral("2")},
    {QStringLiteral("hypr-global.monitor-scale"), QStringLiteral("0.0")},
    {QStringLiteral("hypr-theme.active-opacity"), QStringLiteral("1.0")},
    {QStringLiteral("hypr-theme.inactive-opacity"), QStringLiteral("0.85")},
    {QStringLiteral("hypr-theme.blur-enabled"), QStringLiteral("true")},
    {QStringLiteral("hypr-theme.blur-size"), QStringLiteral("6")},
    {QStringLiteral("hypr-theme.blur-passes"), QStringLiteral("2")},
    {QStringLiteral("hypr-theme.shadow-enabled"), QStringLiteral("true")},
    {QStringLiteral("scope-keys.surfaces"), QStringLiteral("bar.transparent,panels.background-alpha,launcher.background-alpha,polkit.background-alpha")},
    {QStringLiteral("scope-keys.hyprland"), QStringLiteral("effects.enabled,effects.bar-glitch,hyprland.*")},
  };
}

}  // namespace

void ConfigCodec::clearCache() const {
  m_defaultsCached = false;
  m_cachedDefaultsEnvPath.clear();
  m_cachedDefaultsHomeDir.clear();
  m_cachedDefaultsStateHome.clear();
  m_cachedDefaultsNativePath.clear();
  m_cachedDefaultsMtimeSec = 0;
  m_cachedDefaultsMtimeNsec = 0;
  m_cachedDefaultsSize = -1;
  m_cachedDefaultsDev = 0;
  m_cachedDefaultsIno = 0;
  m_cachedDefaults.clear();
}

QVariantMap ConfigCodec::canonicalDefaults() const {
  const QString envPath = qEnvironmentVariable("HYPRVIBE_DEFAULTS_TOML").trimmed();
  QString homeDir;
  QString stateHome;
  if (envPath.isEmpty()) {
    homeDir = QDir::homePath();
    stateHome = qEnvironmentVariable("XDG_STATE_HOME").trimmed();
    if (stateHome.isEmpty()) stateHome = homeDir + QStringLiteral("/.local/state");
  }

  if (m_defaultsCached && m_cachedDefaultsEnvPath == envPath &&
      ( !envPath.isEmpty() || (m_cachedDefaultsHomeDir == homeDir && m_cachedDefaultsStateHome == stateHome) ) &&
      !m_cachedDefaultsNativePath.isEmpty()) {
    struct stat st{};
    if (::stat(m_cachedDefaultsNativePath.constData(), &st) == 0 &&
        static_cast<int64_t>(st.st_mtim.tv_sec) == m_cachedDefaultsMtimeSec &&
        static_cast<int64_t>(st.st_mtim.tv_nsec) == m_cachedDefaultsMtimeNsec &&
        static_cast<int64_t>(st.st_size) == m_cachedDefaultsSize &&
        static_cast<uint64_t>(st.st_dev) == m_cachedDefaultsDev &&
        static_cast<uint64_t>(st.st_ino) == m_cachedDefaultsIno) {
      return m_cachedDefaults;
    }
  }

  QVariantMap out = builtinFallbackDefaults();
  QStringList candidates;

  if (!envPath.isEmpty()) {
    candidates.append(envPath);
  } else {
    const QString recorded = readFileText(stateHome + QStringLiteral("/hyprvibe/repo.path")).trimmed();
    if (!recorded.isEmpty()) {
      candidates.append(recorded + QStringLiteral("/templates/defaults.toml"));
    }
    candidates.append(homeDir + QStringLiteral("/hyprvibe/templates/defaults.toml"));
    candidates.append(homeDir + QStringLiteral("/.local/share/hyprvibe/templates/defaults.toml"));
#ifdef HYPRVIBE_SOURCE_DEFAULTS_PATH
    candidates.append(QStringLiteral(HYPRVIBE_SOURCE_DEFAULTS_PATH));
#endif
  }

  QByteArray loadedNativePath;
  struct stat loadedStat{};
  bool loadedFromFile = false;

  for (const QString& cand : candidates) {
    if (cand.isEmpty()) continue;
    const QByteArray native = QFile::encodeName(cand);
    struct stat st{};
    if (::stat(native.constData(), &st) != 0) continue;
    const QString raw = readFileText(cand);
    if (raw.isEmpty()) continue;
    const QVariantMap parsed = parseShellToml(raw);
    for (auto it = parsed.constBegin(); it != parsed.constEnd(); ++it) {
      if (!it.value().toString().trimmed().isEmpty()) {
        out.insert(it.key(), it.value());
      }
    }
    loadedNativePath = native;
    loadedStat = st;
    loadedFromFile = true;
    break;
  }

  ++m_defaultsLoadCount;
  if (loadedFromFile) {
    m_defaultsCached = true;
    m_cachedDefaultsEnvPath = envPath;
    m_cachedDefaultsHomeDir = homeDir;
    m_cachedDefaultsStateHome = stateHome;
    m_cachedDefaultsNativePath = loadedNativePath;
    m_cachedDefaultsMtimeSec = static_cast<int64_t>(loadedStat.st_mtim.tv_sec);
    m_cachedDefaultsMtimeNsec = static_cast<int64_t>(loadedStat.st_mtim.tv_nsec);
    m_cachedDefaultsSize = static_cast<int64_t>(loadedStat.st_size);
    m_cachedDefaultsDev = static_cast<uint64_t>(loadedStat.st_dev);
    m_cachedDefaultsIno = static_cast<uint64_t>(loadedStat.st_ino);
    m_cachedDefaults = out;
  } else {
    clearCache();
  }
  return out;
}

QVariantMap ConfigCodec::defaultFontSizes() const {
  const QVariantMap d = canonicalDefaults();
  return {
    {QStringLiteral("sizes.heading"), d.value(QStringLiteral("sizes.heading"), QStringLiteral("18")).toString()},
    {QStringLiteral("sizes.body"), d.value(QStringLiteral("sizes.body"), QStringLiteral("15")).toString()},
    {QStringLiteral("sizes.mono"), d.value(QStringLiteral("sizes.mono"), QStringLiteral("15")).toString()},
    {QStringLiteral("sizes.clock"), d.value(QStringLiteral("sizes.clock"), QStringLiteral("16")).toString()},
    {QStringLiteral("sizes.terminal"), d.value(QStringLiteral("sizes.terminal"), QStringLiteral("13")).toString()},
    {QStringLiteral("sizes.gtk"), d.value(QStringLiteral("sizes.gtk"), QStringLiteral("12")).toString()},
  };
}

QVariantMap ConfigCodec::defaultHyprTheme() const {
  const QVariantMap d = canonicalDefaults();
  return {
    {QStringLiteral("active_opacity"), d.value(QStringLiteral("hypr-theme.active-opacity"), 1.0).toDouble()},
    {QStringLiteral("inactive_opacity"), d.value(QStringLiteral("hypr-theme.inactive-opacity"), 0.85).toDouble()},
    {QStringLiteral("blur_enabled"), d.value(QStringLiteral("hypr-theme.blur-enabled"), true).toBool()},
    {QStringLiteral("blur_size"), d.value(QStringLiteral("hypr-theme.blur-size"), 6).toInt()},
    {QStringLiteral("blur_passes"), d.value(QStringLiteral("hypr-theme.blur-passes"), 2).toInt()},
    {QStringLiteral("shadow_enabled"), d.value(QStringLiteral("hypr-theme.shadow-enabled"), true).toBool()},
  };
}

QVariantMap ConfigCodec::defaultHyprGlobal() const {
  const QVariantMap d = canonicalDefaults();
  return {
    {QStringLiteral("animations_enabled"), d.value(QStringLiteral("hypr-global.animations-enabled"), true).toBool()},
    {QStringLiteral("follow_mouse"), d.value(QStringLiteral("hypr-global.follow-mouse"), 1).toInt()},
    {QStringLiteral("natural_scroll"), d.value(QStringLiteral("hypr-global.natural-scroll"), true).toBool()},
    {QStringLiteral("vrr"), d.value(QStringLiteral("hypr-global.vrr"), 2).toInt()},
    {QStringLiteral("monitor_scale"), d.value(QStringLiteral("hypr-global.monitor-scale"), 0.0).toDouble()},
    {QStringLiteral("gaps_in"), d.value(QStringLiteral("hypr-global.gaps-in"), 3).toInt()},
    {QStringLiteral("gaps_out"), d.value(QStringLiteral("hypr-global.gaps-out"), 5).toInt()},
    {QStringLiteral("border_size"), d.value(QStringLiteral("hypr-global.border-size"), 2).toInt()},
    {QStringLiteral("rounding"), d.value(QStringLiteral("hypr-global.rounding"), 0).toInt()},
  };
}

QVariantMap ConfigCodec::parseHyprGlobal(const QString& raw) const {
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

QString ConfigCodec::renderHyprGlobal(const QVariantMap& rawState) const {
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

QStringList ConfigCodec::listThemes(const QString& repoThemesDir, const QString& userThemesDir) const {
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

bool ConfigCodec::pathExists(const QString& path) const {
  if (path.isEmpty()) return false;
  const QByteArray p = QFile::encodeName(path);
  return ::access(p.constData(), F_OK) == 0;
}

bool ConfigCodec::ensureDir(const QString& path) const {
  if (path.isEmpty()) return false;
  return QDir().mkpath(path);
}

QString ConfigCodec::readFileText(const QString& path) const {
  QFile f(path);
  if (!f.open(QIODevice::ReadOnly)) return {};
  return QString::fromUtf8(f.readAll());
}

bool ConfigCodec::writeFileAtomic(const QString& path, const QString& content) const {
  if (path.isEmpty()) return false;
  QFileInfo fi(path);
  QDir().mkpath(fi.absolutePath());
  QSaveFile out(path);
  if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate)) return false;
  out.write(content.toUtf8());
  return out.commit();
}

bool ConfigCodec::deleteFileIfExists(const QString& path) const {
  if (path.isEmpty()) return false;
  if (!QFileInfo::exists(path)) return true;
  return QFile::remove(path);
}

QString ConfigCodec::resolveThemeDir(const QString& repoThemesDir,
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

QVariantMap ConfigCodec::loadThemeBaseValues(const QString& repoThemesDir,
                                             const QString& userThemesDir,
                                             const QString& themeName) const {
  const QVariantMap canon = canonicalDefaults();
  const QString defFont = canon.value(QStringLiteral("fonts.family"), QStringLiteral("JetBrainsMono Nerd Font")).toString();
  QVariantMap out = {
    {QStringLiteral("roles.heading"), defFont},
    {QStringLiteral("roles.body"), defFont},
    {QStringLiteral("roles.mono"), defFont},
    {QStringLiteral("roles.clock"), defFont},
    {QStringLiteral("apps.terminal"), defFont},
    {QStringLiteral("apps.gtk"), defFont},
  };
  const QVariantMap sizes = defaultFontSizes();
  for (auto it = sizes.constBegin(); it != sizes.constEnd(); ++it) {
    out.insert(it.key(), it.value());
  }
  const QString themeDir = resolveThemeDir(repoThemesDir, userThemesDir, themeName);
  if (themeDir.isEmpty()) return out;

  const QString fontsRaw = readFileText(themeDir + QStringLiteral("/fonts.toml"));
  if (!fontsRaw.isEmpty()) {
    const QVariantMap fp = parseShellToml(fontsRaw);
    for (auto it = fp.constBegin(); it != fp.constEnd(); ++it) {
      if ((it.key().startsWith(QStringLiteral("roles."))
           || it.key().startsWith(QStringLiteral("apps."))
           || it.key().startsWith(QStringLiteral("sizes."))
           || it.key().startsWith(QStringLiteral("weights.")))
          && !it.value().toString().trimmed().isEmpty()) {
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

QVariantMap ConfigCodec::parseShellToml(const QString& raw) const {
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
          const QChar nxt = rawVal.at(++idx);
          if (nxt == QLatin1Char('n')) val.append(QLatin1Char('\n'));
          else if (nxt == QLatin1Char('r')) val.append(QLatin1Char('\r'));
          else if (nxt == QLatin1Char('t')) val.append(QLatin1Char('\t'));
          else val.append(nxt);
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

QString ConfigCodec::renderShellToml(const QVariantMap& values) const {
  static const QStringList order = {
    QStringLiteral("ui"), QStringLiteral("roles"), QStringLiteral("apps"),
    QStringLiteral("sizes"), QStringLiteral("weights"), QStringLiteral("font"),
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
