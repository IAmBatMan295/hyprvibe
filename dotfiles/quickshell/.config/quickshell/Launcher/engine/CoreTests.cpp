#include "AssetPreviewEngine.hpp"
#include "ConfigCodec.hpp"
#include "FontCatalog.hpp"
#include "LauncherModel.hpp"
#include "SystemCore.hpp"

#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QIcon>
#include <QProcess>
#include <QStandardPaths>
#include <QTemporaryDir>
#ifdef NDEBUG
#undef NDEBUG
#endif
#include <atomic>
#include <cassert>
#include <cerrno>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <thread>
#include <time.h>
#include <unistd.h>

static void writeText(const QString& path, const QByteArray& content) {
  QFileInfo fi(path);
  QDir().mkpath(fi.absolutePath());
  QFile f(path);
  assert(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
  f.write(content);
  f.close();
}

static QByteArray runIpcRoundTrip(QGuiApplication& app,
                                  LauncherModel& model,
                                  const QString& sockPath,
                                  const QByteArray& metaJson,
                                  const QByteArray& blob,
                                  const QString& serverReply) {
  bool gotReq = false;
  auto conn = QObject::connect(&model, &LauncherModel::ipcRequestReceived, [&](const QVariantMap&) {
    gotReq = true;
    model.replyIpc(serverReply);
  });

  uint32_t lens[2] = {static_cast<uint32_t>(metaJson.size()), static_cast<uint32_t>(blob.size())};
  QByteArray frame;
  frame.reserve(static_cast<qsizetype>(sizeof(lens)) + metaJson.size() + blob.size());
  frame.append(reinterpret_cast<const char*>(lens), sizeof(lens));
  frame.append(metaJson);
  frame.append(blob);

  QByteArray resp;
  std::atomic<bool> clientDone{false};
  std::thread clientThread([&, sockUtf8 = sockPath.toUtf8()]() {
    const int cfd = ::socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    assert(cfd >= 0);
    sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    std::snprintf(addr.sun_path, sizeof(addr.sun_path), "%s", sockUtf8.constData());
    assert(::connect(cfd, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) == 0);

    size_t sent = 0;
    const size_t total = static_cast<size_t>(frame.size());
    while (sent < total) {
      const ssize_t w = ::send(cfd, frame.constData() + sent, total - sent, MSG_NOSIGNAL);
      if (w < 0 && errno == EINTR) continue;
      assert(w > 0);
      sent += static_cast<size_t>(w);
    }

    char rbuf[512];
    for (;;) {
      const ssize_t rn = ::read(cfd, rbuf, sizeof(rbuf));
      if (rn > 0) resp.append(rbuf, static_cast<qsizetype>(rn));
      else if (rn == 0) break;
      else if (errno != EINTR) break;
    }
    ::close(cfd);
    clientDone.store(true, std::memory_order_release);
  });

  for (int iter = 0; iter < 500 && !clientDone.load(std::memory_order_acquire); ++iter) {
    app.processEvents(QEventLoop::AllEvents, 10);
    if (!clientDone.load(std::memory_order_acquire)) ::usleep(1000);
  }
  clientThread.join();
  assert(gotReq);
  QObject::disconnect(conn);
  return resp;
}

static void loadLinesViaIpc(QGuiApplication& app,
                            LauncherModel& model,
                            const QString& sockPath,
                            const QStringList& lines,
                            bool stripMarkup = false) {
  QByteArray blob;
  for (const QString& s : lines) {
    if (s.isEmpty()) continue;
    blob.append(s.toUtf8());
    blob.append('\n');
  }
  const QByteArray meta = stripMarkup
      ? QByteArray(R"({"preset":"compact","mode":"search","markupRows":true})")
      : QByteArray(R"({"preset":"compact","mode":"search","markupRows":false})");
  const QByteArray resp = runIpcRoundTrip(app, model, sockPath, meta, blob, QStringLiteral("CANCEL\n"));
  assert(resp == "CANCEL\n");
}

static qint64 runSynthetic10kBenchmark(QGuiApplication& app,
                                       LauncherModel& model,
                                       const QString& sockPath,
                                       const QString& sampleQuery) {
  QStringList lines;
  lines.reserve(10000);
  for (int i = 0; i < 10000; ++i) {
    lines.append(QStringLiteral("Clipboard Item #%1 — project/module/service_%2.qml")
                     .arg(i).arg(i * 7 % 997));
  }
  loadLinesViaIpc(app, model, sockPath, lines, false);
  model.setQuery(sampleQuery);
  return model.lastFilterUs();
}

int main(int argc, char** argv) {
  qputenv("QT_QPA_PLATFORM", "offscreen");
  QGuiApplication app(argc, argv);

  SystemCore core;
  QTemporaryDir tmp;
  assert(tmp.isValid());
  const QString root = tmp.path();

  // 1. CPU sampling against synthetic /proc & cpufreq sysfs
  writeText(root + "/sys/policy0/scaling_cur_freq", "2400000\n");
  writeText(root + "/sys/policy0/cpuinfo_min_freq", "800000\n");
  writeText(root + "/sys/policy0/cpuinfo_max_freq", "4800000\n");
  writeText(root + "/proc/stat", "cpu  1000 0 200 8800 0 0 0 0 0 0\n");
  const QVariantMap c1 = core.sampleCpu(root + "/proc", root + "/sys");
  assert(c1.value("valid").toBool());
  assert(std::abs(c1.value("curGhz").toDouble() - 2.4) < 0.01);
  assert(std::abs(c1.value("minGhz").toDouble() - 0.8) < 0.01);
  assert(std::abs(c1.value("maxGhz").toDouble() - 4.8) < 0.01);

  // Asymmetric boost: 1 core boosting at 5.0 GHz + 3 parked at 0.6 GHz -> avg curGhz=1.7 (Task Manager style), peakGhz=5.0
  writeText(root + "/sys_asym/policy0/scaling_cur_freq", "5000000\n");
  for (int p = 1; p < 4; ++p) {
    writeText(root + QString("/sys_asym/policy%1/scaling_cur_freq").arg(p), "600000\n");
  }
  for (int p = 0; p < 4; ++p) {
    writeText(root + QString("/sys_asym/policy%1/cpuinfo_min_freq").arg(p), "600000\n");
    writeText(root + QString("/sys_asym/policy%1/cpuinfo_max_freq").arg(p), "5000000\n");
  }
  const QVariantMap cAsym = core.sampleCpu(root + "/proc", root + "/sys_asym");
  assert(cAsym.value("valid").toBool());
  assert(std::abs(cAsym.value("curGhz").toDouble() - 1.7) < 0.01);
  assert(std::abs(cAsym.value("peakGhz").toDouble() - 5.0) < 0.01);

  writeText(root + "/proc/stat", "cpu  1400 0 300 9300 0 0 0 0 0 0\n");
  const QVariantMap c2 = core.sampleCpu(root + "/proc", root + "/sys");
  assert(c2.value("hasUsage").toBool());
  // delta total = 1000, delta idle = 500 -> 50%
  assert(c2.value("usage").toString() == "50%");

  // 2. /proc/meminfo parsing
  writeText(root + "/proc/meminfo",
            "MemTotal:       16777216 kB\n"
            "MemAvailable:    8388608 kB\n"
            "SwapTotal:       4194304 kB\n"
            "SwapFree:        3145728 kB\n");
  const QVariantMap mem = core.readMemory(root + "/proc/meminfo");
  assert(mem.value("valid").toBool());
  assert(std::abs(mem.value("usedGb").toDouble() - 8.0) < 0.01);
  assert(std::abs(mem.value("totalGb").toDouble() - 16.0) < 0.01);
  assert(mem.value("text").toString() == "8.0 GB");

  // 3. Backlight read + write sysfs
  writeText(root + "/bl/intel_backlight/max_brightness", "1000\n");
  writeText(root + "/bl/intel_backlight/brightness", "400\n");
  const QVariantMap bl1 = core.readBacklight(root + "/bl");
  assert(bl1.value("available").toBool());
  assert(bl1.value("percent").toInt() == 40);
  assert(bl1.value("raw").toLongLong() == 400);
  assert(bl1.value("maxRaw").toLongLong() == 1000);
  assert(bl1.value("device").toString() == "intel_backlight");
  assert(core.setBacklightRaw(150, "intel_backlight", root + "/bl"));
  assert(core.readBacklight(root + "/bl").value("raw").toLongLong() == 150);
  assert(core.setBacklightRaw(300, "intel_backlight", root + "/bl"));
  assert(core.readBacklight(root + "/bl").value("raw").toLongLong() == 300);
  assert(core.setBacklightPercent(75, root + "/bl"));
  const QVariantMap bl2 = core.readBacklight(root + "/bl");
  assert(bl2.value("percent").toInt() == 75);

  // 4. MPD socket /proc/net/tcp gate (must match port & LISTEN on SAME socket line)
  writeText(root + "/tcp_idle", "  0: 00000000:0016 00000000:0000 0A 0:0 0:0 0 0 0 1 1 0 0\n");
  assert(!core.isMpdListening(root + "/tcp_idle", root + "/rt_none"));
  writeText(root + "/tcp_split",
            "  0: 0100007F:19C8 00000000:0000 06 0:0 0:0 0 0 0 1 1 0 0\n"
            "  1: 00000000:0016 00000000:0000 0A 0:0 0:0 0 0 0 1 1 0 0\n");
  assert(!core.isMpdListening(root + "/tcp_split", root + "/rt_none"));
  writeText(root + "/tcp_mpd", "  0: 0100007F:19C8 00000000:0000 0A 0:0 0:0 0 0 0 1 1 0 0\n");
  assert(core.isMpdListening(root + "/tcp_mpd", root + "/rt_none"));

  // 6. TOML round-trip
  const QVariantMap vals = {
    {"font.family", QString("JetBrainsMono \"Custom\"\\Slab")},
    {"sizes.body", 15},
    {"corner.radius", 0},
    {"effects.animations", false},
    {"launcher.anchor", QString("top")},
    {"launcher.width", 440}
  };
  const QString toml = core.renderShellToml(vals);
  const QVariantMap parsed = core.parseShellToml(toml);
  assert(parsed.value("font.family").toString() == "JetBrainsMono \"Custom\"\\Slab");
  assert(parsed.value("sizes.body").toString() == "15");
  assert(parsed.value("corner.radius").toString() == "0");
  assert(parsed.value("effects.animations").toString() == "false");
  assert(parsed.value("launcher.anchor").toString() == "top");
  assert(parsed.value("launcher.width").toString() == "440");

  // 7. Hyprland global overrides round-trip & optional luac -p validation
  const QString luaOut = core.renderHyprGlobal({
    {"gaps_in", 4}, {"gaps_out", 8}, {"border_size", 2}, {"rounding", 6},
    {"animations_enabled", true}, {"follow_mouse", 1}, {"natural_scroll", true}, {"vrr", 2}
  });
  const QVariantMap hyprParsed = core.parseHyprGlobal(luaOut);
  assert(hyprParsed.value("gaps_in").toInt() == 4);
  assert(hyprParsed.value("natural_scroll").toBool() == true);
  assert(core.writeFileAtomic(root + "/hypr-global.lua", luaOut));
  if (!QStandardPaths::findExecutable("luac").isEmpty()) {
    assert(QProcess::execute("luac", {"-p", root + "/hypr-global.lua"}) == 0);
  }

  // 8. Atomic file write + theme directory discovery + layout helpers + fonts
  writeText(root + "/themes/iron-man/colors.toml", "foreground=\"#ffffff\"\n");
  writeText(root + "/themes/invalid/notes.txt", "ignore\n");
  const QStringList th = core.listThemes(root + "/themes", root + "/user_themes");
  assert(th.size() == 1 && th.first() == "iron-man");
  const QStringList liveFonts = core.listFontFamilies();
  assert(!liveFonts.isEmpty());
  assert(!liveFonts.contains(QStringLiteral("Noto Sans Adlam")));
  assert(!liveFonts.contains(QStringLiteral("FontAwesome")));
  assert(!liveFonts.contains(QStringLiteral("Noto Color Emoji")));
  assert(!liveFonts.contains(QStringLiteral("JetBrainsMono Nerd Font Mono")));

  const QVariantList pickerAll = core.listFontPickerItems(QString(), false);
  assert(!pickerAll.isEmpty());
  for (const QVariant& item : pickerAll) {
    const QVariantMap m = item.toMap();
    assert(!m.value(QStringLiteral("family")).toString().isEmpty());
    const QString cat = m.value(QStringLiteral("category")).toString();
    assert(cat == QLatin1String("mono") || cat == QLatin1String("sans")
           || cat == QLatin1String("serif") || cat == QLatin1String("display"));
    assert(m.contains(QStringLiteral("isMono")));
    assert(m.contains(QStringLiteral("isNerd")));
  }
  const QVariantList pickerMono = core.listFontPickerItems(QString(), true);
  assert(!pickerMono.isEmpty());
  for (const QVariant& item : pickerMono) {
    assert(item.toMap().value(QStringLiteral("isMono")).toBool());
  }

  // FontCatalog cache reuse & flush (enumerateSystemFonts + listFontWeights)
  {
    FontCatalog fc;
    const QStringList fam1 = fc.listFontFamilies();
    assert(!fam1.isEmpty());
    assert(fc.enumerateCount() == 1);
    const QVariantList pickAll = fc.listFontPickerItems(QString(), false);
    assert(pickAll.size() == fam1.size());
    assert(fc.enumerateCount() == 1);
    const QVariantList pickMono = fc.listFontPickerItems(QString(), true);
    assert(!pickMono.isEmpty());
    assert(fc.enumerateCount() == 1);

    const QString sampleFam = fam1.first();
    const QVariantList w1 = fc.listFontWeights(sampleFam);
    assert(fc.weightQueryCount() == 1);
    const QVariantList w2 = fc.listFontWeights(sampleFam);
    assert(w2 == w1 && fc.weightQueryCount() == 1);
    const QVariantList w3 = fc.listFontWeights(sampleFam.toLower());
    assert(w3 == w1 && fc.weightQueryCount() == 1);

    fc.clearCache();
    const QStringList fam2 = fc.listFontFamilies();
    assert(fam2 == fam1 && fc.enumerateCount() == 2);
    const QVariantList w4 = fc.listFontWeights(sampleFam);
    assert(w4 == w1 && fc.weightQueryCount() == 2);
  }

  // LauncherModel categoryFilter (generic tab filtering) check
  {
    LauncherModel tabModel;
    tabModel.loadItems({
      QVariantMap{{QStringLiteral("label"), QStringLiteral("JetBrains")}, {QStringLiteral("tags"), QStringLiteral("mono,nerd")}},
      QVariantMap{{QStringLiteral("label"), QStringLiteral("Inter")}, {QStringLiteral("tags"), QStringLiteral("sans")}},
      QVariantMap{{QStringLiteral("label"), QStringLiteral("Crimson Text")}, {QStringLiteral("tags"), QStringLiteral("serif")}},
      QVariantMap{{QStringLiteral("label"), QStringLiteral("Orbitron")}, {QStringLiteral("tags"), QStringLiteral("display")}},
      QVariantMap{{QStringLiteral("label"), QStringLiteral("Iosevka")}, {QStringLiteral("tags"), QStringLiteral("mono,plain")}},
    });
    assert(tabModel.count() == 5);
    tabModel.setCategoryFilter(QStringLiteral("mono"));
    assert(tabModel.count() == 2);
    tabModel.setCategoryFilter(QStringLiteral("nerd"));
    assert(tabModel.count() == 1);
    assert(tabModel.labelAt(0) == QStringLiteral("JetBrains"));
    tabModel.setCategoryFilter(QStringLiteral("all"));
    assert(tabModel.count() == 5);
    tabModel.setCategoryFilter(QStringLiteral("serif"));
    assert(tabModel.count() == 1);
    assert(tabModel.labelAt(0) == QStringLiteral("Crimson Text"));
    tabModel.setCategoryFilter(QStringLiteral("mono"));
    tabModel.setQuery(QStringLiteral("iosev"));
    assert(tabModel.count() == 1);
    assert(tabModel.labelAt(0) == QStringLiteral("Iosevka"));
    tabModel.clear();
    assert(tabModel.categoryFilter().isEmpty());
    // Clearing while already empty still resets categoryFilter
    tabModel.setCategoryFilter(QStringLiteral("serif"));
    tabModel.clear();
    assert(tabModel.categoryFilter().isEmpty());
    // Incoming IPC plain-lines payload resets stale categoryFilter
    const QString tabSock = root + QStringLiteral("/tab-model.sock");
    assert(tabModel.startIpcServer(tabSock));
    tabModel.setCategoryFilter(QStringLiteral("mono"));
    loadLinesViaIpc(app, tabModel, tabSock, {QStringLiteral("Alpha"), QStringLiteral("Beta")}, false);
    assert(tabModel.categoryFilter().isEmpty());
    assert(tabModel.count() == 2);
  }
  assert(!core.monospaceFontFamily().isEmpty());
  assert(!core.iconFontFamily().isEmpty());
  assert(core.listFontWeights(QString()).isEmpty());
  const QVariantList oxWeights = core.listFontWeights(QStringLiteral("Oxanium"));
  if (!oxWeights.isEmpty()) {
    int prev = 0;
    for (const QVariant& wv : oxWeights) {
      const QVariantMap wm = wv.toMap();
      const int w = wm.value(QStringLiteral("weight")).toInt();
      assert(w >= 100 && w <= 900 && w > prev);
      assert(!wm.value(QStringLiteral("label")).toString().isEmpty());
      prev = w;
    }
  }
  assert(core.queryMpdStatus(root + QStringLiteral("/no_mpd")).value(QStringLiteral("state")).toString() == QStringLiteral("Stop"));
  assert(!core.sendMpdCommand(QStringLiteral("prev"), root + QStringLiteral("/no_mpd")));
  assert(!core.sendMpdCommand(QStringLiteral("bogus"), root + QStringLiteral("/no_mpd")));
  {
    const QString mockRt = root + QStringLiteral("/mpd_mock");
    QDir().mkpath(mockRt + QStringLiteral("/mpd"));
    const QByteArray sockPath = QFile::encodeName(mockRt + QStringLiteral("/mpd/socket"));
    const int sfd = ::socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    assert(sfd >= 0 && static_cast<size_t>(sockPath.size()) < sizeof(sockaddr_un::sun_path));
    sockaddr_un addr{};
    addr.sun_family = AF_UNIX;
    std::memcpy(addr.sun_path, sockPath.constData(), static_cast<size_t>(sockPath.size()) + 1);
    assert(::bind(sfd, reinterpret_cast<const sockaddr*>(&addr), sizeof(addr)) == 0);
    assert(::listen(sfd, 4) == 0);
    for (const auto& pair : {std::pair<QString, QByteArray>{QStringLiteral("prev"), QByteArray("previous\nclose\n")},
                             std::pair<QString, QByteArray>{QStringLiteral("next"), QByteArray("next\nclose\n")}}) {
      assert(core.sendMpdCommand(pair.first, mockRt));
      const int cfd = ::accept(sfd, nullptr, nullptr);
      assert(cfd >= 0);
      char buf[64]{};
      const ssize_t n = ::read(cfd, buf, sizeof(buf));
      ::close(cfd);
      assert(n > 0 && QByteArray(buf, static_cast<qsizetype>(n)) == pair.second);
    }
    ::close(sfd);
  }

  // 5b. Loopback AF_INET TCP mock (ephemeral port via HYPRVIBE_MPD_PORT):
  //     - B-16: "prev" reads full command + clean TCP FIN without RST
  //     - Single-socket "toggle" for both playing -> pause and stopped -> play:
  //       verifies exactly 1 TCP connection, exact command sequence, and clean FIN without RST
  {
    const int tfd = ::socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0);
    assert(tfd >= 0);
    int reuse = 1;
    ::setsockopt(tfd, SOL_SOCKET, SO_REUSEADDR, &reuse, sizeof(reuse));
    sockaddr_in sin{};
    sin.sin_family = AF_INET;
    sin.sin_port = htons(0);
    sin.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    assert(::bind(tfd, reinterpret_cast<const sockaddr*>(&sin), sizeof(sin)) == 0);
    socklen_t slen = sizeof(sin);
    assert(::getsockname(tfd, reinterpret_cast<sockaddr*>(&sin), &slen) == 0);
    const uint16_t boundPort = ntohs(sin.sin_port);
    assert(boundPort > 0);
    assert(::listen(tfd, 4) == 0);

    const QByteArray prevRt = qgetenv("XDG_RUNTIME_DIR");
    const QByteArray prevMpdPort = qgetenv("HYPRVIBE_MPD_PORT");
    const QString emptyRt = root + QStringLiteral("/rt_tcp_empty");
    QDir().mkpath(emptyRt);
    qputenv("XDG_RUNTIME_DIR", emptyRt.toUtf8());
    qputenv("HYPRVIBE_MPD_PORT", QByteArray::number(boundPort));

    // Prev command: clean FIN without RST
    {
      QByteArray received;
      int readErr = 0;
      std::thread serverThread([&]() {
        const int cfd = ::accept(tfd, nullptr, nullptr);
        assert(cfd >= 0);
        const char greeting[] = "OK MPD 0.23.15\n";
        (void)::send(cfd, greeting, sizeof(greeting) - 1, MSG_NOSIGNAL);
        char buf[128];
        for (;;) {
          const ssize_t n = ::read(cfd, buf, sizeof(buf));
          if (n > 0) received.append(buf, static_cast<qsizetype>(n));
          else if (n == 0) break;
          else if (errno != EINTR) { readErr = errno; break; }
        }
        ::close(cfd);
      });
      assert(core.sendMpdCommand(QStringLiteral("prev"), QString()));
      serverThread.join();
      assert(readErr == 0);
      assert(received == "previous\nclose\n");
    }

    // Single-socket toggle: state: play -> pause\nclose\n, and state: stop -> play\nclose\n
    for (const auto& tc : {std::pair<QByteArray, QByteArray>{"state: play\nOK\n", "pause\nclose\n"},
                           std::pair<QByteArray, QByteArray>{"state: stop\nOK\n", "play\nclose\n"}}) {
      int acceptCount = 0;
      int readErr = 0;
      QByteArray firstCmd;
      QByteArray secondCmd;
      std::thread serverThread([&]() {
        const int cfd = ::accept(tfd, nullptr, nullptr);
        assert(cfd >= 0);
        ++acceptCount;
        const char greeting[] = "OK MPD 0.23.15\n";
        (void)::send(cfd, greeting, sizeof(greeting) - 1, MSG_NOSIGNAL);

        // Read until "status\n" arrives
        char buf[128];
        while (!firstCmd.contains('\n')) {
          const ssize_t n = ::read(cfd, buf, sizeof(buf));
          if (n > 0) firstCmd.append(buf, static_cast<qsizetype>(n));
          else if (n == 0) break;
          else if (errno != EINTR) { readErr = errno; break; }
        }
        (void)::send(cfd, tc.first.constData(), static_cast<size_t>(tc.first.size()), MSG_NOSIGNAL);

        // Read follow-up command until clean peer FIN (EOF)
        for (;;) {
          const ssize_t n = ::read(cfd, buf, sizeof(buf));
          if (n > 0) {
            secondCmd.append(buf, static_cast<qsizetype>(n));
            if (secondCmd.contains("close\n")) {
              const char okReply[] = "OK\n";
              (void)::send(cfd, okReply, sizeof(okReply) - 1, MSG_NOSIGNAL);
            }
          } else if (n == 0) {
            break;
          } else if (errno != EINTR) {
            readErr = errno;
            break;
          }
        }
        ::close(cfd);
      });

      assert(core.sendMpdCommand(QStringLiteral("toggle"), QString()));
      serverThread.join();

      // Verify zero queued second connection on listening socket
      struct pollfd pfd{tfd, POLLIN, 0};
      assert(::poll(&pfd, 1, 0) == 0);
      assert(acceptCount == 1);
      assert(readErr == 0);
      assert(firstCmd == "status\n");
      assert(secondCmd == tc.second);
    }

    if (prevRt.isNull()) qunsetenv("XDG_RUNTIME_DIR");
    else qputenv("XDG_RUNTIME_DIR", prevRt);
    if (prevMpdPort.isNull()) qunsetenv("HYPRVIBE_MPD_PORT");
    else qputenv("HYPRVIBE_MPD_PORT", prevMpdPort);
    ::close(tfd);
  }

  // 9. LauncherModel Rofi-style frecency (highest-used always on top + FZF fuzzy) & persistence
  LauncherModel lm;
  lm.setHistoryPath(root + "/launcher-frecency.tsv");
  lm.recordLaunch("qt5ct.desktop");
  lm.recordLaunch("qt5ct.desktop");
  lm.recordLaunch("qt6ct.desktop");
  lm.loadItems({
    QVariantMap{{"label", "Qt Linguist"}, {"actionValue", "linguist.desktop"}, {"keywords", "translation"}},
    QVariantMap{{"label", "Qt5 Settings"}, {"actionValue", "qt5ct.desktop"}, {"keywords", "qt5"}},
    QVariantMap{{"label", "Qt6 Settings"}, {"actionValue", "qt6ct.desktop"}, {"keywords", "qt6"}},
    QVariantMap{{"label", "Zed"}, {"actionValue", "dev.zed.Zed.desktop"}, {"keywords", "editor"}},
    QVariantMap{{"label", "Bottles"}, {"subtext", "Run Windows software"}, {"actionValue", "com.usebottles.bottles.desktop"}, {"keywords", "wine Application Utility"}},
    QVariantMap{{"label", "LocalSend"}, {"subtext", "Share files"}, {"actionValue", "localsend.desktop"}, {"keywords", "network"}},
    QVariantMap{{"label", "System Settings"}, {"actionValue", "systemsettings.desktop"}, {"keywords", "config"}},
    QVariantMap{{"label", "C++ & Qt"}, {"actionValue", "cppqt.desktop"}, {"keywords", "ide"}},
  });
  // Empty query puts highest-used on top (qt5ct=2, qt6ct=1, then alphabetical)
  assert(lm.labelAt(0) == "Qt5 Settings");
  assert(lm.labelAt(1) == "Qt6 Settings");
  lm.setQuery("qt");
  assert(lm.count() == 4);
  assert(lm.labelAt(0) == "Qt5 Settings");
  assert(lm.labelAt(1) == "Qt6 Settings");
  // Query "local" must match LocalSend and NOT scatter-match Bottles across categories/comment
  lm.setHighlightColor("#a63232");
  lm.setQuery("local");
  assert(lm.count() == 1);
  assert(lm.labelAt(0) == "LocalSend");
  assert(lm.data(lm.index(0), LauncherModel::HighlightedLabelRole).toString()
         == QStringLiteral("<b><font color=\"#a63232\">Local</font></b>Send"));
  // Contiguous substring still matches descriptions/keywords
  lm.setQuery("software");
  assert(lm.count() == 1 && lm.labelAt(0) == "Bottles");
  // Optimal word-boundary alignment in "System Settings" highlights "Se", not "S...e"
  lm.setQuery("se");
  assert(lm.count() >= 1);
  for (int i = 0; i < lm.count(); ++i) {
    if (lm.labelAt(i) == "System Settings") {
      assert(lm.data(lm.index(i), LauncherModel::HighlightedLabelRole).toString()
             == QStringLiteral("System <b><font color=\"#a63232\">Se</font></b>ttings"));
    }
  }
  // Safe HTML escaping in StyledText
  lm.setQuery("c");
  for (int i = 0; i < lm.count(); ++i) {
    if (lm.labelAt(i) == "C++ & Qt") {
      assert(lm.data(lm.index(i), LauncherModel::HighlightedLabelRole).toString()
             == QStringLiteral("<b><font color=\"#a63232\">C</font></b>++ &amp; Qt"));
    }
  }
  // Prefix/label match beats description/keyword fuzzy even if another app had launches
  lm.recordLaunch("dev.zed.Zed.desktop");
  lm.recordLaunch("dev.zed.Zed.desktop");
  lm.recordLaunch("dev.zed.Zed.desktop");
  lm.setQuery("lin");
  assert(lm.labelAt(0) == "Qt Linguist");

  LauncherModel lmReloaded;
  lmReloaded.setHistoryPath(root + "/launcher-frecency.tsv");
  lmReloaded.loadItems({
    QVariantMap{{"label", "Qt Linguist"}, {"actionValue", "linguist.desktop"}},
    QVariantMap{{"label", "Qt5 Settings"}, {"actionValue", "qt5ct"}},
  });
  assert(lmReloaded.labelAt(0) == "Qt5 Settings");

  // 9b. fzfMarkOptimalQStr match quality & stack-array marking (non-substring fuzzy alignment)
  {
    LauncherModel fm;
    fm.setHighlightColor(QStringLiteral("#a63232"));
    const QString longLabel = QString(270, QLatin1Char('z')) + QStringLiteral("pq_rs");
    fm.loadItems({
      QVariantMap{{QStringLiteral("label"), QStringLiteral("alpha beta gamma")}},
      QVariantMap{{QStringLiteral("label"), QStringLiteral("SystemSettings")}},
      QVariantMap{{QStringLiteral("label"), QStringLiteral("axbxc_abc_d")}},
      QVariantMap{{QStringLiteral("label"), QStringLiteral("A<B>&C")}},
      QVariantMap{{QStringLiteral("label"), longLabel}},
    });

    // Word-boundary preference: "abg" highlights word initials a, b, g
    fm.setQuery(QStringLiteral("abg"));
    assert(fm.count() == 1);
    assert(fm.data(fm.index(0), LauncherModel::HighlightedLabelRole).toString()
           == QStringLiteral("<b><font color=\"#a63232\">a</font></b>lpha "
                             "<b><font color=\"#a63232\">b</font></b>eta "
                             "<b><font color=\"#a63232\">g</font></b>amma"));

    // CamelCase boundary preference: "ss" highlights S and S (not S + internal lowercase s)
    fm.setQuery(QStringLiteral("ss"));
    assert(fm.count() == 1);
    assert(fm.data(fm.index(0), LauncherModel::HighlightedLabelRole).toString()
           == QStringLiteral("<b><font color=\"#a63232\">S</font></b>ystem"
                             "<b><font color=\"#a63232\">S</font></b>ettings"));

    // Contiguous streak beats scattered earlier characters: "abcd" -> axbxc_<b>abc</b>_<b>d</b>
    fm.setQuery(QStringLiteral("abcd"));
    assert(fm.count() == 1);
    assert(fm.data(fm.index(0), LauncherModel::HighlightedLabelRole).toString()
           == QStringLiteral("axbxc_<b><font color=\"#a63232\">abc</font></b>_"
                             "<b><font color=\"#a63232\">d</font></b>"));

    // HTML escaping preserved alongside fuzzy marks
    fm.setQuery(QStringLiteral("ac"));
    bool sawHtmlRow = false;
    for (int i = 0; i < fm.count(); ++i) {
      if (fm.labelAt(i) == QLatin1String("A<B>&C")) {
        sawHtmlRow = true;
        assert(fm.data(fm.index(i), LauncherModel::HighlightedLabelRole).toString()
               == QStringLiteral("<b><font color=\"#a63232\">A</font></b>&lt;B&gt;&amp;"
                                 "<b><font color=\"#a63232\">C</font></b>"));
      }
    }
    assert(sawHtmlRow);

    // Case-sensitive fuzzy alignment
    fm.setCaseSensitive(true);
    fm.setQuery(QStringLiteral("SS"));
    assert(fm.count() == 1);
    assert(fm.data(fm.index(0), LauncherModel::HighlightedLabelRole).toString()
           == QStringLiteral("<b><font color=\"#a63232\">S</font></b>ystem"
                             "<b><font color=\"#a63232\">S</font></b>ettings"));
    fm.setQuery(QStringLiteral("ss"));
    assert(fm.count() == 1);
    assert(fm.data(fm.index(0), LauncherModel::HighlightedLabelRole).toString()
           == QStringLiteral("Sy<b><font color=\"#a63232\">s</font></b>temSetting"
                             "<b><font color=\"#a63232\">s</font></b>"));
    fm.setQuery(QStringLiteral("ZZ"));
    assert(fm.count() == 0);
    fm.setCaseSensitive(false);

    // Oversized (>256 chars) linear fallback path
    fm.setQuery(QStringLiteral("pr"));
    assert(fm.count() == 1);
    const QString hl = fm.data(fm.index(0), LauncherModel::HighlightedLabelRole).toString();
    assert(hl.endsWith(QStringLiteral("<b><font color=\"#a63232\">p</font></b>q_"
                                      "<b><font color=\"#a63232\">r</font></b>s")));
  }

  // 10. DBusEngine band mappers, async gather, Wi-Fi profile builders, & PulseEngine smoke
  assert(DBusEngine::bandForFrequency(2412) == "2.4");
  assert(DBusEngine::bandForFrequency(5180) == "5");
  assert(DBusEngine::bandForFrequency(6115) == "6");
  assert(DBusEngine::bandForFrequency(0).isEmpty());
  assert(DBusEngine::nmBandFromUi("2.4") == "bg");
  assert(DBusEngine::nmBandFromUi("5") == "a");
  assert(DBusEngine::nmBandFromUi("6") == "6GHz");
  assert(DBusEngine::uiBandFromNm("bg") == "2.4");
  assert(DBusEngine::uiBandFromNm("a") == "5");
  assert(DBusEngine::uiBandFromNm("6GHz") == "6");
  assert(DBusEngine::uiBandFromNm("") == "auto");
  assert(!DBusEngine::isValidWifiPsk(""));
  assert(!DBusEngine::isValidWifiPsk("1234567"));
  assert(!DBusEngine::isValidWifiPsk(QString(64, QLatin1Char('g'))));
  assert(!DBusEngine::isValidWifiPsk(QString(65, QLatin1Char('a'))));
  assert(DBusEngine::isValidWifiPsk("12345678"));
  assert(DBusEngine::isValidWifiPsk(QString(63, QLatin1Char('x'))));
  assert(DBusEngine::isValidWifiPsk(QString(64, QLatin1Char('a'))));
  assert(DBusEngine::nmActiveFailReason(7) == "Wrong password");
  assert(DBusEngine::nmActiveFailReason(10) == "Wrong password");
  assert(DBusEngine::nmActiveFailReason(6) == "Connection timed out");

  // 10b. hyprvibe::dbusGather<T> pure fan-out semantics (empty, sync, out-of-order async, partial & full failure)
  {
    int emptyCalls = 0;
    hyprvibe::dbusGather<int>(
        {},
        [](const QString&, auto&&) { assert(false && "fetch must not run on empty keys"); },
        [&](const QStringList& keys, const QMap<QString, int>& res) {
          ++emptyCalls;
          assert(keys.isEmpty() && res.isEmpty());
        });
    assert(emptyCalls == 1);

    int syncCalls = 0;
    hyprvibe::dbusGather<int>(
        {QStringLiteral("/a"), QStringLiteral("/b"), QStringLiteral("/c")},
        [](const QString& key, auto&& done) { done(static_cast<int>(key.at(1).unicode()), true); },
        [&](const QStringList& keys, const QMap<QString, int>& res) {
          ++syncCalls;
          assert(keys == (QStringList{QStringLiteral("/a"), QStringLiteral("/b"), QStringLiteral("/c")}));
          assert(res.size() == 3 && res.value(QStringLiteral("/a")) == 'a' && res.value(QStringLiteral("/c")) == 'c');
        });
    assert(syncCalls == 1);

    std::vector<std::function<void()>> deferred;
    int asyncCalls = 0;
    hyprvibe::dbusGather<QString>(
        {QStringLiteral("/first"), QStringLiteral("/fail"), QStringLiteral("/last")},
        [&](const QString& key, auto&& done) {
          deferred.push_back([key, done = std::forward<decltype(done)>(done)]() mutable {
            if (key == QLatin1String("/fail")) done(QString(), false);
            else done(QStringLiteral("val:") + key, true);
          });
        },
        [&](const QStringList& keys, const QMap<QString, QString>& res) {
          ++asyncCalls;
          assert(keys == (QStringList{QStringLiteral("/first"), QStringLiteral("/fail"), QStringLiteral("/last")}));
          assert(res.size() == 2);
          assert(res.value(QStringLiteral("/first")) == QStringLiteral("val:/first"));
          assert(!res.contains(QStringLiteral("/fail")));
          assert(res.value(QStringLiteral("/last")) == QStringLiteral("val:/last"));
        });
    assert(asyncCalls == 0 && deferred.size() == 3);
    deferred[2]();
    assert(asyncCalls == 0);
    deferred[1]();
    assert(asyncCalls == 0);
    deferred[0]();
    assert(asyncCalls == 1);

    int allFailCalls = 0;
    hyprvibe::dbusGather<int>(
        {QStringLiteral("/x"), QStringLiteral("/y")},
        [](const QString&, auto&& done) { done(0, false); },
        [&](const QStringList& keys, const QMap<QString, int>& res) {
          ++allFailCalls;
          assert(keys.size() == 2 && res.isEmpty());
        });
    assert(allFailCalls == 1);
  }

  // 10c. DBusEngine unified Wi-Fi PSK & Enterprise profile builders (stale interface-name strip + secret cleanup)
  {
    const QMap<QString, QVariantMap> savedBase = {
      {QStringLiteral("connection"), QVariantMap{
        {QStringLiteral("id"), QStringLiteral("HomeNet")},
        {QStringLiteral("uuid"), QStringLiteral("11111111-2222-3333-4444-555555555555")},
        {QStringLiteral("type"), QStringLiteral("802-11-wireless")},
        {QStringLiteral("interface-name"), QStringLiteral("wlan9-stale")},
      }},
      {QStringLiteral("802-11-wireless"), QVariantMap{
        {QStringLiteral("ssid"), QByteArray("HomeNet")},
      }},
      {QStringLiteral("802-11-wireless-security"), QVariantMap{
        {QStringLiteral("key-mgmt"), QStringLiteral("wpa-psk")},
        {QStringLiteral("psk"), QStringLiteral("oldsecret")},
        {QStringLiteral("psk-flags"), 1},
      }},
      {QStringLiteral("802-1x"), QVariantMap{
        {QStringLiteral("password-flags"), 1},
      }},
    };

    const auto reusedPsk = DBusEngine::buildWifiPskProfile(
        savedBase, QStringLiteral("HomeNet"), QStringLiteral("newpass123"), QStringLiteral("sae"), false);
    assert(!reusedPsk.value(QStringLiteral("connection")).contains(QStringLiteral("interface-name")));
    assert(reusedPsk.value(QStringLiteral("connection")).value(QStringLiteral("uuid")).toString()
           == QStringLiteral("11111111-2222-3333-4444-555555555555"));
    assert(reusedPsk.value(QStringLiteral("802-11-wireless-security")).value(QStringLiteral("key-mgmt")).toString()
           == QStringLiteral("sae"));
    assert(reusedPsk.value(QStringLiteral("802-11-wireless-security")).value(QStringLiteral("psk")).toString()
           == QStringLiteral("newpass123"));
    assert(!reusedPsk.value(QStringLiteral("802-11-wireless-security")).contains(QStringLiteral("psk-flags")));

    const auto newPsk = DBusEngine::buildWifiPskProfile(
        {}, QStringLiteral("CafeWiFi"), QStringLiteral("pass1234"), QStringLiteral("unknown"), true);
    assert(newPsk.value(QStringLiteral("connection")).value(QStringLiteral("id")).toString() == QStringLiteral("CafeWiFi"));
    assert(!newPsk.value(QStringLiteral("connection")).value(QStringLiteral("uuid")).toString().isEmpty());
    assert(!newPsk.value(QStringLiteral("connection")).value(QStringLiteral("uuid")).toString().contains(QLatin1Char('{')));
    assert(newPsk.value(QStringLiteral("connection")).value(QStringLiteral("autoconnect")).toBool());
    assert(newPsk.value(QStringLiteral("802-11-wireless")).value(QStringLiteral("ssid")).toByteArray() == QByteArray("CafeWiFi"));
    assert(newPsk.value(QStringLiteral("802-11-wireless-security")).value(QStringLiteral("key-mgmt")).toString()
           == QStringLiteral("wpa-psk"));

    const auto reusedEnt = DBusEngine::buildWifiEnterpriseProfile(
        savedBase, QStringLiteral("CorpWiFi"), QStringLiteral("alice@corp"), QStringLiteral("s3cr3t"), false);
    assert(!reusedEnt.value(QStringLiteral("connection")).contains(QStringLiteral("interface-name")));
    assert(reusedEnt.value(QStringLiteral("802-11-wireless-security")).value(QStringLiteral("key-mgmt")).toString()
           == QStringLiteral("wpa-eap"));
    assert(!reusedEnt.value(QStringLiteral("802-11-wireless-security")).contains(QStringLiteral("psk")));
    assert(!reusedEnt.value(QStringLiteral("802-11-wireless-security")).contains(QStringLiteral("psk-flags")));
    const QVariantMap ent8021x = reusedEnt.value(QStringLiteral("802-1x"));
    assert(ent8021x.value(QStringLiteral("eap")).toStringList() == (QStringList{QStringLiteral("peap")}));
    assert(ent8021x.value(QStringLiteral("phase2-auth")).toString() == QStringLiteral("mschapv2"));
    assert(ent8021x.value(QStringLiteral("system-ca-certs")).toBool());
    assert(ent8021x.value(QStringLiteral("identity")).toString() == QStringLiteral("alice@corp"));
    assert(ent8021x.value(QStringLiteral("password")).toString() == QStringLiteral("s3cr3t"));
    assert(ent8021x.value(QStringLiteral("auth-timeout")).toInt() == 8);
    assert(!ent8021x.contains(QStringLiteral("password-flags")));

    const auto newEnt = DBusEngine::buildWifiEnterpriseProfile(
        {}, QStringLiteral("UniNet"), QStringLiteral("bob@uni"), QStringLiteral("pw"), true);
    assert(newEnt.value(QStringLiteral("connection")).value(QStringLiteral("id")).toString() == QStringLiteral("UniNet"));
    assert(!newEnt.value(QStringLiteral("connection")).value(QStringLiteral("uuid")).toString().isEmpty());
    assert(newEnt.value(QStringLiteral("802-11-wireless")).value(QStringLiteral("ssid")).toByteArray() == QByteArray("UniNet"));
    assert(newEnt.value(QStringLiteral("802-11-wireless-security")).value(QStringLiteral("key-mgmt")).toString()
           == QStringLiteral("wpa-eap"));

    // Validation short-circuit emits failure signals without touching system D-Bus
    DBusEngine dbus;
    QString pskErr;
    QString entErr;
    QObject::connect(&dbus, &DBusEngine::wifiPskFinished, [&](const QString& ssid, bool ok, const QString& err) {
      assert(ssid == QStringLiteral("MyNet") && !ok);
      pskErr = err;
    });
    QObject::connect(&dbus, &DBusEngine::wifiEnterpriseFinished, [&](const QString& ssid, bool ok, const QString& err) {
      assert(ssid == QStringLiteral("CorpNet") && !ok);
      entErr = err;
    });
    dbus.connectWifiPsk(QStringLiteral("MyNet"), QStringLiteral("short"));
    dbus.connectWifiEnterprise(QStringLiteral("CorpNet"), QString(), QStringLiteral("pw"));
    assert(!pskErr.isEmpty() && !entErr.isEmpty());
  }

  // Verify PulseEngine invoke slots exist cleanly in meta-object (regression check against invokeMethod warnings)
  PulseEngine pulse;
  assert(pulse.metaObject()->indexOfMethod("refreshState()") >= 0 || pulse.metaObject()->indexOfSlot("scheduleRefresh()") >= 0);
  assert(pulse.metaObject()->indexOfSlot("applySnapshot(QString,QVariantMap)") >= 0);

  // 11. SystemCore icon theme sync resolves global-shell [icons] base -> fallback Adwaita + filters cursor packs
  const QByteArray prevIconDirs = qgetenv("HYPRVIBE_ICON_DIRS");
  const QByteArray prevCfgHome = qgetenv("XDG_CONFIG_HOME");
  qputenv("XDG_CONFIG_HOME", (root + "/iconcfg").toUtf8());

  writeText(root + "/iconstate/theme/icons.theme", "\n");
  const QString appliedIcon = core.syncIconTheme(QString(), root + "/iconstate");
  assert(appliedIcon == core.defaultIconPack());
  assert(QIcon::themeName() == core.defaultIconPack());
  assert(QIcon::fallbackThemeName() == QStringLiteral("Adwaita"));
  const QString explicitIcon = core.syncIconTheme(QStringLiteral("breeze-dark"), root + "/iconstate");
  assert(explicitIcon == QStringLiteral("breeze-dark"));
  assert(QIcon::themeName() == QStringLiteral("breeze-dark"));

  const QString testIconsDir = root + "/test_icons";
  writeText(testIconsDir + "/Adwaita/index.theme", "[Icon Theme]\nName=Adwaita\nHidden=true\nDirectories=scalable/places\n");
  writeText(testIconsDir + "/Adwaita/scalable/places/folder.svg", "<svg/>\n");
  writeText(testIconsDir + "/Papirus/index.theme", "[Icon Theme]\nName=Papirus\nDirectories=64x64/apps\n");
  writeText(testIconsDir + "/Papirus/64x64/apps/folder.svg", "<svg/>\n");
  writeText(testIconsDir + "/Simp1e/index.theme", "[Icon Theme]\nName=Simp1e\n");
  writeText(testIconsDir + "/Simp1e/cursors/left_ptr", "cursor\n");
  writeText(testIconsDir + "/breeze_cursors/index.theme", "[Icon Theme]\nName=Breeze\n");
  writeText(testIconsDir + "/breeze_cursors/cursors/left_ptr", "cursor\n");
  writeText(testIconsDir + "/hicolor/index.theme", "[Icon Theme]\nName=Hicolor\nHidden=true\n");
  writeText(testIconsDir + "/hicolor/64x64/apps/a.svg", "<svg/>\n");

  qputenv("HYPRVIBE_ICON_DIRS", testIconsDir.toUtf8());

  const QStringList discoveredPacks = core.listInstalledIconPacks();
  assert(discoveredPacks == (QStringList{QStringLiteral("Adwaita"), QStringLiteral("Papirus")}));

  const QVariantList pickerItems = core.listIconPackPickerItems(QStringLiteral("Papirus"));
  assert(pickerItems.size() == 2);
  assert(pickerItems[1].toMap().value(QStringLiteral("label")).toString() == QStringLiteral("Papirus"));
  assert(pickerItems[1].toMap().value(QStringLiteral("isActive")).toBool() == true);
  assert(!pickerItems[1].toMap().value(QStringLiteral("icon")).toString().isEmpty());

  const QVariantList preview = core.resolveIconPackPreview(QStringLiteral("Papirus"));
  assert(preview.size() == 12);
  assert(!preview[0].toMap().value(QStringLiteral("path")).toString().isEmpty());

  // 11a. Shared AssetPreviewEngine index.theme parse cache across list + picker + preview & flush
  {
    AssetPreviewEngine assets;
    const QStringList packs = assets.listInstalledIconPacks();
    assert(packs == (QStringList{QStringLiteral("Adwaita"), QStringLiteral("Papirus")}));
    const uint64_t parsesAfterList = assets.indexParseCount();
    assert(parsesAfterList >= 2);
    const QVariantList items = assets.listIconPackPickerItems(QStringLiteral("Papirus"));
    assert(items.size() == 2);
    assert(assets.indexParseCount() == parsesAfterList);
    const QVariantList papPreview = assets.resolveIconPackPreview(QStringLiteral("Papirus"));
    assert(papPreview.size() == 12);
    // Only hicolor (fallback, skipped in listInstalledIconPacks as internal noise) may be newly parsed
    assert(assets.indexParseCount() <= parsesAfterList + 1);
    const uint64_t parsesBeforeFlush = assets.indexParseCount();
    assets.clearIconPreviewCache();
    (void)assets.listInstalledIconPacks();
    assert(assets.indexParseCount() > parsesBeforeFlush);
  }

  // 11b. Cursor theme discovery, synthetic XCursor binary decoding, and 12-tile preview
  auto writeFakeXCursor = [](const QString& path) {
    QDir().mkpath(QFileInfo(path).absolutePath());
    QByteArray bin;
    auto pushU32 = [&](uint32_t v) {
      char b[4] = {
        static_cast<char>(v & 0xffu),
        static_cast<char>((v >> 8) & 0xffu),
        static_cast<char>((v >> 16) & 0xffu),
        static_cast<char>((v >> 24) & 0xffu)
      };
      bin.append(b, 4);
    };
    bin.append("Xcur", 4);
    pushU32(16);          // headerSize
    pushU32(0x10000u);    // version
    pushU32(1);           // ntoc
    pushU32(0xfffd0002u); // type = image
    pushU32(32);          // subtype = nominal size 32
    pushU32(28);          // chunk offset = 16 + 12
    // Image chunk at offset 28: 36-byte header + 2x2 ARGB pixels
    pushU32(36);          // chunk header size
    pushU32(0xfffd0002u); // type
    pushU32(32);          // subtype
    pushU32(1);           // version
    pushU32(2);           // width
    pushU32(2);           // height
    pushU32(0);           // xhot
    pushU32(0);           // yhot
    pushU32(0);           // delay
    for (int i = 0; i < 4; ++i) pushU32(0xffffffffu);
    QFile f(path);
    assert(f.open(QIODevice::WriteOnly));
    assert(f.write(bin) == bin.size());
  };
  writeFakeXCursor(testIconsDir + "/Simp1e/cursors/left_ptr");
  writeFakeXCursor(testIconsDir + "/Simp1e/cursors/pointer");
  writeFakeXCursor(testIconsDir + "/ComixCursors-White/cursors/left_ptr");
  writeText(testIconsDir + "/BrokenCursor/cursors/left_ptr", "NOT_XCUR");

  const QStringList cursorThemes = core.listInstalledCursorThemes();
  assert(cursorThemes.size() == 4);
  assert(cursorThemes[0] == QStringLiteral("Simp1e"));
  assert(cursorThemes.contains(QStringLiteral("ComixCursors-White")));
  assert(cursorThemes.contains(QStringLiteral("breeze_cursors")));

  const QVariantList cursorItems = core.listCursorThemePickerItems(QStringLiteral("ComixCursors-White"));
  assert(cursorItems.size() == 4);
  bool foundComix = false;
  for (const QVariant& item : cursorItems) {
    const QVariantMap m = item.toMap();
    if (m.value(QStringLiteral("label")).toString() == QStringLiteral("ComixCursors-White")) {
      foundComix = true;
      assert(m.value(QStringLiteral("isActive")).toBool() == true);
      assert(m.value(QStringLiteral("icon")).toString().startsWith(QStringLiteral("data:image/png;base64,")));
    }
  }
  assert(foundComix);

  const QVariantList cursorPreview = core.resolveCursorThemePreview(QStringLiteral("Simp1e"));
  assert(cursorPreview.size() == 12);
  assert(cursorPreview[0].toMap().value(QStringLiteral("path")).toString().startsWith(QStringLiteral("data:image/png;base64,")));
  assert(cursorPreview[1].toMap().value(QStringLiteral("path")).toString().startsWith(QStringLiteral("data:image/png;base64,")));
  // Corrupted file must safely return empty path without crashing under ASan/UBSan
  const QVariantList brokenPreview = core.resolveCursorThemePreview(QStringLiteral("BrokenCursor"));
  assert(brokenPreview.size() == 12);
  assert(brokenPreview[0].toMap().value(QStringLiteral("path")).toString().isEmpty());

  core.clearIconPreviewCache();
  core.trimMemory();

  writeText(root + "/iconcfg/hyprvibe/global-shell.toml", "[icons]\nbase = \"Papirus\"\n");
  assert(core.syncIconTheme(QString(), root + "/iconstate") == QStringLiteral("Papirus"));

  writeText(root + "/iconcfg/hyprvibe/global-shell.toml", "[icons]\nbase = \"RemovedPack\"\n");
  assert(core.syncIconTheme(QString(), root + "/iconstate") == QStringLiteral("Adwaita"));

  if (prevIconDirs.isNull()) qunsetenv("HYPRVIBE_ICON_DIRS");
  else qputenv("HYPRVIBE_ICON_DIRS", prevIconDirs);
  if (prevCfgHome.isNull()) qunsetenv("XDG_CONFIG_HOME");
  else qputenv("XDG_CONFIG_HOME", prevCfgHome);

  // 12. Hyprland monitor_scale defaults/clamping/Lua rendering + [ui] scale TOML round-trip
  const QVariantMap hyprDef = core.defaultHyprGlobal();
  assert(std::abs(hyprDef.value(QStringLiteral("monitor_scale")).toDouble()) < 0.001);
  const QVariantMap hyprClamped = core.parseHyprGlobal(
    QStringLiteral("-- hyprvibe-settings: {\"monitor_scale\":9.5}\n"));
  assert(std::abs(hyprClamped.value(QStringLiteral("monitor_scale")).toDouble() - 3.0) < 0.001);
  const QVariantMap hyprSubMin = core.parseHyprGlobal(
    QStringLiteral("-- hyprvibe-settings: {\"monitor_scale\":0.2}\n"));
  assert(std::abs(hyprSubMin.value(QStringLiteral("monitor_scale")).toDouble() - 0.5) < 0.001);
  QVariantMap hyprCustom = hyprDef;
  hyprCustom.insert(QStringLiteral("monitor_scale"), 2.0);
  const QString luaWithScale = core.renderHyprGlobal(hyprCustom);
  assert(luaWithScale.contains(QStringLiteral("hyprvibe_apply_monitor_scale(2.00)")));
  const QString luaAutoScale = core.renderHyprGlobal(hyprDef);
  assert(!luaAutoScale.contains(QStringLiteral("opts.scale =")));
  const QString renderedUi = core.renderShellToml({{QStringLiteral("ui.scale"), 1.25}});
  const QVariantMap parsedUi = core.parseShellToml(renderedUi);
  assert(parsedUi.value(QStringLiteral("ui.scale")).toString() == QStringLiteral("1.25"));

  // 13. Canonical defaults loader (templates/defaults.toml + HYPRVIBE_DEFAULTS_TOML override)
  const QByteArray prevDefaultsEnv = qgetenv("HYPRVIBE_DEFAULTS_TOML");
  const QVariantMap repoCanon = core.canonicalDefaults();
  assert(repoCanon.value(QStringLiteral("sizes.body")).toString() == QStringLiteral("15"));
  assert(repoCanon.value(QStringLiteral("desktop.icon-pack")).toString() == QStringLiteral("Flat-Remix-Grey-Dark"));
  assert(repoCanon.value(QStringLiteral("desktop.cursor-size")).toString() == QStringLiteral("26"));
  assert(repoCanon.value(QStringLiteral("scope-keys.surfaces")).toString().contains(QStringLiteral("polkit.background-alpha")));
  const QString customDefaultsPath = root + QStringLiteral("/custom-defaults.toml");
  writeText(customDefaultsPath, "[sizes]\nbody = 17\n[hypr-global]\ngaps-out = 9\n");
  qputenv("HYPRVIBE_DEFAULTS_TOML", customDefaultsPath.toUtf8());
  assert(core.canonicalDefaults().value(QStringLiteral("sizes.body")).toString() == QStringLiteral("17"));
  assert(core.defaultFontSizes().value(QStringLiteral("sizes.body")).toString() == QStringLiteral("17"));
  assert(core.defaultHyprGlobal().value(QStringLiteral("gaps_out")).toInt() == 9);

  // 13b. canonicalDefaults() (path, mtime) cache hit + invalidation on file edit + clearCache()/trimMemory() flush
  {
    ConfigCodec codec;
    const QVariantMap d1 = codec.canonicalDefaults();
    assert(d1.value(QStringLiteral("sizes.body")).toString() == QStringLiteral("17"));
    assert(codec.defaultsLoadCount() == 1);
    // Second call on unmodified file must hit cache (zero reload)
    const QVariantMap d2 = codec.canonicalDefaults();
    assert(d2.value(QStringLiteral("sizes.body")).toString() == QStringLiteral("17"));
    assert(codec.defaultsLoadCount() == 1);

    // Same-length in-place edit + explicit +2s mtime bump must invalidate cache
    writeText(customDefaultsPath, "[sizes]\nbody = 19\n[hypr-global]\ngaps-out = 9\n");
    const QByteArray nativeCustom = QFile::encodeName(customDefaultsPath);
    struct stat stBefore{};
    assert(::stat(nativeCustom.constData(), &stBefore) == 0);
    struct timespec bumped[2] = {
      stBefore.st_atim,
      {stBefore.st_mtim.tv_sec + 2, stBefore.st_mtim.tv_nsec},
    };
    assert(::utimensat(AT_FDCWD, nativeCustom.constData(), bumped, 0) == 0);

    const QVariantMap d3 = codec.canonicalDefaults();
    assert(d3.value(QStringLiteral("sizes.body")).toString() == QStringLiteral("19"));
    assert(codec.defaultsLoadCount() == 2);
    // Subsequent call hits cache again
    assert(codec.canonicalDefaults().value(QStringLiteral("sizes.body")).toString() == QStringLiteral("19"));
    assert(codec.defaultsLoadCount() == 2);
    // Explicit cache flush forces reload
    codec.clearCache();
    assert(codec.canonicalDefaults().value(QStringLiteral("sizes.body")).toString() == QStringLiteral("19"));
    assert(codec.defaultsLoadCount() == 3);

    // SystemCore::trimMemory() flushes ConfigCodec cache too
    assert(core.canonicalDefaults().value(QStringLiteral("sizes.body")).toString() == QStringLiteral("19"));
    core.trimMemory();
    assert(core.canonicalDefaults().value(QStringLiteral("sizes.body")).toString() == QStringLiteral("19"));
  }

  if (prevDefaultsEnv.isNull()) qunsetenv("HYPRVIBE_DEFAULTS_TOML");
  else qputenv("HYPRVIBE_DEFAULTS_TOML", prevDefaultsEnv);

  // 14. Split Global vs Theme codecs & theme base preset loader
  const QVariantMap hgDef = core.defaultHyprGlobal();
  assert(hgDef.size() == 9);
  assert(hgDef.contains(QStringLiteral("monitor_scale")) && hgDef.contains(QStringLiteral("animations_enabled")) && hgDef.contains(QStringLiteral("rounding")) && hgDef.contains(QStringLiteral("gaps_in")) && hgDef.contains(QStringLiteral("gaps_out")) && hgDef.contains(QStringLiteral("border_size")));
  assert(!hgDef.contains(QStringLiteral("blur_enabled")));

  const QVariantMap htDef = core.defaultHyprTheme();
  assert(htDef.size() == 6);
  assert(htDef.contains(QStringLiteral("active_opacity")) && htDef.contains(QStringLiteral("shadow_enabled")));
  assert(!htDef.contains(QStringLiteral("monitor_scale")) && !htDef.contains(QStringLiteral("vrr")) && !htDef.contains(QStringLiteral("rounding")) && !htDef.contains(QStringLiteral("gaps_in")) && !htDef.contains(QStringLiteral("gaps_out")) && !htDef.contains(QStringLiteral("border_size")));

  QVariantMap hgCustom = hgDef;
  hgCustom.insert(QStringLiteral("monitor_scale"), 1.5);
  hgCustom.insert(QStringLiteral("vrr"), 1);
  hgCustom.insert(QStringLiteral("animations_enabled"), false);
  const QString luaGlobal = core.renderHyprGlobal(hgCustom);
  assert(luaGlobal.contains(QStringLiteral("gaps_in")));
  assert(luaGlobal.contains(QStringLiteral("rounding")));
  assert(luaGlobal.contains(QStringLiteral("hyprvibe_apply_monitor_scale(1.50)")));
  const QVariantMap hgParsed = core.parseHyprGlobal(luaGlobal);
  assert(hgParsed.value(QStringLiteral("vrr")).toInt() == 1);
  assert(hgParsed.value(QStringLiteral("animations_enabled")).toBool() == false);
  assert(std::abs(hgParsed.value(QStringLiteral("monitor_scale")).toDouble() - 1.5) < 0.001);
  assert(core.writeFileAtomic(root + QStringLiteral("/hypr-global.lua"), luaGlobal));
  if (!QStandardPaths::findExecutable(QStringLiteral("luac")).isEmpty()) {
    assert(QProcess::execute(QStringLiteral("luac"), {QStringLiteral("-p"), root + QStringLiteral("/hypr-global.lua")}) == 0);
  }

  writeText(root + QStringLiteral("/split_themes/iron-man/colors.toml"), "accent=\"#ff0000\"\n");
  writeText(root + QStringLiteral("/split_themes/iron-man/fonts.toml"),
            "[roles]\nheading = \"Adwaita Sans\"\nbody = \"Hack\"\n[apps]\nterminal = \"0xProto Nerd Font\"\ngtk = \"Cantarell\"\n[sizes]\nheading = 22\nterminal = 13\n[weights]\nheading = 600\n");
  writeText(root + QStringLiteral("/split_themes/iron-man/defaults.toml"),
            "[effects]\nenabled = true\nbar-glitch = \"combo\"\n");
  const QVariantMap baseVals = core.loadThemeBaseValues(root + QStringLiteral("/split_themes"), root + QStringLiteral("/no_user"), QStringLiteral("iron-man"));
  assert(baseVals.value(QStringLiteral("roles.heading")).toString() == QStringLiteral("Adwaita Sans"));
  assert(baseVals.value(QStringLiteral("roles.clock")).toString() == QStringLiteral("JetBrainsMono Nerd Font"));
  assert(baseVals.value(QStringLiteral("apps.terminal")).toString() == QStringLiteral("0xProto Nerd Font"));
  assert(baseVals.value(QStringLiteral("sizes.heading")).toString() == QStringLiteral("22"));
  assert(baseVals.value(QStringLiteral("sizes.body")).toString() == QStringLiteral("15"));
  assert(baseVals.value(QStringLiteral("sizes.mono")).toString() == QStringLiteral("15"));
  assert(baseVals.value(QStringLiteral("sizes.clock")).toString() == QStringLiteral("16"));
  assert(baseVals.value(QStringLiteral("sizes.terminal")).toString() == QStringLiteral("13"));
  assert(baseVals.value(QStringLiteral("sizes.gtk")).toString() == QStringLiteral("12"));
  assert(baseVals.value(QStringLiteral("weights.heading")).toString() == QStringLiteral("600"));
  assert(baseVals.value(QStringLiteral("effects.enabled")).toString() == QStringLiteral("true"));
  assert(baseVals.value(QStringLiteral("effects.bar-glitch")).toString() == QStringLiteral("combo"));

  const QVariantMap defSizes = core.defaultFontSizes();
  assert(defSizes.value(QStringLiteral("sizes.heading")).toString() == QStringLiteral("18"));
  assert(defSizes.value(QStringLiteral("sizes.body")).toString() == QStringLiteral("15"));
  assert(defSizes.value(QStringLiteral("sizes.mono")).toString() == QStringLiteral("15"));
  assert(defSizes.value(QStringLiteral("sizes.clock")).toString() == QStringLiteral("16"));
  assert(defSizes.value(QStringLiteral("sizes.terminal")).toString() == QStringLiteral("13"));
  assert(defSizes.value(QStringLiteral("sizes.gtk")).toString() == QStringLiteral("12"));

  // Default icon pack prefers Flat-Remix-Grey-Dark when installed, else Adwaita
  {
    const QString prevIconEnv = qEnvironmentVariable("HYPRVIBE_ICON_DIRS");
    const QString prevCfgEnv = qEnvironmentVariable("XDG_CONFIG_HOME");
    const QString frDir = root + QStringLiteral("/fr_icons");
    const QString frCfg = root + QStringLiteral("/fr_cfg");
    writeText(frDir + QStringLiteral("/Adwaita/index.theme"), "[Icon Theme]\nName=Adwaita\nHidden=true\nDirectories=scalable/places\n");
    writeText(frDir + QStringLiteral("/Adwaita/scalable/places/folder.svg"), "<svg/>\n");
    writeText(frDir + QStringLiteral("/Papirus/index.theme"), "[Icon Theme]\nName=Papirus\nDirectories=64x64/apps\n");
    writeText(frDir + QStringLiteral("/Papirus/64x64/apps/folder.svg"), "<svg/>\n");
    qputenv("HYPRVIBE_ICON_DIRS", frDir.toUtf8());
    qputenv("XDG_CONFIG_HOME", frCfg.toUtf8());
    assert(core.defaultIconPack() == QStringLiteral("Adwaita"));

    writeText(frDir + QStringLiteral("/Flat-Remix-Grey-Dark/index.theme"), "[Icon Theme]\nName=Flat-Remix-Grey-Dark\nDirectories=scalable/places\n");
    writeText(frDir + QStringLiteral("/Flat-Remix-Grey-Dark/scalable/places/folder.svg"), "<svg/>\n");
    assert(core.defaultIconPack() == QStringLiteral("Flat-Remix-Grey-Dark"));
    const QStringList frPacks = core.listInstalledIconPacks();
    assert(frPacks.size() == 3 && frPacks[0] == QStringLiteral("Flat-Remix-Grey-Dark") && frPacks[1] == QStringLiteral("Adwaita"));
    assert(core.syncIconTheme(QString(), root + QStringLiteral("/fr_state")) == QStringLiteral("Flat-Remix-Grey-Dark"));

    if (prevIconEnv.isNull()) qunsetenv("HYPRVIBE_ICON_DIRS");
    else qputenv("HYPRVIBE_ICON_DIRS", prevIconEnv.toUtf8());
    if (prevCfgEnv.isNull()) qunsetenv("XDG_CONFIG_HOME");
    else qputenv("XDG_CONFIG_HOME", prevCfgEnv.toUtf8());
  }

  const QVariantMap splitTomlSrc = {
    {QStringLiteral("roles.heading"), QStringLiteral("Adwaita Sans")},
    {QStringLiteral("apps.gtk"), QStringLiteral("Cantarell")},
    {QStringLiteral("hyprland.gaps_in"), 7},
    {QStringLiteral("effects.enabled"), true},
  };
  const QString splitToml = core.renderShellToml(splitTomlSrc);
  const QVariantMap splitParsed = core.parseShellToml(splitToml);
  assert(splitParsed.value(QStringLiteral("roles.heading")).toString() == QStringLiteral("Adwaita Sans"));
  assert(splitParsed.value(QStringLiteral("apps.gtk")).toString() == QStringLiteral("Cantarell"));
  assert(splitParsed.value(QStringLiteral("hyprland.gaps_in")).toString() == QStringLiteral("7"));
  // Delete cleanup check
  const QString delTmp = root + QStringLiteral("/del_check.toml");
  writeText(delTmp, "[ui]\nscale = 1.0\n");
  assert(core.deleteFileIfExists(delTmp));
  assert(!core.pathExists(delTmp));

  // TOML newline/tab escaping security & round-trip check
  const QVariantMap injMap = {
    {QStringLiteral("font.family"), QStringLiteral("Hack\n[evil]\npwn = true\t\"")},
  };
  const QString safeToml = core.renderShellToml(injMap);
  assert(!safeToml.contains(QStringLiteral("\n[evil]")));
  const QVariantMap injParsed = core.parseShellToml(safeToml);
  assert(injParsed.value(QStringLiteral("font.family")).toString()
         == QStringLiteral("Hack\n[evil]\npwn = true\t\""));

  // HyprGlobal clamping check (current code path used by SettingsService)
  const QVariantMap hgClamped = core.parseHyprGlobal(
    QStringLiteral("-- hyprvibe-settings: {\"monitor_scale\":9.5,\"rounding\":-4}\n"));
  assert(std::abs(hgClamped.value(QStringLiteral("monitor_scale")).toDouble() - 3.0) < 0.001);
  assert(hgClamped.value(QStringLiteral("rounding")).toInt() == 0);

  // LauncherModel v2: Pango unclosed '<', structured TSV & JSONL IPC, 0600 socket perms, 10k perf
  {
    LauncherModel ipcModel;
    const QString sockPath = root + QStringLiteral("/launcher-test.sock");
    assert(ipcModel.startIpcServer(sockPath));
    struct stat st{};
    assert(::lstat(sockPath.toUtf8().constData(), &st) == 0);
    assert((st.st_mode & 0777) == 0600);

    loadLinesViaIpc(app, ipcModel, sockPath,
                    {QStringLiteral("1 < 2 and 3 > 2"), QStringLiteral("<span color=\"#fff\">Clean</span>")},
                    true);
    assert(ipcModel.count() == 2);
    assert(ipcModel.labelAt(0) == QStringLiteral("1 < 2 and 3 > 2"));
    assert(ipcModel.labelAt(1) == QStringLiteral("Clean"));

    const qint64 us10k = runSynthetic10kBenchmark(app, ipcModel, sockPath, QStringLiteral("srv99"));
    assert(us10k >= 0 && us10k < 25000);

    const QByteArray tsvResp = runIpcRoundTrip(
        app, ipcModel, sockPath,
        R"({"preset":"profiles","mode":"list","inputFormat":"tsv"})",
        "perf\tPerformance\tMax clock\t\t\t\nbal\tBalanced\tAuto\t\t\tactive\n",
        QStringLiteral("OK\tbal\n"));
    assert(tsvResp == "OK\tbal\n");
    assert(ipcModel.count() == 2);
    assert(ipcModel.rowAt(0).value(QStringLiteral("actionValue")).toString() == QStringLiteral("perf"));
    assert(ipcModel.rowAt(0).value(QStringLiteral("label")).toString() == QStringLiteral("Performance"));
    assert(ipcModel.rowAt(1).value(QStringLiteral("isActive")).toBool() == true);

    const QByteArray jsonlResp = runIpcRoundTrip(
        app, ipcModel, sockPath,
        R"({"preset":"clipboard","mode":"search","inputFormat":"jsonl","binds":"ctrl+c:10"})",
        "{\"id\":\"id42\",\"label\":\"Hello World\",\"subtext\":\"text\",\"active\":true}\n",
        QStringLiteral("ACTION\t10\tid42\n"));
    assert(jsonlResp == "ACTION\t10\tid42\n");
    assert(ipcModel.count() == 1);
    assert(ipcModel.rowAt(0).value(QStringLiteral("actionValue")).toString() == QStringLiteral("id42"));
    assert(ipcModel.rowAt(0).value(QStringLiteral("label")).toString() == QStringLiteral("Hello World"));

    // B-01 regression: signal handlers calling rowAt(0)/rowAt(count-1) when shrinking/emptying model
    int reentrantChecks = 0;
    auto checkRows = [&]() {
      ++reentrantChecks;
      const int cnt = ipcModel.count();
      if (cnt > 0) {
        (void)ipcModel.rowAt(0);
        (void)ipcModel.rowAt(cnt - 1);
      } else {
        assert(ipcModel.rowAt(0).isEmpty());
        assert(ipcModel.rowAt(-1).isEmpty());
      }
    };
    QObject::connect(&ipcModel, &LauncherModel::totalCountChanged, checkRows);
    QObject::connect(&ipcModel, &LauncherModel::queryChanged, checkRows);
    QObject::connect(&ipcModel, &LauncherModel::categoryFilterChanged, checkRows);

    ipcModel.loadItems({
      QVariantMap{{QStringLiteral("label"), QStringLiteral("One")}, {QStringLiteral("tags"), QStringLiteral("cat1")}},
      QVariantMap{{QStringLiteral("label"), QStringLiteral("Two")}, {QStringLiteral("tags"), QStringLiteral("cat1")}},
      QVariantMap{{QStringLiteral("label"), QStringLiteral("Three")}, {QStringLiteral("tags"), QStringLiteral("cat2")}},
      QVariantMap{{QStringLiteral("label"), QStringLiteral("Four")}, {QStringLiteral("tags"), QStringLiteral("cat2")}},
    });
    ipcModel.setCategoryFilter(QStringLiteral("cat1"));
    ipcModel.loadItems({QVariantMap{{QStringLiteral("label"), QStringLiteral("Only")}}});
    ipcModel.loadItems({});

    ipcModel.loadItems({
      QVariantMap{{QStringLiteral("label"), QStringLiteral("A")}},
      QVariantMap{{QStringLiteral("label"), QStringLiteral("B")}},
      QVariantMap{{QStringLiteral("label"), QStringLiteral("C")}},
    });
    ipcModel.setCategoryFilter(QStringLiteral("other"));
    loadLinesViaIpc(app, ipcModel, sockPath, {QStringLiteral("Solo")}, false);
    loadLinesViaIpc(app, ipcModel, sockPath, {}, false);

    loadLinesViaIpc(app, ipcModel, sockPath, {QStringLiteral("X"), QStringLiteral("Y"), QStringLiteral("Z")}, false);
    ipcModel.setCategoryFilter(QStringLiteral("catx"));
    ipcModel.setQuery(QStringLiteral("z"));
    const QByteArray shrinkResp = runIpcRoundTrip(
        app, ipcModel, sockPath,
        R"({"preset":"list","mode":"list","query":""})",
        "",
        QStringLiteral("CANCEL\n"));
    assert(shrinkResp == "CANCEL\n");
    assert(ipcModel.count() == 0);
    assert(reentrantChecks >= 6);
  }

  // B-17 regression: empty/whitespace query must still HTML-escape label in HighlightedLabelRole
  {
    LauncherModel escModel;
    const QString xssLabel = QStringLiteral("<img src=\"file:///etc/passwd\">");
    escModel.loadItems({QVariantMap{{QStringLiteral("label"), xssLabel}}});
    escModel.setQuery(QStringLiteral(" "));
    const QString escaped = escModel.data(escModel.index(0), LauncherModel::HighlightedLabelRole).toString();
    assert(escaped == xssLabel.toHtmlEscaped());
    assert(!escaped.contains(QLatin1String("<img")));
    escModel.setQuery(QString());
    assert(escModel.data(escModel.index(0), LauncherModel::HighlightedLabelRole).toString() == xssLabel.toHtmlEscaped());
  }

  // 15. Auto-generated hyprvibelauncher.qmltypes freshness & completeness contract
#if defined(HYPRVIBE_GENERATED_QMLTYPES_PATH) && defined(HYPRVIBE_TRACKED_QMLTYPES_PATH)
  {
    auto readAll = [](const QString& path) -> QByteArray {
      QFile f(path);
      assert(f.open(QIODevice::ReadOnly));
      return f.readAll();
    };
    const QByteArray generated = readAll(QString::fromUtf8(HYPRVIBE_GENERATED_QMLTYPES_PATH));
    const QByteArray tracked = readAll(QString::fromUtf8(HYPRVIBE_TRACKED_QMLTYPES_PATH));
    assert(!generated.isEmpty());
    assert(generated.startsWith("import QtQuick.tooling"));
    assert(generated.contains("auto-generated by qmltyperegistrar"));
    assert(generated.contains("HyprVibeLauncher/LauncherModel 1.0"));
    assert(generated.contains("HyprVibeLauncher/SystemCore 1.0"));
    assert(generated.contains("isSingleton: true"));
    // Previously missing SystemCore members
    for (const char* requiredMember : {
           "name: \"connectWifiPsk\"",
           "name: \"wifiPskFinished\"",
           "name: \"canonicalDefaults\"",
           "name: \"defaultFontSizes\"",
           "name: \"defaultIconPack\"",
           "name: \"sendMpdCommand\"",
         }) {
      assert(generated.contains(requiredMember));
    }
    // Deleted zombie methods, moved bar-layout helpers, & Qt internal types must never reappear
    for (const char* forbidden : {
           "defaultHyprOverrides",
           "parseHyprOverrides",
           "renderHyprOverrides",
           "readBatterySysfs",
           "normalizeHyprTheme",
           "loadLines",
           "runSynthetic10kBenchmark",
           "name: \"layoutHasWidget\"",
           "name: \"toggleBarWidget\"",
           "name: \"moveBarWidget\"",
           "name: \"QAbstractItemModel\"",
         }) {
      assert(!generated.contains(forbidden));
    }
    // Exactly 4 default-argument overloads of setBacklightRaw (4, 3, 2, 1 args; no copy-paste dupes)
    int blRawCount = 0;
    qsizetype pos = 0;
    const QByteArray needle("name: \"setBacklightRaw\"");
    while ((pos = generated.indexOf(needle, pos)) >= 0) {
      ++blRawCount;
      pos += needle.size();
    }
    assert(blRawCount == 4);

    if (generated != tracked) {
      std::fprintf(stderr,
                   "ERROR: Tracked Launcher/HyprVibeLauncher/hyprvibelauncher.qmltypes is out of sync "
                   "with freshly generated qmltyperegistrar output (%lld vs %lld bytes). "
                   "Run ./bin/build-launcher.sh to update it.\n",
                   static_cast<long long>(tracked.size()),
                   static_cast<long long>(generated.size()));
      assert(generated == tracked);
    }
  }
#endif

  std::printf("hyprvibe-core-tests: ALL ASSERTIONS PASSED\n");
  return 0;
}
