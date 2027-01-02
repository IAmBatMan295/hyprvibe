#include "SystemCore.hpp"

#include <QPixmapCache>
#include <cstdio>
#include <cstring>
#include <dlfcn.h>
#include <malloc.h>
#include <sys/mman.h>
#include <vector>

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
  connect(&m_dbus, &DBusEngine::wifiPskFinished, this, &SystemCore::wifiPskFinished);
  connect(&m_dbus, &DBusEngine::wifiEnterpriseFinished, this, &SystemCore::wifiEnterpriseFinished);

  syncIconTheme();
  m_pulse.start();
  m_dbus.start();
}

// --- Hardware & kernel telemetry ---
QVariantMap SystemCore::sampleCpu(const QString& procRoot, const QString& sysCpuRoot) {
  return m_telemetry.sampleCpu(procRoot, sysCpuRoot);
}
QVariantMap SystemCore::readMemory(const QString& meminfoPath) const {
  return m_telemetry.readMemory(meminfoPath);
}
QVariantMap SystemCore::readBacklight(const QString& backlightRoot) const {
  return m_telemetry.readBacklight(backlightRoot);
}
bool SystemCore::setBacklightRaw(qint64 raw, const QString& deviceName, const QString& backlightRoot, bool synchronous) const {
  return m_telemetry.setBacklightRaw(raw, deviceName, backlightRoot, synchronous);
}
bool SystemCore::setBacklightPercent(int percent, const QString& backlightRoot) const {
  return m_telemetry.setBacklightPercent(percent, backlightRoot);
}
bool SystemCore::isMpdListening(const QString& procNetTcpPath, const QString& runtimeDir) const {
  return m_telemetry.isMpdListening(procNetTcpPath, runtimeDir);
}
QVariantMap SystemCore::queryMpdStatus(const QString& runtimeDir) const {
  return m_telemetry.queryMpdStatus(runtimeDir);
}
bool SystemCore::sendMpdCommand(const QString& action, const QString& runtimeDir) const {
  return m_telemetry.sendMpdCommand(action, runtimeDir);
}

// --- Native audio ---
void SystemCore::refreshAudioState() { m_pulse.refreshState(); }
void SystemCore::setDefaultAudioSink(const QString& sinkName) { m_pulse.setDefaultSink(sinkName); }
void SystemCore::setDefaultAudioSource(const QString& sourceName) { m_pulse.setDefaultSource(sourceName); }

// --- Native DBus + rfkill ---
void SystemCore::refreshPowerProfile() { m_dbus.refreshPowerProfile(); }
bool SystemCore::setPowerProfile(const QString& profile) { return m_dbus.setPowerProfile(profile); }
void SystemCore::setBluetoothEnabled(bool enabled) { m_dbus.setBluetoothEnabled(enabled); }
void SystemCore::forgetBluetoothDevice(const QString& address) { m_dbus.forgetBluetoothDevice(address); }
void SystemCore::pairBluetoothDevice(const QString& address) { m_dbus.pairBluetoothDevice(address); }
void SystemCore::confirmBluetoothPair(const QString& response) { m_dbus.confirmBluetoothPair(response); }
void SystemCore::cancelBluetoothPair() { m_dbus.cancelBluetoothPair(); }
void SystemCore::refreshWifiBand() { m_dbus.refreshWifiBand(); }
void SystemCore::setWifiBand(const QString& targetBand) { m_dbus.setWifiBand(targetBand); }
void SystemCore::connectWifiPsk(const QString& ssid, const QString& password, const QString& keyMgmt) {
  m_dbus.connectWifiPsk(ssid, password, keyMgmt);
}
void SystemCore::connectWifiEnterprise(const QString& ssid, const QString& identity, const QString& password) {
  m_dbus.connectWifiEnterprise(ssid, identity, password);
}

// --- Icon & cursor assets ---
QString SystemCore::syncIconTheme(const QString& iconThemeName, const QString& stateDirPath) {
  bool changed = false;
  const QString resolved = m_assets.syncIconTheme(m_config, iconThemeName, stateDirPath, &changed);
  if (changed) {
    m_iconThemeGeneration++;
    emit iconThemeChanged();
  }
  return resolved;
}
QString SystemCore::defaultIconPack() const {
  const QVariantMap d = m_config.canonicalDefaults();
  return m_assets.defaultIconPack(
      d.value(QStringLiteral("desktop.icon-pack"), QStringLiteral("Flat-Remix-Grey-Dark")).toString(),
      d.value(QStringLiteral("desktop.icon-fallback"), QStringLiteral("Adwaita")).toString());
}
QStringList SystemCore::listInstalledIconPacks() const {
  const QVariantMap d = m_config.canonicalDefaults();
  return m_assets.listInstalledIconPacks(
      d.value(QStringLiteral("desktop.icon-pack"), QStringLiteral("Flat-Remix-Grey-Dark")).toString(),
      d.value(QStringLiteral("desktop.icon-fallback"), QStringLiteral("Adwaita")).toString());
}
QVariantList SystemCore::listIconPackPickerItems(const QString& currentPack) const {
  const QVariantMap d = m_config.canonicalDefaults();
  return m_assets.listIconPackPickerItems(
      currentPack,
      d.value(QStringLiteral("desktop.icon-pack"), QStringLiteral("Flat-Remix-Grey-Dark")).toString(),
      d.value(QStringLiteral("desktop.icon-fallback"), QStringLiteral("Adwaita")).toString());
}
QVariantList SystemCore::resolveIconPackPreview(const QString& packName) const {
  const QVariantMap d = m_config.canonicalDefaults();
  return m_assets.resolveIconPackPreview(
      packName,
      d.value(QStringLiteral("desktop.icon-pack"), QStringLiteral("Flat-Remix-Grey-Dark")).toString(),
      d.value(QStringLiteral("desktop.icon-fallback"), QStringLiteral("Adwaita")).toString());
}
void SystemCore::clearIconPreviewCache() const {
  m_assets.clearIconPreviewCache();
}
QStringList SystemCore::listInstalledCursorThemes() const {
  const QVariantMap d = m_config.canonicalDefaults();
  return m_assets.listInstalledCursorThemes(
      d.value(QStringLiteral("desktop.cursor-theme"), QStringLiteral("Simp1e")).toString());
}
QVariantList SystemCore::listCursorThemePickerItems(const QString& currentTheme) const {
  const QVariantMap d = m_config.canonicalDefaults();
  return m_assets.listCursorThemePickerItems(
      currentTheme,
      d.value(QStringLiteral("desktop.cursor-theme"), QStringLiteral("Simp1e")).toString());
}
QVariantList SystemCore::resolveCursorThemePreview(const QString& themeName) const {
  const QVariantMap d = m_config.canonicalDefaults();
  return m_assets.resolveCursorThemePreview(
      themeName,
      d.value(QStringLiteral("desktop.cursor-theme"), QStringLiteral("Simp1e")).toString());
}

void SystemCore::trimMemory() {
  m_config.clearCache();
  m_fonts.clearCache();
  clearIconPreviewCache();
  QPixmapCache::clear();

  using MallctlFn = int (*)(const char*, void*, size_t*, void*, size_t);
  static const MallctlFn jeMallctl = reinterpret_cast<MallctlFn>(::dlsym(RTLD_DEFAULT, "mallctl"));
  if (jeMallctl) {
    jeMallctl("arena.4096.purge", nullptr, nullptr, nullptr, 0);
  }
  ::malloc_trim(0);

#if !defined(__SANITIZE_ADDRESS__)
  // RADV (Vulkan) links libLLVM.so even when shaders compile via ACO; drop clean read-only file pages.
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

// --- Font discovery ---
QStringList SystemCore::listFontFamilies() const {
  return m_fonts.listFontFamilies();
}
QVariantList SystemCore::listFontPickerItems(const QString& currentFamily, bool monoOnly) const {
  return m_fonts.listFontPickerItems(currentFamily, monoOnly);
}
QVariantList SystemCore::listFontWeights(const QString& family) const {
  return m_fonts.listFontWeights(family);
}
QString SystemCore::monospaceFontFamily() const {
  return m_fonts.monospaceFontFamily();
}
QString SystemCore::iconFontFamily() const {
  return m_fonts.iconFontFamily();
}

// --- Canonical defaults, TOML/Lua codecs, & file helpers ---
QVariantMap SystemCore::canonicalDefaults() const { return m_config.canonicalDefaults(); }
QVariantMap SystemCore::defaultFontSizes() const { return m_config.defaultFontSizes(); }
QStringList SystemCore::listThemes(const QString& repoThemesDir, const QString& userThemesDir) const {
  return m_config.listThemes(repoThemesDir, userThemesDir);
}
bool SystemCore::pathExists(const QString& path) const { return m_config.pathExists(path); }
bool SystemCore::ensureDir(const QString& path) const { return m_config.ensureDir(path); }
QString SystemCore::readFileText(const QString& path) const { return m_config.readFileText(path); }
bool SystemCore::writeFileAtomic(const QString& path, const QString& content) const {
  return m_config.writeFileAtomic(path, content);
}
bool SystemCore::deleteFileIfExists(const QString& path) const {
  return m_config.deleteFileIfExists(path);
}
QVariantMap SystemCore::loadThemeBaseValues(const QString& repoThemesDir, const QString& userThemesDir, const QString& themeName) const {
  return m_config.loadThemeBaseValues(repoThemesDir, userThemesDir, themeName);
}
QVariantMap SystemCore::parseShellToml(const QString& raw) const { return m_config.parseShellToml(raw); }
QString SystemCore::renderShellToml(const QVariantMap& values) const { return m_config.renderShellToml(values); }
QVariantMap SystemCore::defaultHyprGlobal() const { return m_config.defaultHyprGlobal(); }
QVariantMap SystemCore::defaultHyprTheme() const { return m_config.defaultHyprTheme(); }
QVariantMap SystemCore::parseHyprGlobal(const QString& raw) const { return m_config.parseHyprGlobal(raw); }
QString SystemCore::renderHyprGlobal(const QVariantMap& rawState) const { return m_config.renderHyprGlobal(rawState); }
