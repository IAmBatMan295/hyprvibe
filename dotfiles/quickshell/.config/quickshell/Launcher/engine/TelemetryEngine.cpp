#include "TelemetryEngine.hpp"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDir>
#include <QFile>
#include <QProcess>
#include <algorithm>
#include <arpa/inet.h>
#include <cerrno>
#include <cmath>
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

uint16_t resolveMpdTcpPort() {
  const QByteArray envPort = qgetenv("HYPRVIBE_MPD_PORT");
  if (!envPort.isEmpty()) {
    bool ok = false;
    const uint p = envPort.toUInt(&ok);
    if (ok && p > 0 && p <= 65535) return static_cast<uint16_t>(p);
  }
  return 6600;
}

}  // namespace

QVariantMap TelemetryEngine::sampleCpu(const QString& procRoot, const QString& sysCpuRoot) {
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

QVariantMap TelemetryEngine::readMemory(const QString& meminfoPath) const {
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

void TelemetryEngine::invalidateBacklightCache() const {
  m_cachedBlRoot.clear();
  m_cachedBlDevice.clear();
  m_cachedBlMaxRaw = 0;
}

bool TelemetryEngine::resolveBacklightDevice(const QString& backlightRoot,
                                             const QString& preferredDevice,
                                             QString& rootOut,
                                             QString& devOut,
                                             qint64& maxRawOut) const {
  rootOut = backlightRoot;
  if (rootOut.isEmpty()) {
    const QByteArray envPath = qgetenv("HYPRVIBE_BACKLIGHT_PATH");
    rootOut = envPath.isEmpty() ? QStringLiteral("/sys/class/backlight") : QString::fromUtf8(envPath);
  }

  if (!m_cachedBlDevice.isEmpty() && m_cachedBlMaxRaw > 0 && m_cachedBlRoot == rootOut &&
      (preferredDevice.isEmpty() || preferredDevice == m_cachedBlDevice)) {
    devOut = m_cachedBlDevice;
    maxRawOut = m_cachedBlMaxRaw;
    return true;
  }

  QDir dir(rootOut);
  if (!dir.exists()) return false;

  const QStringList entries = dir.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
  QString resolvedName;
  qint64 maxVal = 0;
  for (const QString& name : entries) {
    if (!preferredDevice.isEmpty() && name != preferredDevice) continue;
    const QString devDir = rootOut + QLatin1Char('/') + name;
    if (readInt64File(devDir + QStringLiteral("/max_brightness"), maxVal) && maxVal > 0) {
      resolvedName = name;
      break;
    }
  }
  if (resolvedName.isEmpty() && !preferredDevice.isEmpty()) {
    for (const QString& name : entries) {
      const QString devDir = rootOut + QLatin1Char('/') + name;
      if (readInt64File(devDir + QStringLiteral("/max_brightness"), maxVal) && maxVal > 0) {
        resolvedName = name;
        break;
      }
    }
  }
  if (resolvedName.isEmpty() || maxVal <= 0) return false;

  m_cachedBlRoot = rootOut;
  m_cachedBlDevice = resolvedName;
  m_cachedBlMaxRaw = maxVal;
  devOut = resolvedName;
  maxRawOut = maxVal;
  return true;
}

QVariantMap TelemetryEngine::readBacklight(const QString& backlightRoot) const {
  for (int attempt = 0; attempt < 2; ++attempt) {
    QString root;
    QString name;
    qint64 maxVal = 0;
    if (!resolveBacklightDevice(backlightRoot, QString(), root, name, maxVal)) {
      return {{QStringLiteral("available"), false}, {QStringLiteral("percent"), 40}};
    }
    qint64 cur = 0;
    if (readInt64File(root + QLatin1Char('/') + name + QStringLiteral("/brightness"), cur)) {
      const int pct = std::clamp(
          static_cast<int>(std::llround((static_cast<double>(cur) * 100.0) / static_cast<double>(maxVal))),
          0, 100);
      return {
        {QStringLiteral("available"), true},
        {QStringLiteral("percent"), pct},
        {QStringLiteral("raw"), cur},
        {QStringLiteral("maxRaw"), maxVal},
        {QStringLiteral("device"), name}
      };
    }
    invalidateBacklightCache();
  }
  return {{QStringLiteral("available"), false}, {QStringLiteral("percent"), 40}};
}

bool TelemetryEngine::setBacklightRaw(qint64 raw, const QString& deviceName, const QString& backlightRoot, bool synchronous) const {
  QString root;
  QString resolvedName;
  qint64 maxVal = 0;
  qint64 targetRaw = 0;

  for (int attempt = 0; attempt < 2; ++attempt) {
    if (!resolveBacklightDevice(backlightRoot, deviceName, root, resolvedName, maxVal)) {
      return false;
    }
    targetRaw = std::clamp<qint64>(raw, 0, maxVal);
    const QByteArray brightPath = QFile::encodeName(
        root + QLatin1Char('/') + resolvedName + QStringLiteral("/brightness"));
    const int fd = ::open(brightPath.constData(), O_WRONLY | O_TRUNC | O_CLOEXEC);
    if (fd >= 0) {
      const QByteArray payload = QByteArray::number(targetRaw);
      const ssize_t w = ::write(fd, payload.constData(), static_cast<size_t>(payload.size()));
      ::close(fd);
      if (w == payload.size()) return true;
      invalidateBacklightCache();
      continue;
    }
    if (errno == ENOENT || errno == ENODEV) {
      invalidateBacklightCache();
      continue;
    }
    break;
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

bool TelemetryEngine::setBacklightPercent(int percent, const QString& backlightRoot) const {
  const int target = std::clamp(percent, 1, 100);
  QString root;
  QString name;
  qint64 maxVal = 0;
  if (resolveBacklightDevice(backlightRoot, QString(), root, name, maxVal)) {
    const qint64 raw = std::clamp<qint64>(std::llround(static_cast<double>(target) * maxVal / 100.0), 1, maxVal);
    return setBacklightRaw(raw, name, backlightRoot, false);
  }
  if (!backlightRoot.isEmpty() || !qgetenv("HYPRVIBE_BACKLIGHT_PATH").isEmpty()) return false;
  return QProcess::startDetached(QStringLiteral("brightnessctl"), {QStringLiteral("set"), QString::number(target) + QLatin1Char('%')});
}

bool TelemetryEngine::isMpdListening(const QString& procNetTcpPath, const QString& runtimeDir) const {
  const QString rt = runtimeDir.isEmpty() ? QString::fromUtf8(qgetenv("XDG_RUNTIME_DIR")) : runtimeDir;
  if (!rt.isEmpty()) {
    const QByteArray sockPath = QFile::encodeName(rt + QStringLiteral("/mpd/socket"));
    if (::access(sockPath.constData(), F_OK) == 0) return true;
  }
  const QString tcpPath = procNetTcpPath.isEmpty() ? QStringLiteral("/proc/net/tcp") : procNetTcpPath;
  const QByteArray portSuffix = QByteArray(":") +
      QByteArray::number(resolveMpdTcpPort(), 16).toUpper().rightJustified(4, '0');
  QByteArray raw;
  if (readSmallFile(tcpPath, raw)) {
    qsizetype pos = 0;
    while (pos < raw.size()) {
      const qsizetype nl = raw.indexOf('\n', pos);
      const qsizetype end = nl >= 0 ? nl : raw.size();
      const QByteArrayView line(raw.constData() + pos, end - pos);
      pos = end + 1;
      const QByteArrayView trimmed = line.trimmed();
      int colIdx = 0;
      qsizetype ci = 0;
      bool addrMatch = false;
      bool stateMatch = false;
      while (ci < trimmed.size() && colIdx <= 3) {
        while (ci < trimmed.size() && trimmed[ci] == ' ') ++ci;
        const qsizetype start = ci;
        while (ci < trimmed.size() && trimmed[ci] != ' ') ++ci;
        const QByteArrayView col = trimmed.sliced(start, ci - start);
        if (colIdx == 1 && col.endsWith(portSuffix)) addrMatch = true;
        else if (colIdx == 3 && col == "0A") stateMatch = true;
        ++colIdx;
      }
      if (addrMatch && stateMatch) return true;
    }
  }
  return false;
}

int TelemetryEngine::connectMpdSocket(const QString& runtimeDir) const {
  auto setTimeouts = [](int fd) {
    const timeval tv{0, 150000};
    ::setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    ::setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
  };

  auto openUnix = [&setTimeouts](const QByteArray& path) -> int {
    if (path.isEmpty() || static_cast<size_t>(path.size()) >= sizeof(sockaddr_un::sun_path)) return -1;
    const int fd = ::socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return -1;
    setTimeouts(fd);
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
      setTimeouts(tfd);
      sockaddr_in sin{};
      sin.sin_family = AF_INET;
      sin.sin_port = htons(resolveMpdTcpPort());
      sin.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
      if (::connect(tfd, reinterpret_cast<const sockaddr*>(&sin), sizeof(sin)) == 0) {
        fd = tfd;
      } else {
        ::close(tfd);
      }
    }
  }
  return fd;
}

static bool writeAllMpd(int fd, const char* data, size_t total) {
  size_t sent = 0;
  while (sent < total) {
    const ssize_t w = ::send(fd, data + sent, total - sent, MSG_NOSIGNAL);
    if (w < 0 && errno == EINTR) continue;
    if (w <= 0) return false;
    sent += static_cast<size_t>(w);
  }
  return true;
}

bool TelemetryEngine::sendMpdCommand(const QString& action, const QString& runtimeDir) const {
  const bool isToggle = (action == QLatin1String("toggle"));
  const char* cmd = nullptr;
  size_t len = 0;
  if (action == QLatin1String("prev")) {
    cmd = "previous\nclose\n";
    len = sizeof("previous\nclose\n") - 1;
  } else if (action == QLatin1String("next")) {
    cmd = "next\nclose\n";
    len = sizeof("next\nclose\n") - 1;
  } else if (!isToggle) {
    return false;
  }

  const int fd = connectMpdSocket(runtimeDir);
  if (fd < 0) return false;

  if (isToggle) {
    static constexpr char kStatusCmd[] = "status\n";
    if (!writeAllMpd(fd, kStatusCmd, sizeof(kStatusCmd) - 1)) {
      ::close(fd);
      return false;
    }

    bool isStopped = true;
    bool statusDone = false;
    QByteArray buf;
    buf.reserve(512);
    qsizetype scanPos = 0;
    char chunk[512];
    while (!statusDone && buf.size() < 16384) {
      const ssize_t n = ::read(fd, chunk, sizeof(chunk));
      if (n < 0 && errno == EINTR) continue;
      if (n <= 0) break;
      buf.append(chunk, static_cast<qsizetype>(n));
      while (scanPos < buf.size()) {
        const qsizetype nl = buf.indexOf('\n', scanPos);
        if (nl < 0) break;
        QByteArrayView line(buf.constData() + scanPos, nl - scanPos);
        if (!line.isEmpty() && line.back() == '\r') line.chop(1);
        scanPos = nl + 1;
        if (line.startsWith("state: ")) {
          const QByteArray st = line.sliced(7).trimmed().toByteArray().toLower();
          isStopped = (st != "play" && st != "pause");
        } else if (line == "OK" || line.startsWith("ACK ")) {
          statusDone = true;
          break;
        }
      }
    }
    if (!statusDone) {
      ::close(fd);
      return false;
    }
    if (isStopped) {
      cmd = "play\nclose\n";
      len = sizeof("play\nclose\n") - 1;
    } else {
      cmd = "pause\nclose\n";
      len = sizeof("pause\nclose\n") - 1;
    }
  }

  const bool ok = writeAllMpd(fd, cmd, len);
  ::shutdown(fd, SHUT_WR);
  char drain[256];
  size_t drained = 0;
  while (drained < 512) {
    const ssize_t n = ::read(fd, drain, std::min(sizeof(drain), size_t(512) - drained));
    if (n < 0 && errno == EINTR) continue;
    if (n <= 0) break;
    drained += static_cast<size_t>(n);
  }
  ::close(fd);
  return ok;
}

QVariantMap TelemetryEngine::queryMpdStatus(const QString& runtimeDir) const {
  QVariantMap out = {
    {QStringLiteral("state"), QStringLiteral("Stop")},
    {QStringLiteral("file"), QString()},
    {QStringLiteral("title"), QString()},
    {QStringLiteral("artist"), QString()},
  };

  const int fd = connectMpdSocket(runtimeDir);
  if (fd < 0) return out;

  static constexpr char kCmd[] = "status\ncurrentsong\nclose\n";
  if (!writeAllMpd(fd, kCmd, sizeof(kCmd) - 1)) {
    ::close(fd);
    return out;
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
