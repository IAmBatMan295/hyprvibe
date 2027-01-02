#pragma once

#include <QHash>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVector>
#include <cstdint>

// Fontconfig + FreeType OS/2 PANOSE font discovery, curation, and weight probing.
class FontCatalog {
public:
  FontCatalog() = default;

  QStringList listFontFamilies() const;
  QVariantList listFontPickerItems(const QString& currentFamily = QString(),
                                   bool monoOnly = false) const;
  QVariantList listFontWeights(const QString& family) const;
  QString monospaceFontFamily() const;
  QString iconFontFamily() const;
  void clearCache() const;

  uint64_t enumerateCount() const { return m_enumerateCount; }
  uint64_t weightQueryCount() const { return m_weightQueryCount; }

private:
  struct DiscoveredFont {
    QString family;
    QString category;       // "mono" | "sans" | "serif" | "display"
    QString categoryLabel;  // "Mono" | "Sans" | "Serif" | "Display"
    bool isMono = false;
    bool isNerd = false;
  };

  void ensureFcUpToDate() const;
  const QVector<DiscoveredFont>& discoveredFonts() const;

  mutable bool m_fontsCached = false;
  mutable uint64_t m_fcEpoch = 0;
  mutable QVector<DiscoveredFont> m_discoveredFonts;
  mutable QHash<QString, QVariantList> m_weightsCache;
  mutable uint64_t m_enumerateCount = 0;
  mutable uint64_t m_weightQueryCount = 0;
};
