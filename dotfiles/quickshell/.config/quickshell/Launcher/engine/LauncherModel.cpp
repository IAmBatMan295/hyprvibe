#include "LauncherModel.hpp"

#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonParseError>
#include <QSaveFile>
#include <QSocketNotifier>
#include <algorithm>
#include <cctype>
#include <cstring>
#include <errno.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

namespace {

inline unsigned char normChar(unsigned char c, bool caseSens) {
  if (!caseSens && c >= 'A' && c <= 'Z') return static_cast<unsigned char>(c + 32);
  return c;
}

inline bool isBoundaryByte(char ch) {
  return ch == ' ' || ch == '-' || ch == '_' || ch == '/' || ch == '.';
}

inline int findSpan(const char* hay, int hlen, const char* needle, int nlen,
                    int startPos, bool caseSens) {
  if (nlen <= 0) return startPos;
  if (startPos + nlen > hlen) return -1;
  const unsigned char first = normChar(static_cast<unsigned char>(needle[0]), caseSens);
  const int limit = hlen - nlen;
  for (int i = startPos; i <= limit; ++i) {
    if (normChar(static_cast<unsigned char>(hay[i]), caseSens) != first) continue;
    int j = 1;
    while (j < nlen &&
           normChar(static_cast<unsigned char>(hay[i + j]), caseSens) ==
               normChar(static_cast<unsigned char>(needle[j]), caseSens)) {
      ++j;
    }
    if (j == nlen) return i;
  }
  return -1;
}

inline bool equalSpan(const char* a, int alen, const char* b, int blen, bool caseSens) {
  if (alen != blen) return false;
  if (caseSens) return std::memcmp(a, b, static_cast<size_t>(alen)) == 0;
  for (int i = 0; i < alen; ++i) {
    if (normChar(static_cast<unsigned char>(a[i]), false) !=
        normChar(static_cast<unsigned char>(b[i]), false)) {
      return false;
    }
  }
  return true;
}

inline bool startsWithSpan(const char* a, int alen, const char* b, int blen, bool caseSens) {
  if (alen < blen) return false;
  if (caseSens) return std::memcmp(a, b, static_cast<size_t>(blen)) == 0;
  for (int i = 0; i < blen; ++i) {
    if (normChar(static_cast<unsigned char>(a[i]), false) !=
        normChar(static_cast<unsigned char>(b[i]), false)) {
      return false;
    }
  }
  return true;
}

inline bool isWordBoundary(const char* s, int pos) {
  if (pos <= 0) return true;
  if (isBoundaryByte(s[pos - 1])) return true;
  return std::islower(static_cast<unsigned char>(s[pos - 1])) &&
         std::isupper(static_cast<unsigned char>(s[pos]));
}

inline bool isQCharBoundary(const QString& s, int pos) {
  if (pos <= 0) return true;
  const QChar prev = s.at(pos - 1);
  if (prev == QLatin1Char(' ') || prev == QLatin1Char('-') || prev == QLatin1Char('_') ||
      prev == QLatin1Char('/') || prev == QLatin1Char('.')) {
    return true;
  }
  return prev.isLower() && s.at(pos).isUpper();
}

// Optimal FZF-style O(N*M) DP aligning term[0..tlen) inside s[0..len) maximizing
// word-boundary and contiguous streaks. Returns -1 if not a subsequence.
inline int fzfOptimalBytes(const char* s, int len, const char* term, int tlen, bool caseSens) {
  if (tlen <= 0) return 0;
  if (tlen > len) return -1;

  // Fast linear rejection pass
  int ti = 0;
  unsigned char target = normChar(static_cast<unsigned char>(term[0]), caseSens);
  for (int i = 0; i < len && ti < tlen; ++i) {
    if (normChar(static_cast<unsigned char>(s[i]), caseSens) == target) {
      ++ti;
      if (ti < tlen) target = normChar(static_cast<unsigned char>(term[ti]), caseSens);
    }
  }
  if (ti != tlen) return -1;

  if (len > 256 || tlen > 32) {
    // Fallback linear scan for oversized strings
    int score = 1200;
    int consec = 0;
    int firstHit = -1;
    int lastHit = -1;
    ti = 0;
    target = normChar(static_cast<unsigned char>(term[0]), caseSens);
    for (int i = 0; i < len && ti < tlen; ++i) {
      if (normChar(static_cast<unsigned char>(s[i]), caseSens) == target) {
        if (firstHit < 0) firstHit = i;
        const bool adj = (lastHit >= 0 && i == lastHit + 1);
        consec = adj ? (consec + 1) : 1;
        score += 50 + consec * 35 + (isWordBoundary(s, i) ? 95 : 0);
        if (lastHit >= 0 && !adj) score -= std::min(40, (i - lastHit - 1) * 3);
        lastHit = i;
        ++ti;
        if (ti < tlen) target = normChar(static_cast<unsigned char>(term[ti]), caseSens);
      }
    }
    return std::max(100, score - std::max(0, firstHit) * 2 - len);
  }

  constexpr int kNeg = -1000000000;
  int prevSc[256];
  int prevConsec[256];
  int curSc[256];
  int curConsec[256];

  const unsigned char t0 = normChar(static_cast<unsigned char>(term[0]), caseSens);
  for (int i = 0; i < len; ++i) {
    if (normChar(static_cast<unsigned char>(s[i]), caseSens) == t0) {
      prevSc[i] = 1200 + 50 + 35 + (isWordBoundary(s, i) ? 95 : 0) - i * 2;
      prevConsec[i] = 1;
    } else {
      prevSc[i] = kNeg;
      prevConsec[i] = 0;
    }
  }

  for (int j = 1; j < tlen; ++j) {
    const unsigned char tj = normChar(static_cast<unsigned char>(term[j]), caseSens);
    int bestJump = kNeg;
    int bestJumpIdx = -1;
    for (int i = 0; i < len; ++i) {
      curSc[i] = kNeg;
      curConsec[i] = 0;
      if (normChar(static_cast<unsigned char>(s[i]), caseSens) == tj) {
        const int bonus = (isWordBoundary(s, i) ? 95 : 0);
        int bestCand = kNeg;
        int bestC = 1;
        if (i > 0 && prevSc[i - 1] > kNeg / 2) {
          const int c = prevConsec[i - 1] + 1;
          bestCand = prevSc[i - 1] + 50 + c * 35 + bonus;
          bestC = c;
        }
        if (bestJump > kNeg / 2) {
          const int gap = i - bestJumpIdx - 1;
          const int jumpCand = bestJump + 50 + 35 + bonus - std::min(40, gap * 3);
          if (jumpCand > bestCand) {
            bestCand = jumpCand;
            bestC = 1;
          }
        }
        curSc[i] = bestCand;
        curConsec[i] = bestC;
      }
      if (prevSc[i] > kNeg / 2) {
        if (bestJump <= kNeg / 2 || prevSc[i] > bestJump - std::min(40, (i - bestJumpIdx) * 3)) {
          bestJump = prevSc[i];
          bestJumpIdx = i;
        }
      }
    }
    std::memcpy(prevSc, curSc, static_cast<size_t>(len) * sizeof(int));
    std::memcpy(prevConsec, curConsec, static_cast<size_t>(len) * sizeof(int));
  }

  int best = kNeg;
  for (int i = 0; i < len; ++i) {
    if (prevSc[i] > best) best = prevSc[i];
  }
  if (best <= kNeg / 2) return -1;
  return std::max(100, best - len);
}

inline int findBestSubstringBoundary(const char* hay, int hlen, const char* term, int tlen,
                                     int startPos, bool caseSens, bool& boundaryOut) {
  int firstPos = -1;
  boundaryOut = false;
  int pos = findSpan(hay, hlen, term, tlen, startPos, caseSens);
  while (pos >= 0) {
    if (firstPos < 0) firstPos = pos;
    if (isWordBoundary(hay, pos)) {
      boundaryOut = true;
      return pos;
    }
    pos = findSpan(hay, hlen, term, tlen, pos + 1, caseSens);
  }
  return firstPos;
}

inline int findBestSubstringQStr(const QString& s, const QString& term, Qt::CaseSensitivity cs) {
  int firstIdx = s.indexOf(term, 0, cs);
  int idx = firstIdx;
  while (idx >= 0) {
    if (isQCharBoundary(s, idx)) return idx;
    idx = s.indexOf(term, idx + 1, cs);
  }
  return firstIdx;
}

inline void fzfMarkOptimalQStr(const QString& s, const QString& term, bool caseSens,
                                 uint8_t* mask) {
  const int n = static_cast<int>(s.size());
  const int m = static_cast<int>(term.size());
  if (n <= 0 || m <= 0 || m > n) return;

  auto eqChar = [&](int si, int ti) -> bool {
    const QChar sc = s.at(si);
    const QChar tc = term.at(ti);
    return caseSens ? (sc == tc) : (sc.toLower() == tc.toLower());
  };

  if (n > 256 || m > 32) {
    int ti = 0;
    for (int i = 0; i < n && ti < m; ++i) {
      if (eqChar(i, ti)) { mask[i] = 1; ++ti; }
    }
    return;
  }

  constexpr int kNeg = -1000000000;
  int bufScA[256];
  int bufScB[256];
  int bufCA[256];
  int bufCB[256];
  int16_t trace[32 * 256];
  int* prev = bufScA;
  int* cur = bufScB;
  int* prevC = bufCA;
  int* curC = bufCB;

  for (int i = 0; i < n; ++i) {
    if (eqChar(i, 0)) {
      prev[i] = 1200 + 50 + 35 + (isQCharBoundary(s, i) ? 95 : 0) - i * 2;
      prevC[i] = 1;
    } else {
      prev[i] = kNeg;
      prevC[i] = 0;
    }
  }

  for (int j = 1; j < m; ++j) {
    int bestJump = kNeg;
    int bestJumpIdx = -1;
    int16_t* traceRow = trace + j * n;
    for (int i = 0; i < n; ++i) {
      cur[i] = kNeg;
      curC[i] = 0;
      traceRow[i] = -1;
      if (eqChar(i, j)) {
        const int bonus = isQCharBoundary(s, i) ? 95 : 0;
        int bestCand = kNeg;
        int bestC = 1;
        int fromIdx = -1;
        if (i > 0 && prev[i - 1] > kNeg / 2) {
          const int c = prevC[i - 1] + 1;
          bestCand = prev[i - 1] + 50 + c * 35 + bonus;
          bestC = c;
          fromIdx = i - 1;
        }
        if (bestJump > kNeg / 2) {
          const int gap = i - bestJumpIdx - 1;
          const int jumpCand = bestJump + 50 + 35 + bonus - std::min(40, gap * 3);
          if (jumpCand > bestCand) {
            bestCand = jumpCand;
            bestC = 1;
            fromIdx = bestJumpIdx;
          }
        }
        cur[i] = bestCand;
        curC[i] = bestC;
        traceRow[i] = static_cast<int16_t>(fromIdx);
      }
      if (prev[i] > kNeg / 2) {
        if (bestJump <= kNeg / 2 || prev[i] > bestJump - std::min(40, (i - bestJumpIdx) * 3)) {
          bestJump = prev[i];
          bestJumpIdx = i;
        }
      }
    }
    std::swap(prev, cur);
    std::swap(prevC, curC);
  }

  int bestIdx = -1;
  int bestScore = kNeg;
  for (int i = 0; i < n; ++i) {
    if (prev[i] > bestScore) {
      bestScore = prev[i];
      bestIdx = i;
    }
  }
  if (bestIdx < 0 || bestScore <= kNeg / 2) return;

  int curr = bestIdx;
  for (int j = m - 1; j >= 0 && curr >= 0; --j) {
    mask[curr] = 1;
    curr = (j > 0) ? static_cast<int>(trace[j * n + curr]) : -1;
  }
}

inline uint32_t leadingNumberSkip(const char* s, uint32_t len) {
  uint32_t i = 0;
  while (i < len && (s[i] == ' ' || s[i] == '\t')) ++i;
  uint32_t digitsStart = i;
  while (i < len && s[i] >= '0' && s[i] <= '9') ++i;
  if (i == digitsStart || i >= len || s[i] != '.') return 0;
  ++i;
  uint32_t wsStart = i;
  while (i < len && (s[i] == ' ' || s[i] == '\t')) ++i;
  return (i > wsStart) ? i : 0;
}

inline int compareSpanCi(const char* a, uint32_t alen, const char* b, uint32_t blen) {
  const uint32_t lim = std::min(alen, blen);
  for (uint32_t i = 0; i < lim; ++i) {
    const unsigned char ca = normChar(static_cast<unsigned char>(a[i]), false);
    const unsigned char cb = normChar(static_cast<unsigned char>(b[i]), false);
    if (ca != cb) return ca < cb ? -1 : 1;
  }
  if (alen != blen) return alen < blen ? -1 : 1;
  return 0;
}

} // namespace

LauncherModel::LauncherModel(QObject* parent) : QAbstractListModel(parent) {
  m_rxTimer.setInterval(2500);
  m_rxTimer.setSingleShot(true);
  connect(&m_rxTimer, &QTimer::timeout, this, &LauncherModel::onRxTimeout);
}

LauncherModel::~LauncherModel() {
  closeClientSocket(false);
  if (m_acceptNotifier) {
    delete m_acceptNotifier;
    m_acceptNotifier = nullptr;
  }
  if (m_serverFd >= 0) {
    ::close(m_serverFd);
    m_serverFd = -1;
  }
  unlinkOwnedSocket();
}

LauncherModel::MatchMode LauncherModel::parseMatchMode(const QString& mode) {
  const QString low = mode.trimmed().toLower();
  if (low == QLatin1String("prefix")) return MatchMode::Prefix;
  if (low == QLatin1String("exact")) return MatchMode::Exact;
  if (low == QLatin1String("substring") || low == QLatin1String("normal")) return MatchMode::Substring;
  return MatchMode::Fuzzy;
}

QString LauncherModel::matchingMode() const {
  switch (m_matchMode) {
    case MatchMode::Prefix: return QStringLiteral("prefix");
    case MatchMode::Exact: return QStringLiteral("exact");
    case MatchMode::Substring: return QStringLiteral("substring");
    case MatchMode::Fuzzy:
    default: return QStringLiteral("fuzzy");
  }
}

void LauncherModel::setMatchingMode(const QString& mode) {
  MatchMode parsed = parseMatchMode(mode);
  if (m_matchMode == parsed) return;
  m_matchMode = parsed;
  emit matchingModeChanged();
  refilter();
}

void LauncherModel::setCaseSensitive(bool cs) {
  if (m_caseSensitive == cs) return;
  m_caseSensitive = cs;
  emit caseSensitiveChanged();
  refilter();
}

void LauncherModel::setSortEnabled(bool enabled) {
  if (m_sortEnabled == enabled) return;
  m_sortEnabled = enabled;
  emit sortEnabledChanged();
  refilter();
}

void LauncherModel::applyMatchOptions(const QString& mode, bool cs, bool sortEn) {
  MatchMode parsed = parseMatchMode(mode);
  if (m_matchMode != parsed) {
    m_matchMode = parsed;
    emit matchingModeChanged();
  }
  if (m_caseSensitive != cs) {
    m_caseSensitive = cs;
    emit caseSensitiveChanged();
  }
  if (m_sortEnabled != sortEn) {
    m_sortEnabled = sortEn;
    emit sortEnabledChanged();
  }
}

LauncherModel::Span LauncherModel::appendBlob(const char* ptr, uint32_t len) {
  if (len == 0) return {0, 0};
  const uint32_t off = static_cast<uint32_t>(m_blob.size());
  m_blob.append(ptr, static_cast<qsizetype>(len));
  return {off, len};
}

LauncherModel::Span LauncherModel::appendUtf8(const QByteArray& bytes) {
  return appendBlob(bytes.constData(), static_cast<uint32_t>(bytes.size()));
}

QString LauncherModel::decodeSpan(uint32_t off, uint32_t len) const {
  if (len == 0) return {};
  return QString::fromUtf8(m_blob.constData() + off, static_cast<qsizetype>(len));
}

QByteArray LauncherModel::stripPangoUtf8(const char* s, int len) {
  QByteArray out;
  out.reserve(len);
  for (int i = 0; i < len; ++i) {
    char c = s[i];
    if (c == '<') {
      if (i + 1 < len && (std::isalpha(static_cast<unsigned char>(s[i + 1])) || s[i + 1] == '/')) {
        const void* close = std::memchr(s + i + 1, '>', static_cast<size_t>(len - i - 1));
        if (close != nullptr) {
          i = static_cast<int>(static_cast<const char*>(close) - s);
          continue;
        }
      }
      out.append(c);
      continue;
    }
    if (c == '&') {
      if (i + 4 < len && std::memcmp(s + i, "&amp;", 5) == 0) { out.append('&'); i += 4; continue; }
      if (i + 3 < len && std::memcmp(s + i, "&lt;", 4) == 0) { out.append('<'); i += 3; continue; }
      if (i + 3 < len && std::memcmp(s + i, "&gt;", 4) == 0) { out.append('>'); i += 3; continue; }
    }
    out.append(c);
  }
  return out;
}

int LauncherModel::rowCount(const QModelIndex& parent) const {
  if (parent.isValid()) return 0;
  return static_cast<int>(m_filtered.size());
}

QVariant LauncherModel::data(const QModelIndex& index, int role) const {
  if (!index.isValid()) return {};
  const int row = index.row();
  if (row < 0 || row >= static_cast<int>(m_filtered.size())) return {};

  const ScoredRow& sr = m_filtered[row];
  if (sr.idx < 0 || static_cast<size_t>(sr.idx) >= m_entries.size()) return {};
  const Entry& e = m_entries[sr.idx];
  switch (role) {
    case LabelRole: return decodeSpan(e.labelOff, e.labelLen);
    case SubtextRole: return decodeSpan(e.subOff, e.subLen);
    case IconRole: return decodeSpan(e.iconOff, e.iconLen);
    case ActionRole: return decodeSpan(e.actionOff, e.actionLen);
    case ActiveRole: return e.isActive;
    case RowNumberRole: return row + 1;
    case OriginalIndexRole: return e.baseOrder;
    case ScoreRole: return sr.score;
    case HighlightedLabelRole: return buildHighlightedLabel(decodeSpan(e.labelOff, e.labelLen));
    default: return {};
  }
}

QHash<int, QByteArray> LauncherModel::roleNames() const {
  static const QHash<int, QByteArray> kRoles = {
    {LabelRole, "label"},
    {SubtextRole, "subtext"},
    {IconRole, "icon"},
    {ActionRole, "actionValue"},
    {ActiveRole, "isActive"},
    {RowNumberRole, "rowNumber"},
    {OriginalIndexRole, "originalIndex"},
    {ScoreRole, "score"},
    {HighlightedLabelRole, "highlightedLabel"},
  };
  return kRoles;
}

void LauncherModel::setQuery(const QString& query) {
  if (m_query == query) return;
  m_query = query;
  emit queryChanged();
  refilter();
}

void LauncherModel::setCategoryFilter(const QString& category) {
  const QString norm = category.trimmed().toLower();
  if (m_categoryFilter == norm) return;
  m_categoryFilter = norm;
  emit categoryFilterChanged();
  if (!m_entries.empty()) refilter();
}

static bool entryMatchesCategory(const char* blob, uint32_t catOff, uint32_t catLen, const QByteArray& wantLower) {
  if (wantLower.isEmpty() || wantLower == "all") return true;
  if (catLen == 0) return false;
  const char* p = blob + catOff;
  const char* end = p + catLen;
  while (p < end) {
    while (p < end && (*p == ',' || *p == ' ' || *p == '\t')) ++p;
    const char* tokStart = p;
    while (p < end && *p != ',' && *p != ' ' && *p != '\t') ++p;
    const int tokLen = static_cast<int>(p - tokStart);
    if (tokLen == wantLower.size()) {
      bool eq = true;
      for (int i = 0; i < tokLen; ++i) {
        const unsigned char ch = static_cast<unsigned char>(tokStart[i]);
        const unsigned char lc = (ch >= 'A' && ch <= 'Z') ? static_cast<unsigned char>(ch + 32) : ch;
        if (lc != static_cast<unsigned char>(wantLower[i])) {
          eq = false;
          break;
        }
      }
      if (eq) return true;
    }
  }
  return false;
}

void LauncherModel::loadItems(const QVariantList& items) {
  m_fromLoadItems = true;
  m_entries.clear();
  m_blob.clear();
  m_entries.reserve(items.size());
  m_blob.reserve(items.size() * 72);

  int order = 0;
  for (const QVariant& v : items) {
    const QVariantMap m = v.toMap();
    const QByteArray labelB = m.value(QStringLiteral("label")).toString().toUtf8();
    const QByteArray subB = m.value(QStringLiteral("subtext")).toString().toUtf8();
    const QByteArray iconB = m.value(QStringLiteral("icon")).toString().toUtf8();
    const QVariant actVar = m.value(QStringLiteral("actionValue"));
    const QByteArray actionB = actVar.isValid() ? actVar.toString().toUtf8() : labelB;
    const QByteArray kwB = m.value(QStringLiteral("keywords")).toString().toUtf8();
    const QString tagsStr = m.value(QStringLiteral("tags")).toString().trimmed();
    const QString catStr = tagsStr.isEmpty() ? m.value(QStringLiteral("category")).toString().trimmed() : tagsStr;
    const QByteArray catB = catStr.toLower().toUtf8();

    Entry e;
    Span ls = appendUtf8(labelB);
    Span ss = appendUtf8(subB);
    Span is = appendUtf8(iconB);
    Span as = (actVar.isValid() && actionB != labelB) ? appendUtf8(actionB) : ls;
    Span cs = catB.isEmpty() ? Span{0, 0} : appendUtf8(catB);

    e.labelOff = ls.off; e.labelLen = ls.len;
    e.subOff = ss.off; e.subLen = ss.len;
    e.iconOff = is.off; e.iconLen = is.len;
    e.actionOff = as.off; e.actionLen = as.len;
    e.catOff = cs.off; e.catLen = cs.len;
    e.isActive = m.value(QStringLiteral("isActive"), false).toBool();
    e.baseOrder = order++;
    e.frecency = m_frecency.isEmpty() ? 0 : frecencyBoost(QString::fromUtf8(actionB));

    if (subB.isEmpty() && kwB.isEmpty()) {
      e.hayOff = e.labelOff;
      e.hayLen = e.labelLen;
    } else {
      QByteArray hay = labelB;
      if (!subB.isEmpty()) { hay.append(' '); hay.append(subB); }
      if (!kwB.isEmpty()) { hay.append(' '); hay.append(kwB); }
      Span hs = appendUtf8(hay);
      e.hayOff = hs.off;
      e.hayLen = hs.len;
    }
    m_entries.push_back(e);
  }

  refilter();
  emit totalCountChanged();
}

void LauncherModel::refreshEntryFrecencies() {
  if (m_entries.empty()) return;
  if (m_frecency.isEmpty()) {
    for (Entry& e : m_entries) e.frecency = 0;
    return;
  }
  for (Entry& e : m_entries) {
    e.frecency = frecencyBoost(decodeSpan(e.actionOff, e.actionLen));
  }
}

void LauncherModel::parseTsvBlobEntries(uint32_t blobEnd, const QByteArray& activeMatchUtf8, int& activeRow) {
  // Structured TSV: id \t label [\t subtext [\t icon [\t keywords [\t flags]]]]
  m_entries.clear();
  m_entries.reserve(std::max<size_t>(16, blobEnd / 32));
  activeRow = -1;
  int order = 0;

  uint32_t pos = 0;
  while (pos < blobEnd) {
    const char* rawBase = m_blob.constData();
    const void* nl = std::memchr(rawBase + pos, '\n', blobEnd - pos);
    uint32_t lineEnd = nl ? static_cast<uint32_t>(static_cast<const char*>(nl) - rawBase) : blobEnd;
    uint32_t lineLen = lineEnd - pos;
    if (lineLen > 0 && rawBase[pos + lineLen - 1] == '\r') --lineLen;
    const uint32_t lineOff = pos;
    pos = lineEnd + 1;
    if (lineLen == 0) continue;

    Span cols[6]{};
    int colCount = 0;
    uint32_t cur = lineOff;
    uint32_t rem = lineLen;
    while (colCount < 6) {
      if (colCount == 5) {
        cols[colCount++] = {cur, rem};
        break;
      }
      const void* tab = std::memchr(rawBase + cur, '\t', rem);
      if (!tab) {
        cols[colCount++] = {cur, rem};
        break;
      }
      const uint32_t clen = static_cast<uint32_t>(static_cast<const char*>(tab) - (rawBase + cur));
      cols[colCount++] = {cur, clen};
      cur += clen + 1;
      rem -= clen + 1;
    }

    Entry e;
    e.actionOff = cols[0].off;
    e.actionLen = cols[0].len;
    if (colCount >= 2 && cols[1].len > 0) {
      e.labelOff = cols[1].off;
      e.labelLen = cols[1].len;
    } else {
      e.labelOff = cols[0].off;
      e.labelLen = cols[0].len;
    }
    if (colCount >= 3) { e.subOff = cols[2].off; e.subLen = cols[2].len; }
    if (colCount >= 4) { e.iconOff = cols[3].off; e.iconLen = cols[3].len; }
    const Span kwSpan = (colCount >= 5) ? cols[4] : Span{0, 0};
    if (colCount >= 6 && cols[5].len > 0) {
      if (findSpan(rawBase + cols[5].off, static_cast<int>(cols[5].len), "active", 6, 0, false) >= 0) {
        e.isActive = true;
        if (activeRow < 0) activeRow = order;
      }
    }

    if (e.subLen == 0 && kwSpan.len == 0) {
      e.hayOff = e.labelOff;
      e.hayLen = e.labelLen;
    } else {
      QByteArray hay;
      hay.reserve(static_cast<qsizetype>(e.labelLen + 1 + e.subLen + 1 + kwSpan.len));
      hay.append(rawBase + e.labelOff, static_cast<qsizetype>(e.labelLen));
      if (e.subLen > 0) { hay.append(' '); hay.append(rawBase + e.subOff, static_cast<qsizetype>(e.subLen)); }
      if (kwSpan.len > 0) { hay.append(' '); hay.append(rawBase + kwSpan.off, static_cast<qsizetype>(kwSpan.len)); }
      Span hs = appendUtf8(hay);
      e.hayOff = hs.off;
      e.hayLen = hs.len;
    }

    const char* data = m_blob.constData();
    if (!activeMatchUtf8.isEmpty() && !e.isActive) {
      const int amLen = activeMatchUtf8.size();
      const char* amPtr = activeMatchUtf8.constData();
      if ((static_cast<int>(e.actionLen) == amLen && std::memcmp(data + e.actionOff, amPtr, amLen) == 0) ||
          (static_cast<int>(e.labelLen) == amLen && std::memcmp(data + e.labelOff, amPtr, amLen) == 0)) {
        e.isActive = true;
        activeRow = order;
      }
    }

    e.baseOrder = order++;
    e.frecency = m_frecency.isEmpty() ? 0 : frecencyBoost(decodeSpan(e.actionOff, e.actionLen));
    m_entries.push_back(e);
  }
}

void LauncherModel::parseJsonlBlobEntries(uint32_t blobEnd, const QByteArray& activeMatchUtf8, int& activeRow) {
  m_entries.clear();
  m_entries.reserve(std::max<size_t>(16, blobEnd / 48));
  activeRow = -1;
  int order = 0;

  uint32_t pos = 0;
  while (pos < blobEnd) {
    const char* rawBase = m_blob.constData();
    const void* nl = std::memchr(rawBase + pos, '\n', blobEnd - pos);
    uint32_t lineEnd = nl ? static_cast<uint32_t>(static_cast<const char*>(nl) - rawBase) : blobEnd;
    uint32_t lineLen = lineEnd - pos;
    if (lineLen > 0 && rawBase[pos + lineLen - 1] == '\r') --lineLen;
    const uint32_t lineOff = pos;
    pos = lineEnd + 1;
    if (lineLen == 0) continue;

    QJsonParseError err{};
    const QJsonDocument doc = QJsonDocument::fromJson(QByteArray::fromRawData(rawBase + lineOff, static_cast<qsizetype>(lineLen)), &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) continue;
    const QJsonObject obj = doc.object();
    const QByteArray labelB = obj.value(QStringLiteral("label")).toString().toUtf8();
    const QByteArray idB = obj.contains(QStringLiteral("id")) ? obj.value(QStringLiteral("id")).toString().toUtf8() : labelB;
    const QByteArray subB = obj.value(QStringLiteral("subtext")).toString().toUtf8();
    const QByteArray iconB = obj.value(QStringLiteral("icon")).toString().toUtf8();
    const QByteArray kwB = obj.value(QStringLiteral("keywords")).toString().toUtf8();
    if (labelB.isEmpty() && idB.isEmpty()) continue;

    Entry e;
    Span ls = appendUtf8(labelB.isEmpty() ? idB : labelB);
    Span as = (idB == labelB || idB.isEmpty()) ? ls : appendUtf8(idB);
    Span ss = appendUtf8(subB);
    Span is = appendUtf8(iconB);
    e.labelOff = ls.off; e.labelLen = ls.len;
    e.actionOff = as.off; e.actionLen = as.len;
    e.subOff = ss.off; e.subLen = ss.len;
    e.iconOff = is.off; e.iconLen = is.len;
    e.isActive = obj.value(QStringLiteral("active")).toBool(false);
    if (e.isActive && activeRow < 0) activeRow = order;

    if (subB.isEmpty() && kwB.isEmpty()) {
      e.hayOff = e.labelOff;
      e.hayLen = e.labelLen;
    } else {
      QByteArray hay = labelB.isEmpty() ? idB : labelB;
      if (!subB.isEmpty()) { hay.append(' '); hay.append(subB); }
      if (!kwB.isEmpty()) { hay.append(' '); hay.append(kwB); }
      Span hs = appendUtf8(hay);
      e.hayOff = hs.off;
      e.hayLen = hs.len;
    }

    if (!activeMatchUtf8.isEmpty() && !e.isActive) {
      if (idB == activeMatchUtf8 || labelB == activeMatchUtf8) {
        e.isActive = true;
        activeRow = order;
      }
    }

    e.baseOrder = order++;
    e.frecency = m_frecency.isEmpty() ? 0 : frecencyBoost(QString::fromUtf8(idB));
    m_entries.push_back(e);
  }
}

void LauncherModel::parseRawBlobEntries(uint32_t blobEnd, bool stripMarkup, bool parseNumbers,
                                        const QByteArray& activeMatchUtf8, int& activeRow,
                                        const QString& inputFormat) {
  if (inputFormat == QLatin1String("tsv")) {
    parseTsvBlobEntries(blobEnd, activeMatchUtf8, activeRow);
    return;
  }
  if (inputFormat == QLatin1String("jsonl")) {
    parseJsonlBlobEntries(blobEnd, activeMatchUtf8, activeRow);
    return;
  }
  m_entries.clear();
  m_entries.reserve(std::max<size_t>(16, blobEnd / 32));
  activeRow = -1;
  int order = 0;

  uint32_t pos = 0;
  while (pos < blobEnd) {
    const char* rawBase = m_blob.constData();
    const void* nl = std::memchr(rawBase + pos, '\n', blobEnd - pos);
    uint32_t lineEnd = nl ? static_cast<uint32_t>(static_cast<const char*>(nl) - rawBase) : blobEnd;
    uint32_t lineLen = lineEnd - pos;
    if (lineLen > 0 && rawBase[pos + lineLen - 1] == '\r') --lineLen;
    const uint32_t lineOff = pos;
    pos = lineEnd + 1;

    if (lineLen == 0) continue;

    Entry e;
    uint32_t cleanOff = lineOff;
    uint32_t cleanLen = lineLen;

    if (stripMarkup && std::memchr(rawBase + lineOff, '<', lineLen) != nullptr) {
      QByteArray stripped = stripPangoUtf8(rawBase + lineOff, static_cast<int>(lineLen));
      if (stripped.isEmpty()) continue;
      Span cs = appendUtf8(stripped);
      cleanOff = cs.off;
      cleanLen = cs.len;
    }

    const char* data = m_blob.constData();
    e.actionOff = cleanOff;
    e.actionLen = cleanLen;

    const void* t1 = std::memchr(data + cleanOff, '\t', cleanLen);
    if (t1 != nullptr) {
      const uint32_t p1 = static_cast<uint32_t>(static_cast<const char*>(t1) - (data + cleanOff));
      e.iconOff = cleanOff;
      e.iconLen = p1;
      const uint32_t remStart = cleanOff + p1 + 1;
      const uint32_t remLen = cleanLen - p1 - 1;
      const void* t2 = std::memchr(data + remStart, '\t', remLen);
      if (t2 != nullptr) {
        const uint32_t p2 = static_cast<uint32_t>(static_cast<const char*>(t2) - (data + remStart));
        e.labelOff = remStart;
        e.labelLen = p2;
        e.subOff = remStart + p2 + 1;
        e.subLen = remLen - p2 - 1;
      } else {
        e.labelOff = remStart;
        e.labelLen = remLen;
      }
    } else if (parseNumbers) {
      const uint32_t skip = leadingNumberSkip(data + cleanOff, cleanLen);
      e.labelOff = cleanOff + skip;
      e.labelLen = cleanLen - skip;
    } else {
      e.labelOff = cleanOff;
      e.labelLen = cleanLen;
    }

    if (e.subLen == 0) {
      e.hayOff = e.labelOff;
      e.hayLen = e.labelLen;
    } else {
      QByteArray hay;
      hay.reserve(static_cast<qsizetype>(e.labelLen + 1 + e.subLen));
      hay.append(data + e.labelOff, static_cast<qsizetype>(e.labelLen));
      hay.append(' ');
      hay.append(data + e.subOff, static_cast<qsizetype>(e.subLen));
      Span hs = appendUtf8(hay);
      e.hayOff = hs.off;
      e.hayLen = hs.len;
      data = m_blob.constData();
    }

    if (!activeMatchUtf8.isEmpty()) {
      const int amLen = activeMatchUtf8.size();
      const char* amPtr = activeMatchUtf8.constData();
      const bool labelMatch = (static_cast<int>(e.labelLen) == amLen &&
                               std::memcmp(data + e.labelOff, amPtr, amLen) == 0);
      const bool actMatch = (static_cast<int>(e.actionLen) == amLen &&
                             std::memcmp(data + e.actionOff, amPtr, amLen) == 0);
      if (labelMatch || actMatch) {
        e.isActive = true;
        activeRow = order;
      }
    }

    e.baseOrder = order++;
    e.frecency = m_frecency.isEmpty() ? 0 : frecencyBoost(decodeSpan(e.actionOff, e.actionLen));
    m_entries.push_back(e);
  }
}

void LauncherModel::clear() {
  const bool hadFilter = !m_categoryFilter.isEmpty();
  if (hadFilter) {
    m_categoryFilter.clear();
    emit categoryFilterChanged();
  }
  if (!m_entries.empty() || !m_filtered.empty() || !m_blob.isEmpty()) {
    beginResetModel();
    std::vector<Entry>().swap(m_entries);
    std::vector<ScoredRow>().swap(m_filtered);
    QByteArray().swap(m_blob);
    endResetModel();
    if (!m_query.isEmpty()) {
      m_query.clear();
      emit queryChanged();
    }
    emit countChanged();
    emit totalCountChanged();
  }
}

QString LauncherModel::actionAt(int row) const {
  if (row < 0 || row >= static_cast<int>(m_filtered.size())) return {};
  const int idx = m_filtered[row].idx;
  if (idx < 0 || static_cast<size_t>(idx) >= m_entries.size()) return {};
  const Entry& e = m_entries[idx];
  return decodeSpan(e.actionOff, e.actionLen);
}

QString LauncherModel::labelAt(int row) const {
  if (row < 0 || row >= static_cast<int>(m_filtered.size())) return {};
  const int idx = m_filtered[row].idx;
  if (idx < 0 || static_cast<size_t>(idx) >= m_entries.size()) return {};
  const Entry& e = m_entries[idx];
  return decodeSpan(e.labelOff, e.labelLen);
}

QString LauncherModel::formatSelection(int row, const QString& formatSpec) const {
  if (row < 0 || row >= static_cast<int>(m_filtered.size())) return {};
  const int idx = m_filtered[row].idx;
  if (idx < 0 || static_cast<size_t>(idx) >= m_entries.size()) return {};
  const Entry& e = m_entries[idx];
  const QString spec = formatSpec.isEmpty() ? QStringLiteral("s") : formatSpec;
  if (spec == QLatin1String("l")) return decodeSpan(e.labelOff, e.labelLen);
  if (spec == QLatin1String("i")) return QString::number(e.baseOrder);
  if (spec == QLatin1String("d")) return QString::number(e.baseOrder + 1);
  if (spec == QLatin1String("n")) return QString::number(row);
  if (spec == QLatin1String("q")) return m_query;
  return decodeSpan(e.actionOff, e.actionLen);
}

QVariantMap LauncherModel::rowAt(int row) const {
  QVariantMap map;
  if (row < 0 || row >= static_cast<int>(m_filtered.size())) return map;
  const int idx = m_filtered[row].idx;
  if (idx < 0 || static_cast<size_t>(idx) >= m_entries.size()) return map;
  const Entry& e = m_entries[idx];
  map[QStringLiteral("label")] = decodeSpan(e.labelOff, e.labelLen);
  map[QStringLiteral("subtext")] = decodeSpan(e.subOff, e.subLen);
  map[QStringLiteral("icon")] = decodeSpan(e.iconOff, e.iconLen);
  map[QStringLiteral("actionValue")] = decodeSpan(e.actionOff, e.actionLen);
  map[QStringLiteral("isActive")] = e.isActive;
  map[QStringLiteral("rowNumber")] = row + 1;
  map[QStringLiteral("originalIndex")] = e.baseOrder;
  return map;
}

void LauncherModel::setHistoryPath(const QString& path) {
  if (m_historyPath == path) return;
  m_historyPath = path;
  emit historyPathChanged();
  loadHistory();
  refreshEntryFrecencies();
  if (!m_entries.empty()) refilter();
}

void LauncherModel::setHighlightColor(const QString& color) {
  if (m_highlightColor == color) return;
  m_highlightColor = color;
  emit highlightColorChanged();
  if (!m_filtered.empty()) {
    emit dataChanged(index(0), index(static_cast<int>(m_filtered.size()) - 1), {HighlightedLabelRole});
  }
}

QString LauncherModel::buildHighlightedLabel(const QString& label) const {
  const QString trimmed = m_query.trimmed();
  if (trimmed.isEmpty() || label.isEmpty()) return label.toHtmlEscaped();

  const QStringList terms = trimmed.split(QLatin1Char(' '), Qt::SkipEmptyParts);
  if (terms.isEmpty()) return label.toHtmlEscaped();

  uint8_t stackMask[256];
  std::vector<uint8_t> heapMask;
  uint8_t* mask = stackMask;
  const qsizetype labelLen = label.size();
  if (labelLen <= 256) {
    std::memset(stackMask, 0, static_cast<size_t>(labelLen));
  } else {
    heapMask.assign(static_cast<size_t>(labelLen), 0);
    mask = heapMask.data();
  }
  const Qt::CaseSensitivity cs = m_caseSensitive ? Qt::CaseSensitive : Qt::CaseInsensitive;

  for (const QString& term : terms) {
    if (m_matchMode == MatchMode::Exact) {
      if (QString::compare(label, term, cs) == 0) {
        std::memset(mask, 1, static_cast<size_t>(labelLen));
      }
      continue;
    }
    if (m_matchMode == MatchMode::Prefix) {
      if (label.startsWith(term, cs)) {
        const qsizetype lim = std::min(labelLen, term.size());
        for (qsizetype i = 0; i < lim; ++i) mask[i] = 1;
      }
      continue;
    }
    const int hit = findBestSubstringQStr(label, term, cs);
    if (hit >= 0) {
      const qsizetype end = std::min(labelLen, static_cast<qsizetype>(hit) + term.size());
      for (qsizetype i = hit; i < end; ++i) mask[i] = 1;
    } else if (m_matchMode == MatchMode::Fuzzy) {
      fzfMarkOptimalQStr(label, term, m_caseSensitive, mask);
    }
  }

  QString hex = m_highlightColor.trimmed().toHtmlEscaped();
  if (hex.isEmpty()) hex = QStringLiteral("#a63232");

  QString out;
  out.reserve(labelLen + 48);
  bool inSpan = false;
  for (int i = 0; i < labelLen; ++i) {
    const bool hit = (mask[i] != 0);
    if (hit && !inSpan) {
      out.append(QStringLiteral("<b><font color=\""));
      out.append(hex);
      out.append(QStringLiteral("\">"));
      inSpan = true;
    } else if (!hit && inSpan) {
      out.append(QStringLiteral("</font></b>"));
      inSpan = false;
    }
    const QChar c = label.at(i);
    if (c == QLatin1Char('&')) out.append(QStringLiteral("&amp;"));
    else if (c == QLatin1Char('<')) out.append(QStringLiteral("&lt;"));
    else if (c == QLatin1Char('>')) out.append(QStringLiteral("&gt;"));
    else if (c == QLatin1Char('"')) out.append(QStringLiteral("&quot;"));
    else out.append(c);
  }
  if (inSpan) out.append(QStringLiteral("</font></b>"));
  return out;
}

int LauncherModel::frecencyBoost(const QString& actionKey) const {
  if (actionKey.isEmpty() || m_frecency.isEmpty()) return 0;
  int v = m_frecency.value(actionKey, 0);
  if (v > 0) return v;
  if (actionKey.endsWith(QStringLiteral(".desktop"))) {
    return m_frecency.value(actionKey.chopped(8), 0);
  }
  return m_frecency.value(actionKey + QStringLiteral(".desktop"), 0);
}

void LauncherModel::loadHistory() {
  m_frecency.clear();
  if (m_historyPath.isEmpty()) return;
  QFile f(m_historyPath);
  if (!f.open(QIODevice::ReadOnly)) return;
  const QList<QByteArray> lines = f.readAll().split('\n');
  for (const QByteArray& raw : lines) {
    const QByteArray line = raw.trimmed();
    if (line.isEmpty()) continue;
    const int tab = line.indexOf('\t');
    if (tab <= 0) continue;
    bool ok = false;
    const int cnt = line.left(tab).toInt(&ok);
    const QString key = QString::fromUtf8(line.mid(tab + 1)).trimmed();
    if (ok && cnt > 0 && !key.isEmpty()) m_frecency[key] = std::max(m_frecency.value(key, 0), cnt);
  }
}

void LauncherModel::saveHistory() const {
  if (m_historyPath.isEmpty()) return;
  QFileInfo fi(m_historyPath);
  QDir().mkpath(fi.absolutePath());
  QSaveFile out(m_historyPath);
  if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate)) return;
  for (auto it = m_frecency.constBegin(); it != m_frecency.constEnd(); ++it) {
    if (it.value() <= 0 || it.key().isEmpty()) continue;
    const QByteArray row = QByteArray::number(it.value()) + '\t' + it.key().toUtf8() + '\n';
    out.write(row);
  }
  out.commit();
}

void LauncherModel::recordLaunch(const QString& key) {
  if (key.isEmpty()) return;
  const int nextVal = frecencyBoost(key) + 1;
  m_frecency[key] = nextVal;
  if (key.endsWith(QStringLiteral(".desktop"))) {
    m_frecency.remove(key.chopped(8));
  }
  refreshEntryFrecencies();
  saveHistory();
}

int LauncherModel::scoreSingleTerm(const char* hay, int hlen,
                                   const char* label, int llen,
                                   const char* term, int tlen,
                                   MatchMode mode, bool caseSens,
                                   bool& matchedInLabelOut) {
  if (tlen <= 0) {
    matchedInLabelOut = true;
    return 1;
  }

  if (equalSpan(label, llen, term, tlen, caseSens)) {
    matchedInLabelOut = true;
    return 100000;
  }
  if (mode == MatchMode::Exact) {
    matchedInLabelOut = false;
    return -1;
  }

  if (startsWithSpan(label, llen, term, tlen, caseSens)) {
    matchedInLabelOut = true;
    return 50000 - llen;
  }
  if (mode == MatchMode::Prefix) {
    matchedInLabelOut = false;
    return -1;
  }

  bool boundaryHit = false;
  const int lpos = findBestSubstringBoundary(label, llen, term, tlen, 1, caseSens, boundaryHit);
  if (lpos > 0) {
    matchedInLabelOut = true;
    if (boundaryHit) return 32000 - lpos * 4;
    return 20000 - lpos * 4;
  }

  if (mode != MatchMode::Substring) {
    const int lfzf = fzfOptimalBytes(label, llen, term, tlen, caseSens);
    if (lfzf >= 0) {
      matchedInLabelOut = true;
      return 6000 + lfzf;
    }
  }

  // Secondary fields (subtext/keywords/desktop-id): match contiguous substrings only
  // so scattered letters across unrelated descriptions/categories never pollute results.
  matchedInLabelOut = false;
  if (hay != label || hlen != llen) {
    bool secBoundary = false;
    const int hpos = findBestSubstringBoundary(hay, hlen, term, tlen, 0, caseSens, secBoundary);
    if (hpos >= 0) {
      if (secBoundary) return 12000 - hpos * 2;
      return 8000 - hpos;
    }
  }

  return -1;
}

int LauncherModel::scoreTerms(const char* blob, const Entry& e,
                              const std::vector<QByteArray>& terms,
                              MatchMode mode, bool caseSens,
                              bool& labelMatchedOut) {
  const char* hay = blob + e.hayOff;
  const int hlen = static_cast<int>(e.hayLen);
  const char* label = blob + e.labelOff;
  const int llen = static_cast<int>(e.labelLen);

  int sum = 0;
  labelMatchedOut = true;
  for (const QByteArray& term : terms) {
    bool inLabel = false;
    const int s = scoreSingleTerm(hay, hlen, label, llen,
                                  term.constData(), static_cast<int>(term.size()),
                                  mode, caseSens, inLabel);
    if (s < 0) return -1;
    if (!inLabel) labelMatchedOut = false;
    sum += s;
  }
  return sum;
}

void LauncherModel::refilter() {
  QElapsedTimer timer;
  timer.start();

  const QString trimmed = m_query.trimmed();
  std::vector<QByteArray> terms;
  if (!trimmed.isEmpty()) {
    const QByteArray rawQ = m_caseSensitive ? trimmed.toUtf8() : trimmed.toLower().toUtf8();
    const QList<QByteArray> parts = rawQ.split(' ');
    for (const QByteArray& p : parts) {
      if (!p.isEmpty()) terms.push_back(p);
    }
  }

  std::vector<ScoredRow> next;
  const int n = static_cast<int>(m_entries.size());
  next.reserve(n);

  const char* blob = m_blob.constData();
  const QByteArray catFilterBytes = m_categoryFilter.toUtf8();

  if (terms.empty()) {
    for (int i = 0; i < n; ++i) {
      const Entry& e = m_entries[i];
      if (!entryMatchesCategory(blob, e.catOff, e.catLen, catFilterBytes)) continue;
      next.push_back({i, 0, m_sortEnabled ? e.frecency : 0, true});
    }
    if (m_sortEnabled) {
      std::stable_sort(next.begin(), next.end(), [this, blob](const ScoredRow& a, const ScoredRow& b) {
        if (a.freq != b.freq) return a.freq > b.freq;
        if (m_fromLoadItems) {
          const Entry& ea = m_entries[a.idx];
          const Entry& eb = m_entries[b.idx];
          const int cmp = compareSpanCi(blob + ea.labelOff, ea.labelLen, blob + eb.labelOff, eb.labelLen);
          if (cmp != 0) return cmp < 0;
        }
        return m_entries[a.idx].baseOrder < m_entries[b.idx].baseOrder;
      });
    }
  } else {
    for (int i = 0; i < n; ++i) {
      const Entry& e = m_entries[i];
      if (!entryMatchesCategory(blob, e.catOff, e.catLen, catFilterBytes)) continue;
      bool inLabel = false;
      const int s = scoreTerms(blob, e, terms, m_matchMode, m_caseSensitive, inLabel);
      if (s < 0) continue;
      next.push_back({i, s, e.frecency, inLabel});
    }
    if (m_sortEnabled) {
      std::stable_sort(next.begin(), next.end(), [this](const ScoredRow& a, const ScoredRow& b) {
        if (a.labelMatch != b.labelMatch) return a.labelMatch;
        if (a.freq != b.freq) return a.freq > b.freq;
        if (a.score != b.score) return a.score > b.score;
        return m_entries[a.idx].baseOrder < m_entries[b.idx].baseOrder;
      });
    }
  }

  const int prevCount = static_cast<int>(m_filtered.size());
  beginResetModel();
  m_filtered = std::move(next);
  endResetModel();

  m_lastFilterUs = timer.nsecsElapsed() / 1000;
  emit lastFilterUsChanged();
  if (prevCount != static_cast<int>(m_filtered.size())) emit countChanged();
}

void LauncherModel::unlinkOwnedSocket() {
  if (m_socketPath.isEmpty() || m_serverIno == 0) return;
  const QByteArray pathUtf8 = m_socketPath.toUtf8();
  struct stat st{};
  if (::lstat(pathUtf8.constData(), &st) == 0 &&
      static_cast<uint64_t>(st.st_dev) == m_serverDev &&
      static_cast<uint64_t>(st.st_ino) == m_serverIno) {
    QFile::remove(m_socketPath);
  }
  m_serverDev = 0;
  m_serverIno = 0;
}

bool LauncherModel::startIpcServer(const QString& socketPath) {
  if (socketPath.isEmpty()) return false;
  if (m_serverFd >= 0) {
    delete m_acceptNotifier;
    m_acceptNotifier = nullptr;
    ::close(m_serverFd);
    m_serverFd = -1;
    unlinkOwnedSocket();
  }
  QFileInfo sockInfo(socketPath);
  QDir().mkpath(sockInfo.absolutePath());
  QFile::remove(socketPath);
  m_socketPath = socketPath;

  const QByteArray pathUtf8 = socketPath.toUtf8();
  sockaddr_un addr{};
  if (static_cast<size_t>(pathUtf8.size()) >= sizeof(addr.sun_path)) return false;

  int fd = ::socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
  if (fd < 0) return false;

  addr.sun_family = AF_UNIX;
  std::memcpy(addr.sun_path, pathUtf8.constData(), static_cast<size_t>(pathUtf8.size()) + 1);
  const mode_t prevUmask = ::umask(0077);
  const int bindRc = ::bind(fd, reinterpret_cast<sockaddr*>(&addr), sizeof(addr));
  ::umask(prevUmask);
  if (bindRc < 0 || ::listen(fd, 16) < 0) {
    ::close(fd);
    return false;
  }
  ::chmod(pathUtf8.constData(), 0600);

  struct stat st{};
  if (::lstat(pathUtf8.constData(), &st) == 0) {
    m_serverDev = static_cast<uint64_t>(st.st_dev);
    m_serverIno = static_cast<uint64_t>(st.st_ino);
  } else {
    m_serverDev = 0;
    m_serverIno = 0;
  }

  m_serverFd = fd;
  m_acceptNotifier = new QSocketNotifier(m_serverFd, QSocketNotifier::Read, this);
  connect(m_acceptNotifier, &QSocketNotifier::activated, this, &LauncherModel::onNewConnection);
  return true;
}

void LauncherModel::closeClientSocket(bool notifyCancel, const char* customReply) {
  m_rxTimer.stop();
  if (m_readNotifier) {
    m_readNotifier->setEnabled(false);
    m_readNotifier->deleteLater();
    m_readNotifier = nullptr;
  }
  if (m_writeNotifier) {
    m_writeNotifier->setEnabled(false);
    m_writeNotifier->deleteLater();
    m_writeNotifier = nullptr;
  }
  if (m_clientFd >= 0) {
    if (customReply != nullptr) {
      (void)::send(m_clientFd, customReply, std::strlen(customReply), MSG_NOSIGNAL);
    } else if (notifyCancel) {
      static const char kCancel[] = "CANCEL\n";
      (void)::send(m_clientFd, kCancel, sizeof(kCancel) - 1, MSG_NOSIGNAL);
    }
    ::close(m_clientFd);
    m_clientFd = -1;
  }
  QByteArray().swap(m_rxBuf);
  QByteArray().swap(m_txBuf);
  m_txOffset = 0;
  m_expectedMetaLen = 0;
  m_expectedBlobLen = 0;
  m_headerParsed = false;
}

void LauncherModel::onClientWritable() {
  if (m_clientFd < 0) return;
  while (m_txOffset < m_txBuf.size()) {
    ssize_t w = ::send(m_clientFd, m_txBuf.constData() + m_txOffset,
                       static_cast<size_t>(m_txBuf.size() - m_txOffset), MSG_NOSIGNAL);
    if (w > 0) {
      m_txOffset += w;
    } else if (w < 0 && errno == EINTR) {
      continue;
    } else if (w < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
      return;
    } else {
      break;
    }
  }
  closeClientSocket(false);
}

void LauncherModel::onRxTimeout() {
  if (m_clientFd < 0) return;
  m_errorCount += 1;
  emit errorCountChanged();
  emit ipcProtocolError(QStringLiteral("IPC client read timeout"));
  closeClientSocket(false, "ERR\tread_timeout\n");
  emit ipcClientCancelled();
}

void LauncherModel::replyIpc(const QString& reply) {
  if (m_clientFd < 0) return;
  if (m_writeNotifier) {
    m_writeNotifier->setEnabled(false);
    m_writeNotifier->deleteLater();
    m_writeNotifier = nullptr;
  }
  m_txBuf = reply.toUtf8();
  m_txOffset = 0;
  while (m_txOffset < m_txBuf.size()) {
    ssize_t w = ::send(m_clientFd, m_txBuf.constData() + m_txOffset,
                       static_cast<size_t>(m_txBuf.size() - m_txOffset), MSG_NOSIGNAL);
    if (w > 0) {
      m_txOffset += w;
    } else if (w < 0 && errno == EINTR) {
      continue;
    } else if (w < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
      if (m_readNotifier) m_readNotifier->setEnabled(false);
      m_writeNotifier = new QSocketNotifier(m_clientFd, QSocketNotifier::Write, this);
      connect(m_writeNotifier, &QSocketNotifier::activated, this, &LauncherModel::onClientWritable);
      return;
    } else {
      break;
    }
  }
  closeClientSocket(false);
}

void LauncherModel::onNewConnection() {
  while (m_serverFd >= 0) {
    int cfd = ::accept4(m_serverFd, nullptr, nullptr, SOCK_NONBLOCK | SOCK_CLOEXEC);
    if (cfd < 0) {
      if (errno == EINTR) continue;
      break;
    }
    struct ucred cred{};
    socklen_t credLen = sizeof(cred);
    if (::getsockopt(cfd, SOL_SOCKET, SO_PEERCRED, &cred, &credLen) != 0 || cred.uid != ::getuid()) {
      ::close(cfd);
      continue;
    }
    closeClientSocket(true);
    m_clientFd = cfd;
    m_rxBuf.clear();
    m_headerParsed = false;
    m_expectedMetaLen = 0;
    m_expectedBlobLen = 0;
    m_rxTimer.start();
    m_readNotifier = new QSocketNotifier(m_clientFd, QSocketNotifier::Read, this);
    connect(m_readNotifier, &QSocketNotifier::activated, this, &LauncherModel::onClientReadable);
    onClientReadable();
  }
}

void LauncherModel::onClientReadable() {
  if (m_clientFd < 0) return;
  char buf[65536];
  while (m_clientFd >= 0) {
    ssize_t r = ::read(m_clientFd, buf, sizeof(buf));
    if (r > 0) {
      m_rxBuf.append(buf, static_cast<qsizetype>(r));
      if (!m_headerParsed && m_rxBuf.size() >= 8) {
        std::memcpy(&m_expectedMetaLen, m_rxBuf.constData(), 4);
        std::memcpy(&m_expectedBlobLen, m_rxBuf.constData() + 4, 4);
        if (m_expectedMetaLen > 65536 || m_expectedBlobLen > 16u * 1024u * 1024u) {
          m_errorCount += 1;
          emit errorCountChanged();
          emit ipcProtocolError(QStringLiteral("Oversized IPC frame rejected"));
          closeClientSocket(false, "ERR\tpayload_too_large\n");
          emit ipcClientCancelled();
          return;
        }
        m_rxBuf.reserve(static_cast<qsizetype>(std::min<uint32_t>(8u + m_expectedMetaLen + m_expectedBlobLen, 262144u)));
        m_headerParsed = true;
      }
      if (m_headerParsed &&
          static_cast<uint32_t>(m_rxBuf.size()) >= 8u + m_expectedMetaLen + m_expectedBlobLen) {
        m_rxTimer.stop();
        handleIncomingPacket();
        return;
      }
    } else if (r == 0) {
      if (!m_rxBuf.isEmpty()) {
        m_errorCount += 1;
        emit errorCountChanged();
        emit ipcProtocolError(QStringLiteral("Truncated IPC frame disconnected"));
      }
      closeClientSocket(false);
      emit ipcClientCancelled();
      return;
    } else {
      if (errno == EINTR) continue;
      if (errno == EAGAIN || errno == EWOULDBLOCK) break;
      m_errorCount += 1;
      emit errorCountChanged();
      closeClientSocket(false);
      emit ipcClientCancelled();
      return;
    }
  }
}

void LauncherModel::handleIncomingPacket() {
  const char* base = m_rxBuf.constData();
  const QByteArray metaBytes(base + 8, static_cast<qsizetype>(m_expectedMetaLen));
  QJsonParseError parseErr{};
  const QJsonDocument doc = QJsonDocument::fromJson(metaBytes, &parseErr);
  if (m_expectedMetaLen > 0 && parseErr.error != QJsonParseError::NoError) {
    m_errorCount += 1;
    emit errorCountChanged();
    emit ipcProtocolError(QStringLiteral("Malformed metadata JSON: ") + parseErr.errorString());
    closeClientSocket(false, "ERR\tmalformed_json\n");
    emit ipcClientCancelled();
    return;
  }

  QVariantMap meta = doc.object().toVariantMap();
  const bool stripMarkup = meta.value(QStringLiteral("markupRows"), false).toBool();
  const QString inputFormat = meta.value(QStringLiteral("inputFormat"), QStringLiteral("plain")).toString().toLower();
  const QByteArray activeMatchUtf8 = meta.value(QStringLiteral("select")).toString().toUtf8();
  const bool wantNums = meta.value(QStringLiteral("showNumbers"), false).toBool() ||
                        meta.value(QStringLiteral("preset")).toString() == QLatin1String("clipboard");

  const QString matchModeStr = meta.value(QStringLiteral("matching"), QStringLiteral("fuzzy")).toString();
  const bool csFlag = meta.value(QStringLiteral("caseSensitive"), false).toBool();
  const QString modeStr = meta.value(QStringLiteral("mode")).toString();
  const bool defaultSort = (modeStr != QLatin1String("list"));
  const bool sortFlag = meta.value(QStringLiteral("sort"), defaultSort).toBool();
  applyMatchOptions(matchModeStr, csFlag, sortFlag);

  m_blob.clear();
  if (m_expectedBlobLen > 0) {
    m_blob.append(base + 8 + m_expectedMetaLen, static_cast<qsizetype>(m_expectedBlobLen));
  }
  QByteArray().swap(m_rxBuf);
  m_headerParsed = false;

  int activeRow = -1;
  if (m_expectedBlobLen > 0) {
    parseRawBlobEntries(m_expectedBlobLen, stripMarkup, wantNums, activeMatchUtf8, activeRow, inputFormat);
  } else {
    m_entries.clear();
  }

  const QString nextQuery = meta.value(QStringLiteral("query")).toString();
  const bool queryDidChange = (m_query != nextQuery);
  if (queryDidChange) {
    m_query = nextQuery;
  }
  const bool catCleared = !m_categoryFilter.isEmpty();
  if (catCleared) {
    m_categoryFilter.clear();
  }

  refilter();
  if (queryDidChange) emit queryChanged();
  if (catCleared) emit categoryFilterChanged();
  emit totalCountChanged();

  meta[QStringLiteral("itemCount")] = static_cast<int>(m_entries.size());
  meta[QStringLiteral("activeRow")] = activeRow;
  emit ipcRequestReceived(meta);
}
