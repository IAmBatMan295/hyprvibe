#pragma once

#include "AssetPreviewEngine.hpp"
#include "ConfigCodec.hpp"
#include "DBusEngine.hpp"
#include "FontCatalog.hpp"
#include "PulseEngine.hpp"
#include "TelemetryEngine.hpp"

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <qqmlregistration.h>

// Single native C++ backend singleton exposed alongside LauncherModel inside
// HyprVibeLauncher. Thin QObject facade delegating to 6 focused internal engines:
// TelemetryEngine, FontCatalog, AssetPreviewEngine, ConfigCodec, PulseEngine, DBusEngine.
class SystemCore : public QObject {
  Q_OBJECT
  QML_ELEMENT
  QML_SINGLETON
  Q_PROPERTY(bool powerProfileAvailable READ powerProfileAvailable NOTIFY powerProfileChanged)
  Q_PROPERTY(QString powerProfile READ powerProfile NOTIFY powerProfileChanged)
  Q_PROPERTY(QString audioVolumeSink READ audioVolumeSink NOTIFY audioStateChanged)
  Q_PROPERTY(QVariantMap audioSinkAvailability READ audioSinkAvailability NOTIFY audioStateChanged)
  Q_PROPERTY(QString wifiBandCurrent READ wifiBandCurrent NOTIFY wifiBandUpdated)
  Q_PROPERTY(QString wifiBandSelected READ wifiBandSelected NOTIFY wifiBandUpdated)
  Q_PROPERTY(QStringList wifiBandAvailable READ wifiBandAvailable NOTIFY wifiBandUpdated)
  Q_PROPERTY(int iconThemeGeneration READ iconThemeGeneration NOTIFY iconThemeChanged)

public:
  explicit SystemCore(QObject* parent = nullptr);

  int iconThemeGeneration() const { return m_iconThemeGeneration; }

  bool powerProfileAvailable() const { return m_dbus.powerProfileAvailable(); }
  QString powerProfile() const { return m_dbus.powerProfile(); }
  QString audioVolumeSink() const { return m_pulse.volumeSinkName(); }
  QVariantMap audioSinkAvailability() const { return m_pulse.sinkAvailability(); }
  QString wifiBandCurrent() const { return m_wifiBandCurrent; }
  QString wifiBandSelected() const { return m_wifiBandSelected; }
  QStringList wifiBandAvailable() const { return m_wifiBandAvailable; }

  // Hardware & kernel telemetry (TelemetryEngine)
  Q_INVOKABLE QVariantMap sampleCpu(const QString& procRoot = QString(),
                                    const QString& sysCpuRoot = QString());
  Q_INVOKABLE QVariantMap readMemory(const QString& meminfoPath = QString()) const;
  Q_INVOKABLE QVariantMap readBacklight(const QString& backlightRoot = QString()) const;
  Q_INVOKABLE bool setBacklightRaw(qint64 raw,
                                   const QString& deviceName = QString(),
                                   const QString& backlightRoot = QString(),
                                   bool synchronous = false) const;
  Q_INVOKABLE bool setBacklightPercent(int percent,
                                       const QString& backlightRoot = QString()) const;
  bool isMpdListening(const QString& procNetTcpPath = QString(),
                      const QString& runtimeDir = QString()) const;
  Q_INVOKABLE QVariantMap queryMpdStatus(const QString& runtimeDir = QString()) const;
  Q_INVOKABLE bool sendMpdCommand(const QString& action,
                                  const QString& runtimeDir = QString()) const;

  // Native audio (PulseEngine)
  Q_INVOKABLE void refreshAudioState();
  Q_INVOKABLE void setDefaultAudioSink(const QString& sinkName);
  Q_INVOKABLE void setDefaultAudioSource(const QString& sourceName);

  // Native DBus + rfkill (DBusEngine)
  Q_INVOKABLE void refreshPowerProfile();
  Q_INVOKABLE bool setPowerProfile(const QString& profile);
  Q_INVOKABLE void setBluetoothEnabled(bool enabled);
  Q_INVOKABLE void forgetBluetoothDevice(const QString& address);
  Q_INVOKABLE void pairBluetoothDevice(const QString& address);
  Q_INVOKABLE void confirmBluetoothPair(const QString& response);
  Q_INVOKABLE void cancelBluetoothPair();
  Q_INVOKABLE void refreshWifiBand();
  Q_INVOKABLE void setWifiBand(const QString& targetBand);
  Q_INVOKABLE void connectWifiPsk(const QString& ssid,
                                  const QString& password,
                                  const QString& keyMgmt = QStringLiteral("wpa-psk"));
  Q_INVOKABLE void connectWifiEnterprise(const QString& ssid,
                                         const QString& identity,
                                         const QString& password);

  // Icon & cursor assets (AssetPreviewEngine)
  Q_INVOKABLE QString syncIconTheme(const QString& iconThemeName = QString(),
                                    const QString& stateDirPath = QString());
  Q_INVOKABLE QString defaultIconPack() const;
  QStringList listInstalledIconPacks() const;
  Q_INVOKABLE QVariantList listIconPackPickerItems(const QString& currentPack = QString()) const;
  Q_INVOKABLE QVariantList resolveIconPackPreview(const QString& packName) const;
  void clearIconPreviewCache() const;
  QStringList listInstalledCursorThemes() const;
  Q_INVOKABLE QVariantList listCursorThemePickerItems(const QString& currentTheme = QString()) const;
  Q_INVOKABLE QVariantList resolveCursorThemePreview(const QString& themeName) const;
  Q_INVOKABLE void trimMemory();

  // Font discovery (FontCatalog)
  Q_INVOKABLE QStringList listFontFamilies() const;
  Q_INVOKABLE QVariantList listFontPickerItems(const QString& currentFamily = QString(),
                                               bool monoOnly = false) const;
  Q_INVOKABLE QVariantList listFontWeights(const QString& family) const;
  Q_INVOKABLE QString monospaceFontFamily() const;
  Q_INVOKABLE QString iconFontFamily() const;

  // Canonical defaults, TOML/Lua codecs, & file helpers (ConfigCodec)
  Q_INVOKABLE QVariantMap canonicalDefaults() const;
  Q_INVOKABLE QVariantMap defaultFontSizes() const;
  Q_INVOKABLE QStringList listThemes(const QString& repoThemesDir,
                                     const QString& userThemesDir) const;
  Q_INVOKABLE bool pathExists(const QString& path) const;
  Q_INVOKABLE bool ensureDir(const QString& path) const;
  Q_INVOKABLE QString readFileText(const QString& path) const;
  Q_INVOKABLE bool writeFileAtomic(const QString& path, const QString& content) const;
  Q_INVOKABLE bool deleteFileIfExists(const QString& path) const;
  Q_INVOKABLE QVariantMap loadThemeBaseValues(const QString& repoThemesDir,
                                              const QString& userThemesDir,
                                              const QString& themeName) const;
  Q_INVOKABLE QVariantMap parseShellToml(const QString& raw) const;
  Q_INVOKABLE QString renderShellToml(const QVariantMap& values) const;
  Q_INVOKABLE QVariantMap defaultHyprGlobal() const;
  Q_INVOKABLE QVariantMap defaultHyprTheme() const;
  Q_INVOKABLE QVariantMap parseHyprGlobal(const QString& raw) const;
  Q_INVOKABLE QString renderHyprGlobal(const QVariantMap& rawState) const;

signals:
  void powerProfileChanged();
  void audioStateChanged();
  void bluetoothPairPrompt(const QString& address, const QString& promptType, const QString& passkey);
  void bluetoothPairFinished(const QString& address, bool success, const QString& error);
  void wifiBandUpdated();
  void wifiBandSetFinished(bool success, const QString& error);
  void wifiPskFinished(const QString& ssid, bool success, const QString& error);
  void wifiEnterpriseFinished(const QString& ssid, bool success, const QString& error);
  void iconThemeChanged();

private:
  int m_iconThemeGeneration = 0;
  QString m_wifiBandCurrent;
  QString m_wifiBandSelected = QStringLiteral("auto");
  QStringList m_wifiBandAvailable;
  TelemetryEngine m_telemetry;
  FontCatalog m_fonts;
  AssetPreviewEngine m_assets;
  ConfigCodec m_config;
  PulseEngine m_pulse;
  DBusEngine m_dbus;
};
