# HyprVibe Quickshell Modular Architecture & Migration Plan

**Status:** Draft & Reviewed Architecture Plan (no code changes applied yet)  
**Scope:** Quickshell Bar, Widgets (`Clock`, `Cpu`, `Memory`, `Backlight`, `PowerProfile`), Panels (`Audio`, `Bluetooth`, `Network`, `Power`), Universal Launcher / dmenu system (`drun`, `clipboard`, `theme`, `profiles`, `power`, `helpers`, `record`, `fonts`), `Styles`, and `Settings` integration.  
**Explicit Exclusions (Frozen As-Is):**
- `Workspaces` (`Frontend/Bar/Widgets/Workspaces.qml`) — keep untouched.
- `MarqueeButton` / `Media` (`Frontend/Ui/MarqueeButton.qml`, `Frontend/Bar/Widgets/Media.qml`) — keep untouched.
- `SDDM` theme (`dotfiles/sddm/`) — kept separate; adjusted later only when SDDM settings are updated.

---

## 1. Core Principle: Single OS Process, Strict Code & Layer Separation

**Modularity is a source-code and QML component boundary — NOT multi-process splitting.**

All Bar surfaces, Bar widgets, Panels, Launchers (`drun`/`dmenu` presets), Settings, Polkit overlay, Backend services, and `SystemCore` / `LauncherModel` C++ singletons MUST continue running inside the **single `quickshell` OS process** launched by `dotfiles/hypr/.config/hypr/config/autostart.lua` (`ShellRoot` in `dotfiles/quickshell/.config/quickshell/shell.qml`, currently **~219 MiB RSS / 224,052 KB** idle).

### Why Running Everything in One `quickshell` Process Keeps Idle RAM Low & Latency Near-Zero

Splitting bar, launcher, and panels into separate `quickshell` OS processes would **multiply** GPU and RAM overhead because every separate QtQuick/Wayland process duplicates non-shareable runtime state:

1. **GPU / Wayland Context Duplication:** Each process opens its own Wayland `wl_display`, Mesa/EGL/OpenGL graphics context, GL shader pipeline cache, Qt Scene Graph (`QSG`) renderer thread, and font glyph atlas / GPU texture cache.
2. **Qt/QML & Jemalloc Runtime Tax:** Each process loads its own copy of Qt6 + QML V4 JS heap + jemalloc arenas (`MALLOC_CONF=narenas:2,dirty_decay_ms:500,muzzy_decay_ms:500`).
3. **Desktop State & C++ Daemon Connections:** Inside one process, `SystemCore`, `ThemeStore`, `Style`, `ShellConfig`, `DesktopEntries`, `PipeWire`, `UPower`, `Bluetooth`, `NetworkManager`, and `Hyprland` IPC connections exist **once** in RAM. Multiple processes duplicate every object graph and DBus/Wayland/PipeWire subscription.
4. **Instant Menu Launch Latency:** Because `LauncherHost` lives inside the warm shell process and listens on `hyprvibe-launcher.sock`, `hyprvibe-dmenu` sends raw UTF-8 + header bytes over a Unix socket and opens overlays immediately (~15.5 ms average benchmark latency in `self_tests/test_quickshell_performance.py`) instead of paying ~150–300 ms cold Qt startup + ~80–150 MB extra RSS per popup.
5. **Lazy Zero-Idle-Cost Views:** Heavy QML view trees (`SettingsWindow.qml`, `LauncherHost` `overlayLoader`, `KeyboardPanel` inside `panelLoader`, `PolkitOverlay`) sit behind `Loader { active: false }` when closed. Having 10 alternate style `.qml` files (list cards, circular radial rings, HUD gauges) on disk costs **0 KB GPU textures and ~0 KB heap** while inactive.

---

## 2. Audit of Current Quickshell Architecture

Total audited footprint in `dotfiles/quickshell/.config/quickshell/`: **22,481 lines** across C++, JS, and QML.

### 2.1 What Is Already Cleanly Separated (Keep & Reuse)

| Layer | Files | Responsibility | Status |
|---|---|---|---|
| **C++ Native Core** | `Launcher/engine/SystemCore.{hpp,cpp}` (`1362` lines), `PulseEngine.cpp` (`348`), `DBusEngine.cpp` (`788`), `Plugin.cpp` (`21`) | POSIX `/proc`+`/sys` CPU/RAM/backlight/battery/MPD reads (zero shell forks), `libpulse` audio control, Qt6 DBus (`PowerProfiles`, `BlueZ Agent1`, `NetworkManager` Wi-Fi band + 802.1X EAP), TOML/Lua codecs, font/theme discovery | **Locked / Optimal** |
| **C++ Universal Menu Model** | `Launcher/engine/LauncherModel.cpp` (`1253` lines), `hyprvibe-dmenu.cpp` (`343` lines) | Single zero-GC UTF-8 arena model, Pango markup stripping, fuzzy/prefix/exact filtering, frecency cache (`launcher-frecency.tsv`), Unix IPC server & CLI client | **Locked / Universal across all 8 menus** |
| **External Menu Callers** | `binds.lua` (`drun`), `clipboard-menu.sh`, `bin/hyprvibe-theme menu`, `power-profiles.sh`, `power-menu.sh`, `helpers-menu.sh`, `screen-record.sh` | Push pure text/metadata items into `hyprvibe-dmenu` with `--preset <name>` and execute action on stdout choice | **Locked (zero script changes needed)** |
| **Backend Config Singletons** | `Backend/Config/ShellConfig.qml` (`160`), `ThemeStore.qml` (`282`), `Border.qml` (`226`), `BorderGeometry.js` (`373`), `Util.qml` (`155`) | `shell.json` + `user-shell.json` merging, live `colors.toml` / `shell.toml` / `global-shell.toml` cascade, `bar-off` state watch | Clean (note `Style.qml` side-effects below) |
| **Backend Domain Services** | `TelemetryService.qml` (`252`), `AudioService.qml` (`235`), `BluetoothService.qml` (`328`), `NetworkService.qml` (`326`), `PowerService.qml` (`133`) | Event-driven PipeWire/BlueZ/NM/UPower/MPD/CPU/RAM/Backlight state + `telemetrySuspended` fullscreen/bar-hidden poll gating | Mostly clean (minor mutations leak in `AudioPanel`) |
| **Pure JS Formatting Models** | `Backend/Models/{Audio,Bar,Bluetooth,Network}Model.js` (`177–254` lines each) | Sorting, icons, tooltips, band labels, layout diffing (`inlineSettingsDelta`) | Clean |
| **Settings Domain** | `Backend/Services/SettingsService.qml` (`1460`) <-> `Frontend/Settings/SettingsWindow.qml` (`809`) + `Sections/` | Deferred load (only instantiated when Settings opens), Global vs Per-Theme TOML/Lua/JSON compiler | ~90% separated |
| **Stateless Bar Telemetry** | `Frontend/Bar/Widgets/{Cpu,Memory,PowerProfile,Backlight,Media,Workspaces}.qml` (`34–133` lines) | Thin bindings on `TelemetryService` (`Workspaces` on `Hyprland`) | Clean (`Workspaces` & `Media`/`MarqueeButton` stay frozen) |

### 2.2 Where Backend & Frontend Are Currently Coupled (The Refactor Targets)

1. **Monolithic Panel Files Mix Controllers + Service Writes + Fixed Card UI (`Frontend/Panels/`):**
   - `AudioPanel.qml` (`771` lines), `BluetoothPanel.qml` (`762`), `NetworkPanel.qml` (`977`), `PowerPanel.qml` (`268`).
   - Inside each file sits ALL of:
     - The Bar trigger icon button (`BarIconButton` / `WidgetButton`, tooltips, scroll wheel bindings),
     - A ~150-line stateful cursor/navigation controller (`focusSection`, `selectedIndex`, `actionFocused`/`wifiActionFocused`, `moveCursor`, `activateCursor`, `clampCursor`, `passwordSsid`/`identityText`, scroll-to-cursor math),
     - Direct PipeWire object writes inside QML (`s.audio.volume = ...`, `s.audio.muted = ...` in `AudioPanel.qml`),
     - Inline hardcoded rectangular `KeyboardPanel` + `ListView` layout.
   - `WidgetRegistry.qml` imports `../Panels` directly and instantiates full panels in **every monitor's bar slot**, duplicating panel controller state per output.

2. **Universal Launcher Model Hardwired to One Rectangular List View (`Launcher/`):**
   - `LauncherHost.qml` (`555` lines) mixes **IPC / DesktopEntries / `LauncherModel` lifecycle** (`loadDesktopEntries`, `launchDesktopEntry`, `openPreset`, `openFontPicker`, `cppModel.onIpcRequestReceived`) with **rectangular view properties** (`viewWidth`, `viewLines`, `viewRowHeight`, `viewBorderWidth`, `viewBorderRadius`) and hardcodes `LauncherView {}` inside `overlayLoader`.
   - `LauncherView.qml` (`714` lines) handles both `LauncherModel` key actions (`handleKey`, `triggerRow`, `prepareOpen`) AND hardcoded `Rectangle` + `ListView` row geometry.
   - `LauncherStyle.qml` (`166` lines) resolves numeric layout tokens (`width`, `lines`, `rowHeight`, `showSearch`), but has **no `style` / view variant resolver** (`"list"` vs `"radial"` / `"circular"` / `"grid"`).

3. **Bar Coordinator Mixed Into Bar Chrome & Operational Side-Effects in `Style.qml`:**
   - `Bar.qml` (`719` lines) combines backend orchestration (`activePopout` mutual-exclusion, `moduleSlots` registration, `findPanelWidget` multi-monitor IPC focus selection, `autohideTimer` / `hasFullscreen` state machine, `applyBarConfig` + `inlineSettingsDelta`) with visual `PanelWindow` + `BorderSurface` + `DataGlitchEffect` + `BarTooltip` chrome.
   - `Clock.qml` (`83` lines) owns a per-monitor `SystemClock` + ISO-week date formatting logic (`isoWeekLiteral`) inside the Bar widget rather than reading a single backend clock source.
   - `Backend/Config/Style.qml` (`627` lines) mixes token calculation with `hyprctlBatchProc`, `dunstReloadProc`, and `windowNoGapsToggle` watches.

4. **`SettingsService` Lazy-Boot Boundary:**
   - `LauncherHost.qml` currently sets `SettingsService.launcherOpen = open` directly (minor coupling that tests watch closely — `Bar.qml` and startup singletons MUST keep zero references to `SettingsService` so boot skips `SettingsService` & font enumeration until Settings opens).

---

## 3. Target Modular Architecture

```
                         SINGLE QUICKSHELL PROCESS (shell.qml)
 ┌───────────────────────────────────────────────────────────────────────────┐
 │ 1. CORE BACKEND (Locked for correctness, IPC, DBus, PipeWire, Perf)       │
 │                                                                           │
 │  C++ Engine (HyprVibeLauncher)                                            │
 │   ├─ SystemCore (POSIX telemetry, libpulse, DBus/rfkill, TOML/Lua codecs) │
 │   └─ LauncherModel (C++ blob model, fuzzy/frecency, Unix socket IPC)      │
 │                                                                           │
 │  Backend/Config/   ShellConfig, ThemeStore, Style (pure tokens), Border   │
 │  Backend/Services/ BarService, LauncherService, TelemetryService (+Clock),│
 │                    AudioService, BluetoothService, NetworkService,        │
 │                    PowerService, HyprSyncService, SettingsService (lazy)  │
 │  Backend/Models/   Pure JS data/cursor models (Audio,Bar,BT,Net,Menu...)  │
 ├───────────────────────────────────────────────────────────────────────────┤
 │ 2. STYLE & VIEW VARIANT RESOLVER (Frontend/Styles/)                       │
 │                                                                           │
 │  LauncherStyle  ─► tokens + viewStyle ("list" | "radial" | ...) -> Component│
 │  PanelStyle     ─► tokens + panelVariant ("card" | "radial" | ...)        │
 │  BarStyle       ─► tokens + barVariant + widgetStyles                     │
 │  ControlsStyle  ─► fill/border state curves                               │
 ├───────────────────────────────────────────────────────────────────────────┤
 │ 3. PLUGGABLE PRESENTATION VIEWS (Frontend/ — Free to Restyle Anytime!)    │
 │                                                                           │
 │  LauncherHost (thin adapter) ─► Loader ─► Launcher/Views/                 │
 │                                            ├─ LauncherListView.qml        │
 │                                            └─ RadialMenuView.qml (future) │
 │  Bar (thin window/chrome)    ─► Triggers ─► PanelHost / Loader ─► Views/  │
 │   (Workspaces & MarqueeButton FROZEN)      ├─ AudioPanel{List,Radial}.qml│
 │                                            ├─ BluetoothPanel{...}.qml     │
 │                                            ├─ NetworkPanel{...}.qml       │
 │                                            └─ BatteryPanel{...}.qml       │
 │  SettingsWindow (lazy Loader) & PolkitOverlay (lazy Loader)               │
 └───────────────────────────────────────────────────────────────────────────┘
```

### 3.1 Exact Layer Responsibilities & Public Contracts

#### A. Universal Menu / Launcher View Contract (`Launcher/Views/`)
All 8+ menu modes (`drun`, `clipboard`, `theme`, `profiles`, `power`, `helpers`, `record`, `fonts`, `compact`) stay backed by `LauncherService` + `LauncherModel` + `hyprvibe-dmenu`. Swapping visual style changes **only** the `Component` loaded inside `LauncherHost`'s `overlayLoader`:

- **Required View Inputs (`property`):**
  - `model`: `LauncherModel` (`count`, `totalCount`, `query`, `rowAt(idx)`, `labelAt(idx)`, `actionAt(idx)`, `formatSelection(row, spec)`)
  - `spec`: resolved immutable preset object from `LauncherStyle.resolve(preset, overrides)` (`presetName`, `styleName`, `prompt`, `headerIcon`, `placeholder`, `showSearch`, `showNumbers`, `showIcons`, `showSubtext`, `showPrompt`, `showFooter`, `allowCustomInput`, `onlyMatch`, `resultFormat`, `uiScale`, typography roles, border/radius/animation/dimensions)
  - `palette`: `LauncherStyle.palette`
- **Required View Signals (`signal`):**
  - `accepted(string actionValue, string label, int rowIndex)`
  - `cancelled()`
  - `clearRequested()`
  - `viewReadyForBench()`
- **Required View Methods:**
  - `focusDefault(): void`
  - `prepareOpen(animate: bool): void`
- **Automatic Safety Fallback Rule:** Presets needing search over dynamic long lists (`drun`, `clipboard`, `fonts`, `compact`) default to `"list"`, while low-item/selection presets (`power`, `profiles`, `record`, `theme`, `helpers`) can cleanly activate `"radial"` / `"circular"` from per-theme `shell.toml` (`[launcher.power] style = "radial"`, `[launcher] style = "..."`, or `--style` override). Even if `radial` is requested globally, if `spec.showSearch && model.count > maxWedges`, the resolver can either filter cleanly via search ring or gracefully fall back to `list`.

#### B. Bar Coordinator & Thin Bar Widgets (`Frontend/Bar/`)
- **`Backend/Services/BarService.qml`** owns:
  - Screen slot registration (`moduleSlots`, `clickTargets`), multi-monitor focused IPC resolution (`findPanelWidget`, `summonBarWidget`, `hideBarWidget`, `toggleBarWidget`, `isBarWidgetOpen`, `debugBarGeometry`),
  - Single-active-popup coordinator (`activePopout`, `requestPopout`, `releasePopout`),
  - Autohide/edge-hover/fullscreen timers & state machine (`barRevealed`, `autohide`, `hasFullscreen`),
  - `ShellConfig` layout & `inlineSettingsDelta` sync.
- **`Frontend/Bar/Bar.qml`** keeps its path/properties for backwards compatibility, delegates orchestration to `BarService`, and focuses on `Variants { model: Quickshell.screens }` -> `PanelWindow` chrome (`BorderSurface`, `ComboGlitchEffect`, `BarTooltip`, `BarModuleList`).
- **Telemetry Widgets** (`Cpu`, `Memory`, `PowerProfile`, `Backlight`, `Clock`) remain tiny presentation views (<85 lines). `Clock`'s `SystemClock` and `formatted()` helper move to `Backend` (`TelemetryService` / `ClockService`) so multi-monitor clocks share one tick + formatting rule. **`Workspaces.qml` and `Media.qml`/`MarqueeButton.qml` are NOT modified.**

#### C. Panels Architecture (`Service` + `Controller` + `Trigger` + `View`)
Each bar panel (`Power`, `Audio`, `Bluetooth`, `Network`) splits cleanly without changing external IPC paths:

1. **Service Mutation Completeness (`Backend/Services/`):**
   - Move remaining direct PipeWire object writes (`setStreamVolume(stream, vol)`, `toggleStreamMute(stream)`) from `AudioPanel.qml` into `AudioService.qml`.
2. **State/Cursor Controller (`Backend/Controllers/` or pure JS state models in `Backend/Models/`):**
   - Extract `focusSection`, `selectedIndex`, `cursorActive`, `filterQuery`, password/PIN prompt state, `moveCursor`, `activateCursor`, `clampCursor` out of `AudioPanel.qml`, `BluetoothPanel.qml`, and `NetworkPanel.qml` into lightweight reusable controller objects (`AudioController`, `BluetoothController`, `NetworkController`).
   - Result: UI views contain **zero navigation math or PipeWire/BlueZ/NM business branching** — a circular/radial Audio mixer or Wi-Fi ring binds to the exact same `controller.*` + `Service.*` properties and actions as the rectangular list card!
3. **Facade + Trigger + Lazy View (`Frontend/Panels/` + `Frontend/Panels/Views/`):**
   - Keep `Frontend/Panels/{AudioPanel,BluetoothPanel,NetworkPanel,PowerPanel}.qml` at their current paths as compact hosts (~60–110 lines each):
     - Renders the Bar `BarIconButton`/`WidgetButton` trigger (plus `WidgetStyle` resolver when alternate bar widgets are added),
     - Exposes `PanelShell` (`opened`, `open()`, `close()`, `toggle()`),
     - Loads the active popup `Views/<Panel><Style>View.qml` inside `Loader { id: panelLoader; active: root.panelLoadedActive }` resolved from `PanelStyle.panelViewComponent(panelId, styleName)`.

#### D. Style Variant Selection in `ThemeStore` & Settings (`Frontend/Styles/` + `Settings`)
- Add style token resolution keys in `ThemeStore` / `LauncherStyle` / `PanelStyle` / `BarStyle`:
  - `launcher.<preset>.style` / `launcher.style` (default `"list"`)
  - `panels.<name>.style` / `panels.style` (default `"card"`)
  - `bar.style` (default `"default"`)
- Per-theme `themes/<name>/defaults.toml` and `~/.config/hyprvibe/theme-overrides/<name>/theme.toml` work seamlessly with existing `hyprvibe-theme` and `SettingsService` because `SettingsService` already persists arbitrary per-theme `[launcher.*]` / `[panels.*]` / `[effects]` TOML keys cleanly!

---

## 4. Plan Review & Risk Analysis (Self-Audit Against Existing Repo & Tests)

Inspecting `self_tests/` uncovered **five critical invariants** that a naive rewrite would break. This plan explicitly preserves all of them:

| # | Risk / Trap Found in Audit | Mitigation Built Into Plan |
|---|---|---|
| 1 | **Static Path & Symbol Assertions in `self_tests/`:** `test_e2e_and_qml.py` verifies stowed symlinks for exact files (`Launcher/LauncherHost.qml`, `Frontend/Panels/AudioPanel.qml`, `Frontend/Bar/Bar.qml`, `Frontend/Bar/WidgetRegistry.qml`, etc.). `test_font_roles_and_launcher_picker.py` and `test_perf_and_crt_removal.py` grep specific symbols/blocks (`Loader { ... panelLoader`, `Loader { ... overlayLoader`, `image cache: false`, `PanelSectionHeader`, `KeyboardPanel`, `monoFontFamily: BarStyle.monoFontFamily`). | **Keep facade filenames fixed** (`LauncherHost.qml`, `AudioPanel.qml`, `Bar.qml`, etc.). Keep `overlayLoader` & `panelLoader` lazy `Loader`s intact inside those hosts. When moving template markup (like `PanelSectionHeader` or `Image { cache: false }`) into `Launcher/Views/LauncherListView.qml` or `Frontend/Panels/Views/*View.qml`, update the corresponding static path test in that exact same phase — **zero relaxed assertions**, test assertions simply point to the real view file. |
| 2 | **Lazy `SettingsService` Boot Guard (`test_quickshell_performance.py:172`):** Startup fails tests if `Bar`, `Style`, `ThemeStore`, `ShellConfig`, `TelemetryService`, `AudioService`, `BluetoothService`, or `NetworkService` import/touch `SettingsService` (which triggers `~/.config/hyprvibe` setup & font readiness). | New `BarService`, `HyprSyncService`, `ClockService`, and `LauncherService` **MUST NOT** import or read `SettingsService`. Keep `shell.qml` as the sole signal bridge between `SettingsService` and `LauncherHost` (remove even `LauncherHost.qml`'s direct `SettingsService.launcherOpen` reference by bridging both directions in `shell.qml` -> even cleaner!). |
| 3 | **Frozen IPC Endpoints (`test_launcher_integration.py`, `test_quickshell_performance.py`):** External bindings and tests depend on exact `IpcHandler` targets (`hyprvibe.bar`, `hyprvibe.audio`, `hyprvibe.bluetooth`, `hyprvibe.network`, `hyprvibe.power`, `hyprvibe.powerprofile`, `hyprvibe.clock`, `hyprvibe.settings`, `hyprvibe.polkit`, `shell`, `launcher`) and exact `hyprvibe-dmenu` socket replies (`OK\t...`, `CANCEL\n`, `CLEAR\n`, `OK\tBENCH_ACK\t...`). | Freeze every `IpcHandler` method signature in `shell.qml` & `LauncherHost.qml` and every socket packet format in `LauncherModel.cpp` / `hyprvibe-dmenu.cpp` across all phases. |
| 4 | **Memory & 120Hz Perf Guardrails for Future Circular Views:** Circular HUD / `Canvas` menus risk QImage churn (`ArcReactorGauge` earlier switched from `Canvas` -> `QtQuick.Shapes` `CurveRenderer`) or 120Hz idle repaints. Also `QML_DISABLE_DISK_CACHE` / `qmllint` rules must stay clean. | Rule for all new style views (`RadialMenuView.qml`, etc.): load lazily inside `Loader`, render static arcs/ticks using `QtQuick.Shapes` (`Shape.CurveRenderer`) or single-draw `layer.enabled: true`, gate animations strictly on `open && visible && !GlitchBus.suspended`, call `Qt.callLater(gc)` on close. |
| 5 | **Hyprland Layer-Shell Focus Priming:** `KeyboardPanel.qml` uses an `Exclusive` -> `OnDemand` focus prime trick so keyboard-summoned panels steal focus cleanly without trapping multi-monitor pointer clicks, and `LauncherHost` uses `WlrKeyboardFocus.Exclusive` + per-screen `Variants` dismiss catchers. | Keep Wayland `PanelWindow` / `KeyboardPanel` shell management in the overlay host layer (`LauncherHost` / `KeyboardPanel`), NOT inside swappable inner view files. Custom circular/card styles render **inside** that proven Wayland focus wrapper cleanly. |

---

## 5. Safe Phased Execution Roadmap

Each phase is small, independently shippable, and gated by `bash self_tests/run_all.sh` (`PASS=20 FAIL=0 SKIP=0` + live RSS/latency sanity check) before moving to the next phase.

### Phase 0: Baseline & Guardrails (Pre-Edit Verification)
- Confirm baseline `bash self_tests/run_all.sh` (`PASS=20 FAIL=0 SKIP=0`) and record live `quickshell` RSS + launcher latency benchmark (`test_quickshell_performance.py`).
- No behavior changes.

### Phase 1: Modularize Launcher Views (`Launcher/` + `LauncherStyle`) *(Highest Immediate ROI for Radial Menus)*
1. Extract pure backend logic (`LauncherModel` socket setup, `loadDesktopEntries`, `launchDesktopEntry`, `openPreset`, `openFontPicker` item builder, `closeAndFree` cleanup) cleanly from rectangular `view*` presentation bags; rename `SettingsService <-> LauncherHost` connection cleanly through `shell.qml`.
2. Promote the **View Contract** in `Launcher/Views/LauncherListView.qml` (migrating existing `LauncherView.qml` UI; `LauncherView.qml` can either become a thin alias to `LauncherListView` or tests updated cleanly to `Launcher/Views/LauncherListView.qml` while keeping `LauncherView.qml` symlink-safe).
3. Add `styleName` + `resolveViewComponent(preset, styleName)` to `Frontend/Styles/LauncherStyle.qml` (`launcher.<preset>.style` -> `launcher.style` -> `"list"`).
4. Update `LauncherHost.qml` `overlayLoader` to load `LauncherStyle.resolveViewComponent(...)` dynamically via one unified contract (`model`, `spec`, `palette`, `accepted`, `cancelled`, `clearRequested`, `viewReadyForBench`).
5. **Gate:** `run_all.sh` (`20/20`), `hyprvibe-dmenu` live test across `drun`, `power`, `profiles`, `record`, `clipboard`, `theme`, `helpers`, and Settings Font Picker.

### Phase 2: Modularize Bar Coordination & Clean `Style.qml` (`Backend/` + `Frontend/Bar/`)
1. Extract non-visual Bar orchestration (`activePopout`, `moduleSlots`, `findPanelWidget`/`summonBarWidget`, autohide/edge-hover/fullscreen logic, `debugBarGeometry`, config diffing) out of `Frontend/Bar/Bar.qml` into `Backend/Services/BarService.qml`. Keep `Bar.qml` focused strictly on `PanelWindow` chrome & region layout.
2. Move `Style.qml`'s side-effect processes (`hyprctlBatchProc`, `dunstReloadProc`, `windowNoGapsToggle`) into a dedicated backend helper (`Backend/Services/HyprSyncService.qml` invoked/initialized cleanly), leaving `Style.qml` pure reactive tokens.
3. Move `Clock.qml`'s `SystemClock` + ISO-week formatter into shared backend telemetry (`ClockService` or `TelemetryService`), keeping `Clock.qml` thin like `Cpu.qml`/`Memory.qml`/`Backlight.qml`/`PowerProfile.qml`.
4. Leave `Workspaces.qml` and `Media.qml` / `MarqueeButton.qml` **100% untouched**.
5. **Gate:** `run_all.sh` (`20/20`), live bar multi-monitor geometry (`shell debugBarGeometry`), autohide, transparency toggle, fullscreen telemetry suspend check.

### Phase 3: Decouple Panels One-by-One (`Power` -> `Audio` -> `Bluetooth` -> `Network`)
Proceed sequentially — **one panel per commit & test run**:
1. **`PowerPanel` (simplest proof-of-concept):** Split `Frontend/Panels/PowerPanel.qml` (~90 lines trigger + `PanelShell` + lazy `panelLoader`) from `Frontend/Panels/Views/PowerPanelCardView.qml` styled via `PanelStyle`.
2. **`AudioPanel`:** Move direct `s.audio.volume` / `s.audio.muted` writes into `AudioService.qml`; extract cursor/section state into `AudioController` (`Backend/Controllers/` or pure JS/QML helper); render UI in `Frontend/Panels/Views/AudioPanelCardView.qml` loaded lazily by `AudioPanel.qml`.
3. **`BluetoothPanel`:** Extract cursor/pair-prompt/section helpers into `BluetoothController`; extract card UI into `Frontend/Panels/Views/BluetoothPanelCardView.qml`.
4. **`NetworkPanel`:** Extract filter/band/EAP-prompt/cursor logic into `NetworkController`; extract card UI into `Frontend/Panels/Views/NetworkPanelCardView.qml`.
5. **Style Variant Resolution in `PanelStyle`:** Wire `panels.<id>.style` / `panels.style` component resolution in `Frontend/Styles/PanelStyle.qml`.
6. **Gate:** Full `run_all.sh` (`20/20`) + live `hyprvibe.{power,audio,bluetooth,network} toggle` + memory leak check (open/close cycles return RSS cleanly after `Qt.callLater(gc)`).

### Phase 4: Style Registry & Settings Integration
1. Add clean registry metadata in `Frontend/Styles/` mapping named menu/panel styles (e.g., `"list"`, `"card"`, later `"radial"`) so themes (`themes/<name>/defaults.toml`) and user overrides (`theme-overrides/<name>/theme.toml`) can pick styles per component globally or per-theme.
2. Add optional dropdown/selector rows in `Frontend/Settings/Sections/` (`ThemeSurfacesSection.qml` or `GlobalLauncherSection.qml`) backed by existing `SettingsService` TOML persistence.
3. **Gate:** `run_all.sh` (`20/20`), sandbox E2E Settings tests, live RAM benchmark (`<= ~250 MB` idle RSS target).

### Phase 5 (Ready to Build Safely Next): Circular / Iron-Man HUD Style Views
With Phases 1–4 complete, adding a new style requires **zero touches to C++, Bash scripts, DBus, PipeWire, or cursor controllers**:
- Drop `Launcher/Views/RadialMenuView.qml` implementing the Menu View Contract (using `QtQuick.Shapes` `PathAngleArc` + `Shape.CurveRenderer`, pointer wedge hit-testing, keyboard `Up`/`Down`/number shortcuts, open/close animation gated on `open && visible`).
- Enable via `[launcher.power] style = "radial"`, `[launcher.profiles] style = "radial"`, `[launcher.record] style = "radial"` in `themes/iron-man/defaults.toml` (or per-theme Settings override — selectable by other themes too!).
- Drop alternate panel views (`AudioPanelRadialView.qml`, etc.) under `Frontend/Panels/Views/` in the exact same decoupled pattern.
