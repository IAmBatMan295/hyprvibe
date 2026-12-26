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
#include <cassert>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

static void writeText(const QString& path, const QByteArray& content) {
  QFileInfo fi(path);
  QDir().mkpath(fi.absolutePath());
  QFile f(path);
  assert(f.open(QIODevice::WriteOnly | QIODevice::Truncate));
  f.write(content);
  f.close();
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

  // 4. Battery sysfs (AC online, power_now, energy_full, cycles, threshold)
  writeText(root + "/ps/AC/type", "Mains\n");
  writeText(root + "/ps/AC/online", "1\n");
  writeText(root + "/ps/BAT0/type", "Battery\n");
  writeText(root + "/ps/BAT0/power_now", "12500000\n");
  writeText(root + "/ps/BAT0/energy_full", "72000000\n");
  writeText(root + "/ps/BAT0/cycle_count", "42\n");
  writeText(root + "/ps/BAT0/charge_control_start_threshold", "55\n");
  writeText(root + "/ps/BAT0/charge_control_end_threshold", "80\n");
  const QVariantMap bat = core.readBatterySysfs(root + "/ps");
  assert(bat.value("acOnline").toBool());
  assert(bat.value("rate").toString() == "12.5W");
  assert(bat.value("size").toString() == "72Wh");
  assert(bat.value("cycles").toString() == "42");
  assert(bat.value("threshold").toString() == "55-80%");

  // 5. MPD socket /proc/net/tcp gate (must match port & LISTEN on SAME socket line)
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
    {"font.base-size", 15},
    {"corner.radius", 0},
    {"effects.animations", false},
    {"launcher.anchor", QString("top")},
    {"launcher.width", 440}
  };
  const QString toml = core.renderShellToml(vals);
  const QVariantMap parsed = core.parseShellToml(toml);
  assert(parsed.value("font.family").toString() == "JetBrainsMono \"Custom\"\\Slab");
  assert(parsed.value("font.base-size").toString() == "15");
  assert(parsed.value("corner.radius").toString() == "0");
  assert(parsed.value("effects.animations").toString() == "false");
  assert(parsed.value("launcher.anchor").toString() == "top");
  assert(parsed.value("launcher.width").toString() == "440");

  // 7. Hyprland overrides round-trip & optional luac -p validation
  const QString luaOut = core.renderHyprOverrides({
    {"gaps_in", 4}, {"gaps_out", 8}, {"border_size", 2}, {"rounding", 6},
    {"active_opacity", 0.98}, {"inactive_opacity", 0.85},
    {"blur_enabled", true}, {"blur_size", 6}, {"blur_passes", 2},
    {"shadow_enabled", false}, {"animations_enabled", true},
    {"follow_mouse", 1}, {"natural_scroll", true}, {"vrr", 2}
  });
  const QVariantMap hyprParsed = core.parseHyprOverrides(luaOut);
  assert(hyprParsed.value("gaps_in").toInt() == 4);
  assert(hyprParsed.value("shadow_enabled").toBool() == false);
  assert(core.writeFileAtomic(root + "/hypr-overrides.lua", luaOut));
  if (!QStandardPaths::findExecutable("luac").isEmpty()) {
    assert(QProcess::execute("luac", {"-p", root + "/hypr-overrides.lua"}) == 0);
  }

  // 8. Atomic file write + theme directory discovery + layout helpers + fonts
  writeText(root + "/themes/iron-man/colors.toml", "foreground=\"#ffffff\"\n");
  writeText(root + "/themes/invalid/notes.txt", "ignore\n");
  const QStringList th = core.listThemes(root + "/themes", root + "/user_themes");
  assert(th.size() == 1 && th.first() == "iron-man");
  assert(core.listFontFamilies().size() <= 120);
  const QStringList curated = SystemCore::curateFontFamilies({
    QStringLiteral("Noto Sans"),
    QStringLiteral("Noto Sans Adlam"),
    QStringLiteral("Noto Serif Thai"),
    QStringLiteral("Noto Serif"),
    QStringLiteral("Noto Sans Mono"),
    QStringLiteral("NotoSans Nerd Font"),
    QStringLiteral("JetBrainsMono Nerd Font"),
    QStringLiteral("JetBrainsMono Nerd Font Mono"),
    QStringLiteral("JetBrainsMono NFP"),
    QStringLiteral("JetBrainsMonoNL Nerd Font"),
    QStringLiteral("BlexMono Nerd Font Mono ExtraLight"),
    QStringLiteral("Monaspace Krypton SemiWide ExtraBold"),
    QStringLiteral("SpaceMono Nerd Font [CF  ]"),
    QStringLiteral("Orbitron"),
    QStringLiteral("Ubuntu Sans Bold"),
    QStringLiteral("Bitstream Vera Sans Bold"),
    QStringLiteral("FreeSans"),
    QStringLiteral("DejaVu Sans"),
    QStringLiteral("FontAwesome"),
    QStringLiteral("Noto Color Emoji"),
    QStringLiteral("Sans Serif"),
  });
  assert(curated.contains(QStringLiteral("Noto Sans")));
  assert(curated.contains(QStringLiteral("Noto Serif")));
  assert(curated.contains(QStringLiteral("Noto Sans Mono")));
  assert(curated.contains(QStringLiteral("NotoSans Nerd Font")));
  assert(curated.contains(QStringLiteral("JetBrainsMono Nerd Font")));
  assert(curated.contains(QStringLiteral("Monaspace Krypton")));
  assert(curated.contains(QStringLiteral("SpaceMono Nerd Font")));
  assert(curated.contains(QStringLiteral("Orbitron")));
  assert(curated.contains(QStringLiteral("Ubuntu Sans")));
  assert(curated.contains(QStringLiteral("Bitstream Vera Sans")));
  assert(curated.contains(QStringLiteral("FreeSans")));
  assert(curated.contains(QStringLiteral("DejaVu Sans")));
  assert(curated.contains(QStringLiteral("Sans Serif")));
  assert(!curated.contains(QStringLiteral("Noto Color Emoji")));
  assert(!curated.contains(QStringLiteral("FontAwesome")));
  assert(!curated.contains(QStringLiteral("Noto Sans Adlam")));
  assert(!curated.contains(QStringLiteral("Noto Serif Thai")));
  assert(!curated.contains(QStringLiteral("JetBrainsMono Nerd Font Mono")));
  assert(!curated.contains(QStringLiteral("JetBrainsMono NFP")));
  assert(!curated.contains(QStringLiteral("JetBrainsMonoNL Nerd Font")));
  assert(!curated.contains(QStringLiteral("BlexMono Nerd Font Mono")));
  assert(!curated.contains(QStringLiteral("Monaspace Krypton SemiWide ExtraBold")));
  assert(!core.monospaceFontFamily().isEmpty());
  assert(!core.iconFontFamily().isEmpty());
  assert(core.queryMpdStatus(root + QStringLiteral("/no_mpd")).value(QStringLiteral("state")).toString() == QStringLiteral("Stop"));

  QVariantMap layout;
  layout = core.toggleBarWidget(layout, "right", "hyprvibe.audio", true);
  layout = core.toggleBarWidget(layout, "right", "hyprvibe.network", true);
  assert(core.layoutHasWidget(layout, "right", "hyprvibe.audio"));
  layout = core.moveBarWidget(layout, "right", 0, 1);
  assert(layout.value("right").toList().first().toMap().value("id").toString() == "hyprvibe.network");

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

  // 10. DBusEngine band mappers & PulseEngine smoke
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
  assert(appliedIcon == QStringLiteral("Adwaita"));
  assert(QIcon::themeName() == QStringLiteral("Adwaita"));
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
  const QVariantMap hyprDef = core.defaultHyprOverrides();
  assert(std::abs(hyprDef.value(QStringLiteral("monitor_scale")).toDouble()) < 0.001);
  const QVariantMap hyprClamped = core.parseHyprOverrides(
    QStringLiteral("-- hyprvibe-settings: {\"monitor_scale\":9.5}\n"));
  assert(std::abs(hyprClamped.value(QStringLiteral("monitor_scale")).toDouble() - 3.0) < 0.001);
  const QVariantMap hyprSubMin = core.parseHyprOverrides(
    QStringLiteral("-- hyprvibe-settings: {\"monitor_scale\":0.2}\n"));
  assert(std::abs(hyprSubMin.value(QStringLiteral("monitor_scale")).toDouble() - 0.5) < 0.001);
  QVariantMap hyprCustom = hyprDef;
  hyprCustom.insert(QStringLiteral("monitor_scale"), 2.0);
  const QString luaWithScale = core.renderHyprOverrides(hyprCustom);
  assert(luaWithScale.contains(QStringLiteral("opts.scale = 2.00")));
  const QString luaAutoScale = core.renderHyprOverrides(hyprDef);
  assert(!luaAutoScale.contains(QStringLiteral("opts.scale =")));
  const QString renderedUi = core.renderShellToml({{QStringLiteral("ui.scale"), 1.25}});
  const QVariantMap parsedUi = core.parseShellToml(renderedUi);
  assert(parsedUi.value(QStringLiteral("ui.scale")).toString() == QStringLiteral("1.25"));

  // 13. Split Global vs Theme codecs, theme base preset loader, file cleanup & legacy migration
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
  assert(luaGlobal.contains(QStringLiteral("opts.scale = 1.50")));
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
            "[roles]\nheading = \"Adwaita Sans\"\nbody = \"Hack\"\n[apps]\nterminal = \"0xProto Nerd Font\"\ngtk = \"Cantarell\"\n");
  writeText(root + QStringLiteral("/split_themes/iron-man/defaults.toml"),
            "[effects]\nenabled = true\nbar-glitch = \"combo\"\n");
  const QVariantMap baseVals = core.loadThemeBaseValues(root + QStringLiteral("/split_themes"), root + QStringLiteral("/no_user"), QStringLiteral("iron-man"));
  assert(baseVals.value(QStringLiteral("roles.heading")).toString() == QStringLiteral("Adwaita Sans"));
  assert(baseVals.value(QStringLiteral("roles.clock")).toString() == QStringLiteral("JetBrainsMono Nerd Font"));
  assert(baseVals.value(QStringLiteral("apps.terminal")).toString() == QStringLiteral("0xProto Nerd Font"));
  assert(baseVals.value(QStringLiteral("effects.enabled")).toString() == QStringLiteral("true"));
  assert(baseVals.value(QStringLiteral("effects.bar-glitch")).toString() == QStringLiteral("combo"));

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

  // Legacy migration test
  const QString legCfg = root + QStringLiteral("/leg_hv");
  writeText(legCfg + QStringLiteral("/shell.toml"),
            "[ui]\nscale = 1.15\n[launcher]\nanchor = \"top\"\n[font]\nbase-size = 16\nfamily = \"Hack\"\n[effects]\nenabled = true\n");
  writeText(legCfg + QStringLiteral("/hypr-overrides.lua"),
            "-- hyprvibe-settings: {\"animations_enabled\":false,\"monitor_scale\":1.25,\"gaps_in\":9,\"rounding\":12}\n");
  assert(core.migrateLegacySettings(legCfg, QStringLiteral("gruvbox")));
  assert(core.pathExists(legCfg + QStringLiteral("/global-shell.toml")));
  assert(core.pathExists(legCfg + QStringLiteral("/hypr-global.lua")));
  assert(core.pathExists(legCfg + QStringLiteral("/theme-overrides/gruvbox/theme.toml")));
  assert(core.pathExists(legCfg + QStringLiteral("/theme-overrides/gruvbox/fonts.toml")));
  assert(core.pathExists(legCfg + QStringLiteral("/shell.toml.legacy-bak")));
  assert(core.pathExists(legCfg + QStringLiteral("/hypr-overrides.lua.legacy-bak")));
  assert(!core.pathExists(legCfg + QStringLiteral("/shell.toml")));
  const QVariantMap migGlobal = core.parseShellToml(core.readFileText(legCfg + QStringLiteral("/global-shell.toml")));
  assert(migGlobal.value(QStringLiteral("ui.scale")).toString() == QStringLiteral("1.15"));
  assert(migGlobal.value(QStringLiteral("launcher.anchor")).toString() == QStringLiteral("top"));
  assert(migGlobal.value(QStringLiteral("font.base-size")).toString() == QStringLiteral("16"));
  assert(!migGlobal.contains(QStringLiteral("effects.enabled")));
  const QVariantMap migHyprG = core.parseHyprGlobal(core.readFileText(legCfg + QStringLiteral("/hypr-global.lua")));
  assert(migHyprG.value(QStringLiteral("animations_enabled")).toBool() == false);
  assert(std::abs(migHyprG.value(QStringLiteral("monitor_scale")).toDouble() - 1.25) < 0.001);
  assert(migHyprG.value(QStringLiteral("gaps_in")).toInt() == 9);
  assert(migHyprG.value(QStringLiteral("rounding")).toInt() == 12);
  const QVariantMap migTheme = core.parseShellToml(core.readFileText(legCfg + QStringLiteral("/theme-overrides/gruvbox/theme.toml")));
  assert(!migTheme.contains(QStringLiteral("font.base-size")));
  assert(migTheme.value(QStringLiteral("effects.enabled")).toString() == QStringLiteral("true"));
  assert(!migTheme.contains(QStringLiteral("hyprland.gaps_in")));
  assert(!migTheme.contains(QStringLiteral("hyprland.rounding")));
  const QVariantMap migFonts = core.parseShellToml(core.readFileText(legCfg + QStringLiteral("/theme-overrides/gruvbox/fonts.toml")));
  assert(migFonts.value(QStringLiteral("roles.heading")).toString() == QStringLiteral("Hack"));
  assert(migFonts.value(QStringLiteral("roles.body")).toString() == QStringLiteral("Hack"));
  // Delete cleanup check
  assert(core.deleteFileIfExists(legCfg + QStringLiteral("/global-shell.toml")));
  assert(!core.pathExists(legCfg + QStringLiteral("/global-shell.toml")));

  // TOML newline escaping security check (prevents TOML injection via multiline values)
  const QVariantMap injMap = {
    {QStringLiteral("font.family"), QStringLiteral("Hack\n[evil]\npwn = true")},
  };
  const QString safeToml = core.renderShellToml(injMap);
  assert(!safeToml.contains(QStringLiteral("\n[evil]")));

  // LauncherModel v2: Pango unclosed '<', structured TSV & JSONL IPC, 0600 socket perms, 10k perf
  {
    LauncherModel ipcModel;
    ipcModel.loadLines({QStringLiteral("1 < 2 and 3 > 2"), QStringLiteral("<span color=\"#fff\">Clean</span>")}, true, false, {});
    assert(ipcModel.count() == 2);
    assert(ipcModel.labelAt(0) == QStringLiteral("1 < 2 and 3 > 2"));
    assert(ipcModel.labelAt(1) == QStringLiteral("Clean"));

    const qint64 us10k = ipcModel.runSynthetic10kBenchmark(QStringLiteral("srv99"));
    assert(us10k >= 0 && us10k < 25000);

    const QString sockPath = root + QStringLiteral("/launcher-test.sock");
    assert(ipcModel.startIpcServer(sockPath));
    struct stat st{};
    assert(::lstat(sockPath.toUtf8().constData(), &st) == 0);
    assert((st.st_mode & 0777) == 0600);

    auto runIpcRoundTrip = [&](const QByteArray& metaJson, const QByteArray& blob, const QString& serverReply) -> QByteArray {
      bool gotReq = false;
      auto conn = QObject::connect(&ipcModel, &LauncherModel::ipcRequestReceived, [&](const QVariantMap&) {
        gotReq = true;
        ipcModel.replyIpc(serverReply);
      });

      int cfd = ::socket(AF_UNIX, SOCK_STREAM, 0);
      assert(cfd >= 0);
      sockaddr_un addr{};
      addr.sun_family = AF_UNIX;
      std::snprintf(addr.sun_path, sizeof(addr.sun_path), "%s", sockPath.toUtf8().constData());
      assert(::connect(cfd, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) == 0);

      uint32_t lens[2] = {static_cast<uint32_t>(metaJson.size()), static_cast<uint32_t>(blob.size())};
      QByteArray frame;
      frame.append(reinterpret_cast<const char*>(lens), sizeof(lens));
      frame.append(metaJson);
      frame.append(blob);
      assert(::send(cfd, frame.constData(), static_cast<size_t>(frame.size()), MSG_NOSIGNAL) == frame.size());

      for (int iter = 0; iter < 50 && !gotReq; ++iter) {
        app.processEvents(QEventLoop::AllEvents, 10);
        if (!gotReq) ::usleep(1000);
      }
      assert(gotReq);

      QByteArray resp;
      char rbuf[512];
      ssize_t rn = ::read(cfd, rbuf, sizeof(rbuf));
      if (rn > 0) resp.append(rbuf, static_cast<qsizetype>(rn));
      ::close(cfd);
      QObject::disconnect(conn);
      return resp;
    };

    const QByteArray tsvResp = runIpcRoundTrip(
        R"({"preset":"profiles","mode":"list","inputFormat":"tsv"})",
        "perf\tPerformance\tMax clock\t\t\t\nbal\tBalanced\tAuto\t\t\tactive\n",
        QStringLiteral("OK\tbal\n"));
    assert(tsvResp == "OK\tbal\n");
    assert(ipcModel.count() == 2);
    assert(ipcModel.rowAt(0).value(QStringLiteral("actionValue")).toString() == QStringLiteral("perf"));
    assert(ipcModel.rowAt(0).value(QStringLiteral("label")).toString() == QStringLiteral("Performance"));
    assert(ipcModel.rowAt(1).value(QStringLiteral("isActive")).toBool() == true);

    const QByteArray jsonlResp = runIpcRoundTrip(
        R"({"preset":"clipboard","mode":"search","inputFormat":"jsonl","binds":"ctrl+c:10"})",
        "{\"id\":\"id42\",\"label\":\"Hello World\",\"subtext\":\"text\",\"active\":true}\n",
        QStringLiteral("ACTION\t10\tid42\n"));
    assert(jsonlResp == "ACTION\t10\tid42\n");
    assert(ipcModel.count() == 1);
    assert(ipcModel.rowAt(0).value(QStringLiteral("actionValue")).toString() == QStringLiteral("id42"));
    assert(ipcModel.rowAt(0).value(QStringLiteral("label")).toString() == QStringLiteral("Hello World"));
  }

  std::printf("hyprvibe-core-tests: ALL ASSERTIONS PASSED\n");
  return 0;
}
