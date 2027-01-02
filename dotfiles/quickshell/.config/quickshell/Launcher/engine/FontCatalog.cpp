#include "FontCatalog.hpp"

#include <QFile>
#include <QFontDatabase>
#include <QHash>
#include <QRegularExpression>
#include <QSet>
#include <QVariantMap>
#include <QVector>
#include <algorithm>
#include <atomic>
#include <cmath>
#include <fontconfig/fontconfig.h>
#include <ft2build.h>
#include FT_FREETYPE_H
#include FT_TRUETYPE_TABLES_H

namespace {

std::atomic<uint64_t> g_fcEpoch{1};

struct FcInitGuard {
  FcInitGuard() { FcInit(); }
};

struct FtLibraryGuard {
  FT_Library lib = nullptr;
  FtLibraryGuard() {
    if (FT_Init_FreeType(&lib) != 0) lib = nullptr;
  }
  ~FtLibraryGuard() {
    if (lib) FT_Done_FreeType(lib);
  }
};

static bool hasAsciiRange(const FcCharSet* cs, FcChar32 from, FcChar32 to) {
  if (!cs) return false;
  for (FcChar32 cp = from; cp <= to; ++cp) {
    if (!FcCharSetHasChar(cs, cp)) return false;
  }
  return true;
}

static bool hasVariantSuffixInSet(const QString& family,
                                  const QStringList& suffixes,
                                  const QSet<QString>& presentLower) {
  for (const QString& suf : suffixes) {
    if (family.endsWith(suf, Qt::CaseInsensitive)) {
      const QString base = family.left(family.size() - suf.size()).trimmed();
      if (!base.isEmpty() && presentLower.contains(base.toLower())) {
        return true;
      }
    }
  }
  return false;
}

static bool isNerdAliasVariant(const QString& family) {
  const QString low = family.toLower();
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

static bool isMesloDzRedundant(const QString& family, const QSet<QString>& keptLower) {
  const QString low = family.toLower();
  if (!low.contains(QLatin1String("nerd font"))) return false;
  for (const auto& pair : {std::pair{QLatin1String("meslolgldz "), QLatin1String("meslolgl ")},
                           std::pair{QLatin1String("meslolgmdz "), QLatin1String("meslolgm ")},
                           std::pair{QLatin1String("meslolgsdz "), QLatin1String("meslolgs ")}}) {
    if (low.startsWith(pair.first)) {
      const QString sibling = pair.second + low.mid(pair.first.size());
      if (keptLower.contains(sibling)) return true;
    }
  }
  return false;
}

static QString classifyByFallbackTokens(const QString& low) {
  static const QLatin1String kSerifTokens[] = {
    QLatin1String("serif"), QLatin1String("mincho"), QLatin1String("garamond"),
    QLatin1String("baskerville"), QLatin1String("bodoni"), QLatin1String("didot"),
    QLatin1String("slab"), QLatin1String("roman"), QLatin1String("palatino"),
    QLatin1String("caslon"), QLatin1String("book"), QLatin1String("cardo"),
    QLatin1String("junicode"), QLatin1String("libertin"), QLatin1String("cormorant"),
    QLatin1String("fraunces"), QLatin1String("vollkorn"), QLatin1String("alegreya"),
    QLatin1String("merriweather"), QLatin1String("bitter"), QLatin1String("spectral"),
    QLatin1String("playfair"), QLatin1String("newsreader"), QLatin1String("gentium"),
    QLatin1String("charis"), QLatin1String("caladea"),
  };
  static const QLatin1String kDisplayTokens[] = {
    QLatin1String("display"), QLatin1String("blackletter"), QLatin1String("fraktur"),
    QLatin1String("gothic"), QLatin1String("pixel"), QLatin1String("arcade"),
    QLatin1String("script"), QLatin1String("hand"), QLatin1String("marker"),
    QLatin1String("poster"), QLatin1String("stencil"), QLatin1String("retro"),
    QLatin1String("orbitron"), QLatin1String("audiowide"), QLatin1String("michroma"),
    QLatin1String("oxanium"), QLatin1String("silkscreen"), QLatin1String("vcr"),
    QLatin1String("vt323"), QLatin1String("press start"), QLatin1String("heavydata"),
    QLatin1String("bebas"), QLatin1String("six caps"), QLatin1String("clash"),
    QLatin1String("megrim"), QLatin1String("space age"), QLatin1String("pirata"),
    QLatin1String("medieval"), QLatin1String("metamorphous"), QLatin1String("grenze"),
    QLatin1String("unifraktur"), QLatin1String("pacifico"), QLatin1String("shantell"),
    QLatin1String("architects daughter"), QLatin1String("special elite"), QLatin1String("nixie"),
    QLatin1String("dotgothic"),
  };
  for (const auto& tok : kDisplayTokens) {
    if (low.contains(tok)) return QStringLiteral("display");
  }
  for (const auto& tok : kSerifTokens) {
    if (low.contains(tok)) return QStringLiteral("serif");
  }
  return QStringLiteral("sans");
}

static QString categoryLabelFor(const QString& category) {
  if (category == QLatin1String("mono")) return QStringLiteral("Mono");
  if (category == QLatin1String("serif")) return QStringLiteral("Serif");
  if (category == QLatin1String("display")) return QStringLiteral("Display");
  return QStringLiteral("Sans");
}

static constexpr std::pair<double, int> kFcWeightStops[] = {
  {0.0, 100}, {40.0, 200}, {50.0, 300}, {80.0, 400},
  {100.0, 500}, {180.0, 600}, {200.0, 700}, {205.0, 800}, {210.0, 900},
};

static int fcWeightToCss(double fcW) {
  int bestCss = 400;
  double bestDist = 1e9;
  for (const auto& s : kFcWeightStops) {
    const double d = std::abs(fcW - s.first);
    if (d < bestDist) {
      bestDist = d;
      bestCss = s.second;
    }
  }
  return bestCss;
}

static QString cssWeightLabel(int w) {
  switch (w) {
    case 100: return QStringLiteral("Thin");
    case 200: return QStringLiteral("ExtraLight");
    case 300: return QStringLiteral("Light");
    case 400: return QStringLiteral("Regular");
    case 500: return QStringLiteral("Medium");
    case 600: return QStringLiteral("SemiBold");
    case 700: return QStringLiteral("Bold");
    case 800: return QStringLiteral("ExtraBold");
    case 900: return QStringLiteral("Black");
    default:  return QString::number(w);
  }
}

}  // namespace

void FontCatalog::clearCache() const {
  m_fontsCached = false;
  QVector<DiscoveredFont>().swap(m_discoveredFonts);
  m_weightsCache.clear();
}

void FontCatalog::ensureFcUpToDate() const {
  static const FcInitGuard initGuard;
  if (!FcConfigUptoDate(nullptr)) {
    FcInitReinitialize();
    g_fcEpoch.fetch_add(1, std::memory_order_relaxed);
  }
  const uint64_t curEpoch = g_fcEpoch.load(std::memory_order_relaxed);
  if (m_fcEpoch != curEpoch) {
    clearCache();
    m_fcEpoch = curEpoch;
  }
}

const QVector<FontCatalog::DiscoveredFont>& FontCatalog::discoveredFonts() const {
  ensureFcUpToDate();
  if (m_fontsCached) {
    return m_discoveredFonts;
  }
  ++m_enumerateCount;

  struct RawCandidate {
    QString family;
    QString filePath;
    int faceIndex = 0;
    bool isMono = false;
    bool isNerd = false;
    bool hasLowercase = false;
    bool hasUppercase = false;
    bool isPictorial = false;
    bool isMath = false;
    int panoseFamily = 0;
    int panoseSerif = 0;
    int familyClass = 0;
    bool os2Checked = false;
  };

  FcPattern* pat = FcPatternCreate();
  FcObjectSet* os = FcObjectSetBuild(
      FC_FAMILY, FC_FILE, FC_INDEX, FC_SPACING, FC_COLOR, FC_SYMBOL,
      FC_CHARSET, nullptr);
  FcFontSet* fs = FcFontList(nullptr, pat, os);
  FcObjectSetDestroy(os);
  FcPatternDestroy(pat);

  QVector<DiscoveredFont> out;
  if (!fs) {
    m_discoveredFonts.clear();
    m_fontsCached = true;
    return m_discoveredFonts;
  }

  FtLibraryGuard ft;
  QHash<QString, RawCandidate> candidates;

  for (int i = 0; i < fs->nfont; ++i) {
    FcPattern* font = fs->fonts[i];

    FcBool isColor = FcFalse;
    FcBool isSymbol = FcFalse;
    FcPatternGetBool(font, FC_COLOR, 0, &isColor);
    FcPatternGetBool(font, FC_SYMBOL, 0, &isSymbol);
    if (isColor == FcTrue || isSymbol == FcTrue) continue;

    FcChar8* famRaw = nullptr;
    if (FcPatternGetString(font, FC_FAMILY, 0, &famRaw) != FcResultMatch || !famRaw) continue;
    QString fam = QString::fromUtf8(reinterpret_cast<const char*>(famRaw)).trimmed();
    const int br = fam.lastIndexOf(QLatin1String(" ["));
    if (br > 0 && fam.endsWith(QLatin1Char(']'))) {
      fam = fam.left(br).trimmed();
    }
    if (fam.isEmpty()) continue;

    FcCharSet* cs = nullptr;
    if (FcPatternGetCharSet(font, FC_CHARSET, 0, &cs) != FcResultMatch || !cs) continue;
    const bool hasUpper = hasAsciiRange(cs, 'A', 'Z');
    const bool hasDigits = hasAsciiRange(cs, '0', '9');
    if (!hasUpper || !hasDigits) continue;
    const bool hasLower = hasAsciiRange(cs, 'a', 'z');

    const QString key = fam.toLower();

    FcChar8* fileRaw = nullptr;
    QString filePath;
    if (FcPatternGetString(font, FC_FILE, 0, &fileRaw) == FcResultMatch && fileRaw) {
      filePath = QString::fromUtf8(reinterpret_cast<const char*>(fileRaw));
    }
    int faceIndex = 0;
    FcPatternGetInteger(font, FC_INDEX, 0, &faceIndex);

    int spacing = FC_PROPORTIONAL;
    FcPatternGetInteger(font, FC_SPACING, 0, &spacing);
    const bool monoSpacing = (spacing == FC_MONO || spacing == FC_DUAL);
    const bool isNerd = key.contains(QLatin1String("nerd font"));
    const bool nameHintsMono = key.contains(QLatin1String(" mono"))
                               || key.endsWith(QLatin1String("mono"))
                               || key.contains(QLatin1String("mono nerd font"));

    auto it = candidates.find(key);
    if (it == candidates.end()) {
      RawCandidate c;
      c.family = fam;
      c.filePath = filePath;
      c.faceIndex = faceIndex;
      c.isMono = monoSpacing || (nameHintsMono && !key.contains(QLatin1String("nerd font propo")));
      c.isNerd = isNerd;
      c.hasUppercase = hasUpper;
      c.hasLowercase = hasLower;
      c.isMath = key.endsWith(QLatin1String(" math")) || key.contains(QLatin1String(" math "));
      candidates.insert(key, c);
    } else {
      it->isMono = it->isMono || monoSpacing;
      it->hasLowercase = it->hasLowercase || hasLower;
      if (it->filePath.isEmpty() && !filePath.isEmpty()) {
        it->filePath = filePath;
        it->faceIndex = faceIndex;
      }
    }
  }
  FcFontSetDestroy(fs);

  if (ft.lib) {
    for (auto it = candidates.begin(); it != candidates.end(); ++it) {
      RawCandidate& c = it.value();
      if (c.filePath.isEmpty()) continue;
      const QByteArray fBytes = QFile::encodeName(c.filePath);
      FT_Face face = nullptr;
      if (FT_New_Face(ft.lib, fBytes.constData(), c.faceIndex, &face) == 0 && face) {
        c.os2Checked = true;
        if (const auto* os2 = static_cast<const TT_OS2*>(FT_Get_Sfnt_Table(face, FT_SFNT_OS2))) {
          c.panoseFamily = static_cast<int>(os2->panose[0]);
          c.panoseSerif = static_cast<int>(os2->panose[1]);
          c.familyClass = static_cast<int>((os2->sFamilyClass >> 8) & 0xFF);
          if ((c.panoseFamily == 5 || c.familyClass == 12) && !c.hasLowercase) {
            c.isPictorial = true;
          }
        }
        FT_Done_Face(face);
      }
    }
  }

  static const QStringList kCjkRegionalSuffixes = {
    QStringLiteral(" CJK HK"), QStringLiteral(" CJK JP"), QStringLiteral(" CJK KR"),
    QStringLiteral(" CJK SC"), QStringLiteral(" CJK TC"),
  };
  static const QStringList kWidthDupSuffixes = {
    QStringLiteral(" ExtraCondensed"), QStringLiteral(" SemiCondensed"), QStringLiteral(" Condensed"),
    QStringLiteral(" Extra Condensed"), QStringLiteral(" Semi Condensed"),
    QStringLiteral(" Narrow"), QStringLiteral(" Extended"),
    QStringLiteral(" SemiWide"), QStringLiteral(" Wide"),
  };
  static const QRegularExpression kOpticalPtRe(QStringLiteral("\\s+\\d+pt$"),
                                               QRegularExpression::CaseInsensitiveOption);

  QSet<QString> keptLower;
  for (auto it = candidates.constBegin(); it != candidates.constEnd(); ++it) {
    const RawCandidate& c = it.value();
    if (c.isPictorial || c.isMath) continue;
    if (isNerdAliasVariant(c.family)) continue;
    keptLower.insert(it.key());
  }

  out.reserve(candidates.size());

  for (auto it = candidates.constBegin(); it != candidates.constEnd(); ++it) {
    const RawCandidate& c = it.value();
    if (c.isPictorial || c.isMath) continue;
    if (isNerdAliasVariant(c.family)) continue;
    if (isMesloDzRedundant(c.family, keptLower)) continue;
    if (hasVariantSuffixInSet(c.family, kCjkRegionalSuffixes, keptLower)) continue;

    const QRegularExpressionMatch om = kOpticalPtRe.match(c.family);
    if (om.hasMatch()) {
      const QString base = c.family.left(om.capturedStart()).trimmed();
      if (!base.isEmpty() && keptLower.contains(base.toLower())) continue;
    }

    if (hasVariantSuffixInSet(c.family, kWidthDupSuffixes, keptLower)) continue;

    QString cat;
    if (c.isMono) {
      cat = QStringLiteral("mono");
    } else if (c.os2Checked) {
      if (c.panoseFamily == 3 || c.panoseFamily == 4
          || c.familyClass == 9 || c.familyClass == 10
          || (c.hasUppercase && !c.hasLowercase)) {
        cat = QStringLiteral("display");
      } else if ((c.panoseFamily == 2 && c.panoseSerif >= 2 && c.panoseSerif <= 10)
                 || (c.familyClass >= 1 && c.familyClass <= 5)) {
        cat = QStringLiteral("serif");
      } else if ((c.panoseFamily == 2 && c.panoseSerif >= 11 && c.panoseSerif <= 15)
                 || c.familyClass == 8) {
        cat = QStringLiteral("sans");
      } else {
        cat = classifyByFallbackTokens(it.key());
      }
    } else if (c.hasUppercase && !c.hasLowercase) {
      cat = QStringLiteral("display");
    } else {
      cat = classifyByFallbackTokens(it.key());
    }

    DiscoveredFont df;
    df.family = c.family;
    df.category = cat;
    df.categoryLabel = categoryLabelFor(cat);
    df.isMono = c.isMono;
    df.isNerd = c.isNerd;
    out.push_back(std::move(df));
  }

  std::sort(out.begin(), out.end(), [](const DiscoveredFont& a, const DiscoveredFont& b) {
    return a.family.compare(b.family, Qt::CaseInsensitive) < 0;
  });
  m_discoveredFonts = std::move(out);
  m_fontsCached = true;
  return m_discoveredFonts;
}

QStringList FontCatalog::listFontFamilies() const {
  const QVector<DiscoveredFont>& discovered = discoveredFonts();
  QStringList out;
  out.reserve(discovered.size());
  for (const DiscoveredFont& df : discovered) {
    out.append(df.family);
  }
  return out;
}

QVariantList FontCatalog::listFontPickerItems(const QString& currentFamily, bool monoOnly) const {
  Q_UNUSED(currentFamily);
  const QVector<DiscoveredFont>& discovered = discoveredFonts();
  QVariantList out;
  out.reserve(discovered.size());
  for (const DiscoveredFont& df : discovered) {
    if (monoOnly && !df.isMono) continue;
    QVariantMap m;
    m[QStringLiteral("family")] = df.family;
    m[QStringLiteral("category")] = df.category;
    m[QStringLiteral("categoryLabel")] = df.categoryLabel;
    m[QStringLiteral("isMono")] = df.isMono;
    m[QStringLiteral("isNerd")] = df.isNerd;
    out.append(m);
  }
  return out;
}

QVariantList FontCatalog::listFontWeights(const QString& family) const {
  const QString fam = family.trimmed();
  if (fam.isEmpty()) return {};
  ensureFcUpToDate();

  const QString cacheKey = fam.toLower();
  const auto cached = m_weightsCache.constFind(cacheKey);
  if (cached != m_weightsCache.constEnd()) {
    return cached.value();
  }
  ++m_weightQueryCount;

  FcPattern* pat = FcPatternCreate();
  const QByteArray famUtf8 = fam.toUtf8();
  FcPatternAddString(pat, FC_FAMILY, reinterpret_cast<const FcChar8*>(famUtf8.constData()));
  FcObjectSet* os = FcObjectSetBuild(FC_WEIGHT, nullptr);
  FcFontSet* fs = FcFontList(nullptr, pat, os);
  FcObjectSetDestroy(os);
  FcPatternDestroy(pat);
  if (!fs) {
    m_weightsCache.insert(cacheKey, {});
    return {};
  }

  QSet<int> cssWeights;
  for (int i = 0; i < fs->nfont; ++i) {
    FcValue val;
    if (FcPatternGet(fs->fonts[i], FC_WEIGHT, 0, &val) != FcResultMatch) continue;
    if (val.type == FcTypeInteger) {
      cssWeights.insert(fcWeightToCss(static_cast<double>(val.u.i)));
    } else if (val.type == FcTypeDouble) {
      cssWeights.insert(fcWeightToCss(val.u.d));
    } else if (val.type == FcTypeRange && val.u.r) {
      double lo = 0.0, hi = 0.0;
      if (FcRangeGetDouble(val.u.r, &lo, &hi) == FcTrue) {
        for (const auto& s : kFcWeightStops) {
          if (s.first >= lo - 0.5 && s.first <= hi + 0.5) cssWeights.insert(s.second);
        }
      }
    }
  }
  FcFontSetDestroy(fs);

  QList<int> sorted = cssWeights.values();
  std::sort(sorted.begin(), sorted.end());
  QVariantList out;
  out.reserve(sorted.size());
  for (int w : sorted) {
    QVariantMap m;
    m[QStringLiteral("weight")] = w;
    m[QStringLiteral("label")] = cssWeightLabel(w);
    out.append(m);
  }
  m_weightsCache.insert(cacheKey, out);
  return out;
}

QString FontCatalog::monospaceFontFamily() const {
  const QString fam = QFontDatabase::systemFont(QFontDatabase::FixedFont).family().trimmed();
  return fam.isEmpty() ? QStringLiteral("JetBrainsMono Nerd Font") : fam;
}

QString FontCatalog::iconFontFamily() const {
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
