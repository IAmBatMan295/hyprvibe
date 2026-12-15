#include "SystemCore.hpp"

#include <QDir>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QFile>
#include <QFileInfo>
#include <QFontDatabase>
#include <QIcon>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <algorithm>
#include <arpa/inet.h>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>

namespace {

bool readSmallFile(const QString& path, QByteArray& out) {
  const QByteArray nativePath = QFile::encodeName(path);
  const int fd = ::open(nativePath.constData(), O_RDONLY | O_CLOEXEC);
  if (fd < 0) return false;
  out.clear();
  char buf[4096];
  ssize_t n = 0;
  while ((n = ::read(fd, buf, sizeof(buf))) > 0) {
    out.append(buf, static_cast<qsizetype>(n));
    if (out.size() > 262144) break;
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
  out.insert(QStringLiteral("gaps_in"), clampHyprInt(s, def, "gaps_in", 0, 48));
  out.insert(QStringLiteral("gaps_out"), clampHyprInt(s, def, "gaps_out", 0, 64));
  out.insert(QStringLiteral("border_size"), clampHyprInt(s, def, "border_size", 0, 12));
  out.insert(QStringLiteral("rounding"), clampHyprInt(s, def, "rounding", 0, 32));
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
  return key == QStringLiteral("ui.scale")
      || key == QStringLiteral("launcher.anchor")
      || key == QStringLiteral("launcher.x-offset")
      || key == QStringLiteral("launcher.y-offset")
      || key == QStringLiteral("launcher.matching")
      || key == QStringLiteral("launcher.animation")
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
    QStringLiteral("\tlocal mon_path = (os.getenv(\"HOME\") or \"\") .. \"/.config/hypr/config/monitors.lua\""),
    QStringLiteral("\tlocal f = io.open(mon_path, \"r\")"),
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
  QString dataHome = qEnvironmentVariable("XDG_DATA_HOME").trimmed();
  if (dataHome.isEmpty()) dataHome = homeDir + QStringLiteral("/.local/share");
  const QString userIconsDir = dataHome + QStringLiteral("/icons");

  QStringList searchPaths = QIcon::themeSearchPaths();
  if (!searchPaths.contains(userIconsDir)) {
    searchPaths.prepend(userIconsDir);
    QIcon::setThemeSearchPaths(searchPaths);
  }

  QString resolved = iconThemeName.trimmed();
  if (resolved.isEmpty()) {
    QString stateDir = stateDirPath.trimmed();
    if (stateDir.isEmpty()) {
      QString stateHome = qEnvironmentVariable("XDG_STATE_HOME").trimmed();
      if (stateHome.isEmpty()) stateHome = homeDir + QStringLiteral("/.local/state");
      stateDir = stateHome + QStringLiteral("/hyprvibe/current");
    }
    const QString iconsFile = stateDir + QStringLiteral("/theme/icons.theme");
    resolved = readFileText(iconsFile).trimmed();
  }

  if (resolved.isEmpty()) {
    QString cfgHome = qEnvironmentVariable("XDG_CONFIG_HOME").trimmed();
    if (cfgHome.isEmpty()) cfgHome = homeDir + QStringLiteral("/.config");
    const QString gtkIni = readFileText(cfgHome + QStringLiteral("/gtk-3.0/settings.ini"));
    static const QRegularExpression gtkIconRe(QStringLiteral("^gtk-icon-theme-name\\s*=\\s*([^\\r\\n]+)"),
                                              QRegularExpression::MultilineOption);
    const QRegularExpressionMatch m = gtkIconRe.match(gtkIni);
    if (m.hasMatch()) resolved = m.captured(1).trimmed();
  }

  if (resolved.isEmpty()) {
    resolved = QStringLiteral("YAMIS");
  }

  if (QIcon::themeName() != resolved) {
    QIcon::setThemeName(resolved);
    m_iconThemeGeneration++;
    emit iconThemeChanged();
  }
  return resolved;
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
  QByteArray statRaw;
  if (readSmallFile(pRoot + QStringLiteral("/stat"), statRaw)) {
    const qsizetype nl = statRaw.indexOf('\n');
    const qsizetype lineLen = nl > 0 ? nl : statRaw.size();
    const char* p = statRaw.constData();
    const char* pEnd = p + lineLen;
    if (lineLen >= 4 && std::strncmp(p, "cpu ", 4) == 0) {
      p += 4;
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
      if (count >= 8) {
        uint64_t total = 0;
        for (int i = 0; i < 8; ++i) total += cols[i];
        const uint64_t idleAll = cols[3] + cols[4];
        if (m_prevCpuTotal > 0 && total > m_prevCpuTotal) {
          const double diffTotal = static_cast<double>(total - m_prevCpuTotal);
          const double diffIdle = idleAll >= m_prevCpuIdle ? static_cast<double>(idleAll - m_prevCpuIdle) : 0.0;
          usageRatio = std::clamp((diffTotal - diffIdle) / diffTotal, 0.0, 1.0);
        }
        m_prevCpuTotal = total;
        m_prevCpuIdle = idleAll;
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

bool SystemCore::setBacklightRaw(qint64 raw, const QString& deviceName, const QString& backlightRoot) const {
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

  // Synchronous systemd-logind SetBrightness over system DBus (sub-ms, zero fork race)
  QDBusInterface session(
      QStringLiteral("org.freedesktop.login1"),
      QStringLiteral("/org/freedesktop/login1/session/auto"),
      QStringLiteral("org.freedesktop.login1.Session"),
      QDBusConnection::systemBus());
  if (session.isValid()) {
    const QDBusMessage reply = session.call(
        QStringLiteral("SetBrightness"),
        QStringLiteral("backlight"),
        resolvedName,
        static_cast<quint32>(targetRaw));
    if (reply.type() != QDBusMessage::ErrorMessage) return true;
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
    QLatin1String(" SemBd"), QLatin1String(" Cond"),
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
      QStringLiteral("noto color emoji"),
    };
    if (!kAllowedNoto.contains(low)) return true;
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
    {QStringLiteral("gaps_in"), 3},
    {QStringLiteral("gaps_out"), 5},
    {QStringLiteral("border_size"), 2},
    {QStringLiteral("rounding"), 0},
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
    {QStringLiteral("monitor_scale"), 0.0}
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
