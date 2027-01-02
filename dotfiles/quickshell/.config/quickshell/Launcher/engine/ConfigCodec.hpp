#pragma once

#include <QByteArray>
#include <QString>
#include <QStringList>
#include <QVariantMap>
#include <cstdint>

// Canonical defaults loader, TOML/Hyprland Lua codecs, theme resolver,
// and atomic file I/O.
class ConfigCodec {
public:
  ConfigCodec() = default;

  QVariantMap canonicalDefaults() const;
  QVariantMap defaultFontSizes() const;
  QVariantMap defaultHyprGlobal() const;
  QVariantMap defaultHyprTheme() const;
  void clearCache() const;
  uint64_t defaultsLoadCount() const { return m_defaultsLoadCount; }

  QVariantMap parseShellToml(const QString& raw) const;
  QString renderShellToml(const QVariantMap& values) const;
  QVariantMap parseHyprGlobal(const QString& raw) const;
  QString renderHyprGlobal(const QVariantMap& rawState) const;

  QStringList listThemes(const QString& repoThemesDir,
                         const QString& userThemesDir) const;
  bool pathExists(const QString& path) const;
  bool ensureDir(const QString& path) const;
  QString readFileText(const QString& path) const;
  bool writeFileAtomic(const QString& path, const QString& content) const;
  bool deleteFileIfExists(const QString& path) const;
  QString resolveThemeDir(const QString& repoThemesDir,
                          const QString& userThemesDir,
                          const QString& themeName) const;
  QVariantMap loadThemeBaseValues(const QString& repoThemesDir,
                                  const QString& userThemesDir,
                                  const QString& themeName) const;

private:
  mutable bool m_defaultsCached = false;
  mutable QString m_cachedDefaultsEnvPath;
  mutable QString m_cachedDefaultsHomeDir;
  mutable QString m_cachedDefaultsStateHome;
  mutable QByteArray m_cachedDefaultsNativePath;
  mutable int64_t m_cachedDefaultsMtimeSec = 0;
  mutable int64_t m_cachedDefaultsMtimeNsec = 0;
  mutable int64_t m_cachedDefaultsSize = -1;
  mutable uint64_t m_cachedDefaultsDev = 0;
  mutable uint64_t m_cachedDefaultsIno = 0;
  mutable QVariantMap m_cachedDefaults;
  mutable uint64_t m_defaultsLoadCount = 0;
};
