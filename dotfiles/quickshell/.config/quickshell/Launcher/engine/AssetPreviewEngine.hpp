#pragma once

#include <QHash>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <cstdint>

class ConfigCodec;

// XDG icon pack discovery/preview resolver + XCursor binary decoder and caches.
class AssetPreviewEngine {
public:
  AssetPreviewEngine() = default;

  QString defaultIconPack(const QString& preferredPack = QStringLiteral("Flat-Remix-Grey-Dark"),
                          const QString& fallbackPack = QStringLiteral("Adwaita")) const;
  QString syncIconTheme(const ConfigCodec& config,
                        const QString& iconThemeName = QString(),
                        const QString& stateDirPath = QString(),
                        bool* changedOut = nullptr);
  QStringList listInstalledIconPacks(const QString& preferredPack = QStringLiteral("Flat-Remix-Grey-Dark"),
                                     const QString& fallbackPack = QStringLiteral("Adwaita")) const;
  QVariantList listIconPackPickerItems(const QString& currentPack = QString(),
                                       const QString& preferredPack = QStringLiteral("Flat-Remix-Grey-Dark"),
                                       const QString& fallbackPack = QStringLiteral("Adwaita")) const;
  QVariantList resolveIconPackPreview(const QString& packName,
                                      const QString& preferredPack = QStringLiteral("Flat-Remix-Grey-Dark"),
                                      const QString& fallbackPack = QStringLiteral("Adwaita")) const;
  void clearIconPreviewCache() const;

  QStringList listInstalledCursorThemes(const QString& preferredTheme = QStringLiteral("Simp1e")) const;
  QVariantList listCursorThemePickerItems(const QString& currentTheme = QString(),
                                          const QString& preferredTheme = QStringLiteral("Simp1e")) const;
  QVariantList resolveCursorThemePreview(const QString& themeName,
                                         const QString& preferredTheme = QStringLiteral("Simp1e")) const;

  uint64_t indexParseCount() const { return m_indexParseCount; }

private:
  struct ParsedIconIndex {
    bool seenHeader = false;
    bool hidden = false;
    QStringList inherits;
    QStringList orderedSubdirs;
  };

  void syncCacheDirsKey(const QStringList& iconDirs) const;
  const ParsedIconIndex& cachedIconIndex(const QString& packDir) const;
  bool isSelectableIconPack(const QString& packDir, const QString& dirName) const;
  QString cachedCursorPngDataUri(const QString& filePath, int targetSize = 32) const;

  mutable QString m_iconCacheDirsKey;
  mutable QHash<QString, ParsedIconIndex> m_parsedIndexCache;
  mutable QHash<QString, QVariantList> m_iconPreviewCache;
  mutable QHash<QString, QVariantList> m_cursorPreviewCache;
  mutable QHash<QString, QString> m_xcursorPngCache;
  mutable QHash<QString, QStringList> m_themeSubdirsCache;
  mutable QHash<QString, QStringList> m_themeInheritsCache;
  mutable uint64_t m_indexParseCount = 0;
};
