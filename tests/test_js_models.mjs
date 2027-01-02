import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const REPO = path.resolve(path.dirname(new URL(import.meta.url).pathname), "..");
const QS = path.join(REPO, "dotfiles/quickshell/.config/quickshell");
const MODELS = path.join(QS, "Backend/Models");

function loadQmlJs(filePath) {
  const src = fs.readFileSync(filePath, "utf8").replace(/^\.(pragma|import)\s+.*\n/gm, "");
  const sandbox = { module: { exports: {} }, exports: {}, Math, Number, String, Array, Object, RegExp, JSON, isNaN, isFinite, parseInt, parseFloat };
  vm.createContext(sandbox);
  vm.runInContext(src, sandbox, { filename: filePath });
  return Object.keys(sandbox.module.exports).length ? sandbox.module.exports : sandbox;
}

test("BarModel: normalization, tray pin, inline delta, slot pick, workspace window", () => {
  const Bar = require(path.join(MODELS, "BarModel.js"));
  assert.equal(Bar.normalizePosition("bottom"), "bottom");
  assert.equal(Bar.normalizePosition("invalid"), "top");
  const pinned = Bar.pinTrayToInner([{ id: "hyprvibe.audio" }, { id: "hyprvibe.tray" }], "right");
  assert.equal(pinned[0].id, "hyprvibe.tray");
  assert.equal(
    Bar.inlineSettingsDelta(
      { left: [{ id: "a", x: 1 }], center: [], right: [] },
      { left: [{ id: "a", x: 2 }], center: [], right: [] }
    ).length,
    1
  );
  assert.equal(
    Bar.inlineSettingsDelta(
      { left: [{ id: "a" }], center: [], right: [] },
      { left: [{ id: "b" }], center: [], right: [] }
    ),
    null
  );
  assert.equal(
    Bar.pickPanelSlot(
      [
        { slot: "m1", screenName: "DP-1", opened: false },
        { slot: "m2", screenName: "DP-2", opened: false },
      ],
      "DP-2"
    ),
    "m2"
  );

  let w = Bar.computeWorkspaceWindow([1, 2, 3, 4, 5], 5, 1, 5);
  assert.deepEqual(w, { visible: [1, 2, 3, 4, 5], startId: 1 });
  w = Bar.computeWorkspaceWindow([1, 2, 3, 4, 5, 6], 6, w.startId, 5);
  assert.deepEqual(w, { visible: [2, 3, 4, 5, 6], startId: 2 });
  w = Bar.computeWorkspaceWindow([1, 2, 3, 4, 5, 6, 7], 7, w.startId, 5);
  assert.deepEqual(w, { visible: [3, 4, 5, 6, 7], startId: 3 });
  for (const fid of [6, 5, 4, 3]) {
    w = Bar.computeWorkspaceWindow([1, 2, 3, 4, 5, 6, 7], fid, w.startId, 5);
    assert.deepEqual(w, { visible: [3, 4, 5, 6, 7], startId: 3 });
  }
  w = Bar.computeWorkspaceWindow([1, 2, 3, 4, 5, 6, 7], 2, w.startId, 5);
  assert.deepEqual(w, { visible: [2, 3, 4, 5, 6], startId: 2 });
  for (const fid of [3, 4, 5, 6]) {
    w = Bar.computeWorkspaceWindow([1, 2, 3, 4, 5, 6, 7], fid, w.startId, 5);
    assert.deepEqual(w, { visible: [2, 3, 4, 5, 6], startId: 2 });
  }
  w = Bar.computeWorkspaceWindow([1, 2, 3, 4, 5, 6, 7], 7, w.startId, 5);
  assert.deepEqual(w, { visible: [3, 4, 5, 6, 7], startId: 3 });
  w = Bar.computeWorkspaceWindow([1, 2, 4, 6, 8, 10], 8, 2, 5);
  assert.deepEqual(w, { visible: [2, 4, 6, 8, 10], startId: 2 });
  w = Bar.computeWorkspaceWindow([1, 2, 4, 6, 8, 10], 1, 2, 5);
  assert.deepEqual(w, { visible: [1, 2, 4, 6, 8], startId: 1 });
  w = Bar.computeWorkspaceWindow(Array.from({ length: 21 }, (_, i) => i + 1), 21, 1, 5);
  assert.deepEqual(w, { visible: [17, 18, 19, 20, 21], startId: 17 });
});

test("AudioModel: labels, streams, headphones, primitive snapshots", () => {
  const Audio = require(path.join(MODELS, "AudioModel.js"));
  assert.equal(Audio.friendlyDeviceLabel("sof-soundwire Speaker Output"), "Speaker");
  assert.equal(Audio.isPlaybackStream({ isStream: true, isSink: true }), true);
  assert.equal(Audio.isPlaybackStream({ isStream: false, isSink: true }), false);
  assert.equal(
    Audio.isHeadphones({
      ready: true,
      name: "bluez_output.WH1000",
      properties: { "device.icon-name": "audio-headphones" },
    }),
    true
  );

  // B-04: listSnapshot / streamListSnapshot must emit plain primitive rows (no raw PwNode refs)
  const sinkNode = {
    id: 42,
    isSink: true,
    ready: true,
    name: "bluez_output.WH1000",
    description: "WH-1000XM5",
    properties: { "device.icon-name": "audio-headphones" },
    audio: { volume: 0.65, muted: false },
  };
  const snaps = Audio.listSnapshot([sinkNode, null], 42);
  assert.equal(snaps.length, 1);
  assert.deepEqual(snaps[0], {
    id: 42,
    name: "bluez_output.WH1000",
    label: "WH-1000XM5",
    glyph: "󰋋",
    volume: 0.65,
    muted: false,
    isHeadphones: true,
    isDefault: true,
  });
  assert.equal("audio" in snaps[0], false);
  assert.equal("properties" in snaps[0], false);
  sinkNode.audio.volume = 0.1;
  sinkNode.audio.muted = true;
  assert.equal(snaps[0].volume, 0.65);
  assert.equal(snaps[0].muted, false);
  assert.deepEqual(Audio.listSnapshot([]), []);

  const srcNode = {
    id: 7,
    isSink: false,
    ready: true,
    name: "alsa_input.mic",
    description: "Built-in Audio Microphone Input",
    properties: {},
    audio: { volume: 0.8, muted: true },
  };
  const srcSnaps = Audio.listSnapshot([srcNode], 99);
  assert.equal(srcSnaps[0].glyph, "󰍬");
  assert.equal(srcSnaps[0].isDefault, false);
  assert.equal(srcSnaps[0].isHeadphones, false);
  assert.equal(srcSnaps[0].muted, true);

  const streamNode = {
    id: 101,
    isStream: true,
    isSink: true,
    ready: true,
    name: "audio-src",
    properties: { "application.name": "audio-src" },
    audio: { volume: 0.5, muted: false },
  };
  const players = [{ identity: "spotify", isPlaying: true, canPlay: true }];
  const streamSnaps = Audio.streamListSnapshot([streamNode], players);
  assert.equal(streamSnaps.length, 1);
  assert.deepEqual(streamSnaps[0], {
    id: 101,
    name: "audio-src",
    label: "Spotify",
    rawLabel: "audio-src",
    volume: 0.5,
    muted: false,
  });
  assert.equal("audio" in streamSnaps[0], false);
  assert.equal("properties" in streamSnaps[0], false);
});

test("BluetoothModel: human names and section partitioning", () => {
  const Bt = require(path.join(MODELS, "BluetoothModel.js"));
  assert.equal(Bt.hasHumanName({ name: "00:11:22:33:44:55" }), false);
  assert.equal(Bt.hasHumanName({ name: "Sony XM5" }), true);
  const lists = Bt.deviceLists([
    { name: "Keyboard", connected: false, paired: true },
    { name: "Headphones", connected: true, paired: true },
    { name: "00:11:22:33:44:55", connected: false, paired: false },
    { name: "New Buds", connected: false, paired: false },
  ]);
  assert.equal(lists.connected.length, 1);
  assert.equal(lists.known.length, 1);
  assert.equal(lists.discovered.length, 1);
});

test("NetworkModel: band title and wifi sorting", () => {
  const Net = require(path.join(MODELS, "NetworkModel.js"));
  assert.equal(Net.bandSectionTitle("auto", "5"), "WI-FI BAND: 5GHZ");
  assert.equal(Net.bandSectionTitle("5", "5"), "WI-FI BAND");
  const sorted = Net.sortWifiRows([
    { ssid: "Weak", known: false, connected: false, signal: 30 },
    { ssid: "Saved", known: true, connected: false, signal: 40 },
    { ssid: "Live", known: true, connected: true, signal: 20 },
  ]);
  assert.deepEqual(
    sorted.map((r) => r.ssid),
    ["Live", "Saved", "Weak"]
  );
  // Same icon bucket RSSI jitter must not trigger delegate churn
  assert.equal(
    Net.wifiRowsVisuallyEqual(
      [{ ssid: "Home", known: true, connected: false, security: 2, signal: 72 }],
      [{ ssid: "Home", known: true, connected: false, security: 2, signal: 75 }]
    ),
    true
  );
  // Icon bucket change, reorder, add/remove, or connected/known flip must update
  assert.equal(
    Net.wifiRowsVisuallyEqual(
      [{ ssid: "Home", known: true, connected: false, security: 2, signal: 60 }],
      [{ ssid: "Home", known: true, connected: false, security: 2, signal: 80 }]
    ),
    false
  );
  assert.equal(
    Net.wifiRowsVisuallyEqual(
      [{ ssid: "A", known: false, connected: false, security: 2, signal: 50 }, { ssid: "B", known: false, connected: false, security: 2, signal: 50 }],
      [{ ssid: "B", known: false, connected: false, security: 2, signal: 50 }, { ssid: "A", known: false, connected: false, security: 2, signal: 50 }]
    ),
    false
  );
  assert.equal(
    Net.wifiRowsVisuallyEqual(
      [{ ssid: "A", known: false, connected: false, security: 2, signal: 50 }],
      [{ ssid: "A", known: false, connected: false, security: 2, signal: 50 }, { ssid: "B", known: false, connected: false, security: 2, signal: 40 }]
    ),
    false
  );
  assert.equal(
    Net.wifiRowsVisuallyEqual(
      [{ ssid: "A", known: false, connected: false, security: 2, signal: 50 }],
      [{ ssid: "A", known: true, connected: false, security: 2, signal: 50 }]
    ),
    false
  );
  assert.equal(
    Net.wifiRowsVisuallyEqual(
      [{ ssid: "A", known: true, connected: false, security: 2, signal: 50 }],
      [{ ssid: "A", known: true, connected: true, security: 2, signal: 50 }]
    ),
    false
  );
});

test("PolkitModel: label formatting, PAM detection, lid state, submit guard", () => {
  const candidates = [
    path.join(MODELS, "PolkitModel.js"),
    path.join(QS, "Frontend/Polkit/PolkitModel.js"),
  ];
  const modelPath = candidates.find((p) => fs.existsSync(p));
  assert.ok(modelPath, "PolkitModel.js must exist");
  const m = require(modelPath);
  assert.equal(
    m.authorizationLabel("Authentication is needed to run `/usr/bin/gparted` as the super user"),
    "Authorize running '/usr/bin/gparted'"
  );
  assert.equal(
    m.authorizationLabel("Authentication is required to reboot"),
    "Authentication is required to reboot"
  );
  assert.equal(m.promptLooksFingerprint("Place your finger on the sensor"), true);
  assert.equal(m.promptLooksFingerprint("Swipe your right index"), true);
  assert.equal(m.promptLooksFingerprint("Password:"), false);
  assert.equal(m.fingerprintConfiguredFromPamConfig("# auth sufficient pam_fprintd.so\nauth required pam_unix.so\n"), false);
  assert.equal(m.fingerprintConfiguredFromPamConfig("auth [success=1] pam_exec.so\nauth sufficient pam_fprintd.so\n"), true);
  assert.equal(m.lidClosedFromState("state:      closed\n"), true);
  assert.equal(m.lidClosedFromState("state:      open\n"), false);
  assert.equal(m.lidClosedFromState(""), false);
  assert.equal(m.identityDisplayName({ displayName: "testuser", name: "testuser" }), "testuser");
  assert.equal(m.identityDisplayName({ name: "root" }), "root");
  assert.equal(m.identityDisplayName(null), "");
  assert.equal(m.canSubmitResponse({ isResponseRequired: true, isCompleted: false }, false), true);
  assert.equal(m.canSubmitResponse({ isResponseRequired: true, isCompleted: false }, true), false);
  assert.equal(m.canSubmitResponse({ isResponseRequired: false, isCompleted: false }, false), false);
  assert.equal(m.canSubmitResponse({ isResponseRequired: true, isCompleted: true }, false), false);
  assert.equal(m.canSubmitResponse(null, false), false);
  assert.equal(
    m.formatSupplementaryMessage("(10 minutes left to unlock)"),
    "Account temporarily locked (PAM faillock) — (10 minutes left to unlock)"
  );
  assert.equal(m.formatSupplementaryMessage("Wrong password"), "Wrong password");
});

test("BatteryAlertModel: event-driven UPower threshold state machine", () => {
  const Bat = require(path.join(MODELS, "BatteryAlertModel.js"));

  // Retired legacy models stay consolidated while BatteryAlertModel lives in Backend/Models
  assert.equal(fs.existsSync(path.join(MODELS, "ClockModel.js")), false);
  assert.equal(fs.existsSync(path.join(MODELS, "PowerModel.js")), false);

  // 1. Desktop (present=false) resets both flags without alerting
  assert.deepEqual(Bat.evaluateBatteryAlert(false, true, 10, true, true), {
    lowSent: false,
    critSent: false,
    alert: null,
  });

  // 2. AC / charging (discharging=false) resets both flags without alerting
  assert.deepEqual(Bat.evaluateBatteryAlert(true, false, 12, true, true), {
    lowSent: false,
    critSent: false,
    alert: null,
  });

  // 3. Invalid / negative / NaN percent preserves existing flags without spurious alerts
  for (const bad of [-1, -50, Number.NaN, null, undefined, ""]) {
    assert.deepEqual(Bat.evaluateBatteryAlert(true, true, bad, true, false), {
      lowSent: true,
      critSent: false,
      alert: null,
    });
  }

  // 4. 31% -> 30% low alert fires once with exact Dunst flags, icon, and sound
  let st = Bat.evaluateBatteryAlert(true, true, 31, false, false);
  assert.deepEqual(st, { lowSent: false, critSent: false, alert: null });

  st = Bat.evaluateBatteryAlert(true, true, 30, st.lowSent, st.critSent);
  assert.equal(st.lowSent, true);
  assert.equal(st.critSent, false);
  assert.ok(st.alert);
  assert.equal(st.alert.level, "low");
  assert.equal(st.alert.urgency, "normal");
  assert.equal(st.alert.playSound, true);
  assert.equal(st.alert.syncHint, "string:x-canonical-private-synchronous:battery");
  assert.ok(st.alert.summary.includes("\uf243"));
  assert.ok(st.alert.summary.includes("30%"));
  assert.deepEqual(st.alert.notifyArgv.slice(0, 5), [
    "notify-send",
    "-u",
    "normal",
    "-h",
    "string:x-canonical-private-synchronous:battery",
  ]);
  assert.equal(st.alert.notifyArgv.includes("-t"), false);

  // 5. No spam while discharging 29..16%
  for (let pct = 29; pct >= 16; pct--) {
    st = Bat.evaluateBatteryAlert(true, true, pct, st.lowSent, st.critSent);
    assert.equal(st.alert, null, `unexpected alert at ${pct}%`);
    assert.equal(st.lowSent, true);
    assert.equal(st.critSent, false);
  }

  // 6. 15% critical alert fires with -u critical -t 0
  st = Bat.evaluateBatteryAlert(true, true, 15, st.lowSent, st.critSent);
  assert.equal(st.lowSent, true);
  assert.equal(st.critSent, true);
  assert.ok(st.alert);
  assert.equal(st.alert.level, "critical");
  assert.equal(st.alert.urgency, "critical");
  assert.equal(st.alert.timeoutMs, 0);
  assert.equal(st.alert.playSound, true);
  assert.ok(st.alert.summary.includes("\uf468"));
  assert.ok(st.alert.summary.includes("15%"));
  assert.deepEqual(st.alert.notifyArgv.slice(0, 7), [
    "notify-send",
    "-u",
    "critical",
    "-t",
    "0",
    "-h",
    "string:x-canonical-private-synchronous:battery",
  ]);

  // 7. No spam while discharging 14..0%
  for (let pct = 14; pct >= 0; pct--) {
    st = Bat.evaluateBatteryAlert(true, true, pct, st.lowSent, st.critSent);
    assert.equal(st.alert, null, `unexpected critical spam at ${pct}%`);
    assert.equal(st.lowSent, true);
    assert.equal(st.critSent, true);
  }

  // 8. Recovery >15% while still discharging re-arms critical without spamming low
  const recMid = Bat.evaluateBatteryAlert(true, true, 20, true, true);
  assert.deepEqual(recMid, { lowSent: true, critSent: false, alert: null });
  const dipCritAgain = Bat.evaluateBatteryAlert(true, true, 15, recMid.lowSent, recMid.critSent);
  assert.equal(dipCritAgain.alert.level, "critical");

  // 9. Recovery >30% resets both flags so dipping back to 30% re-arms low
  const recHigh = Bat.evaluateBatteryAlert(true, true, 31, true, true);
  assert.deepEqual(recHigh, { lowSent: false, critSent: false, alert: null });
  const dipLowAgain = Bat.evaluateBatteryAlert(true, true, 30, recHigh.lowSent, recHigh.critSent);
  assert.equal(dipLowAgain.alert.level, "low");

  // 10. Charging reset & re-arm
  const acReset = Bat.evaluateBatteryAlert(true, false, 10, true, true);
  assert.deepEqual(acReset, { lowSent: false, critSent: false, alert: null });
  const reUnplugLow = Bat.evaluateBatteryAlert(true, true, 25, acReset.lowSent, acReset.critSent);
  assert.equal(reUnplugLow.alert.level, "low");

  // 11. Direct boot <=15% emits critical immediately and suppresses low spam on jitter >15%
  const bootCrit = Bat.evaluateBatteryAlert(true, true, 12, false, false);
  assert.equal(bootCrit.lowSent, true);
  assert.equal(bootCrit.critSent, true);
  assert.equal(bootCrit.alert.level, "critical");
  const jitterUp = Bat.evaluateBatteryAlert(true, true, 17, bootCrit.lowSent, bootCrit.critSent);
  assert.deepEqual(jitterUp, { lowSent: true, critSent: false, alert: null });
});

test("BorderGeometry and Border.none() frozen-spec compatibility", () => {
  const bg = loadQmlJs(path.join(QS, "Backend/Config/BorderGeometry.js"));
  assert.equal(typeof bg.canonicalColor, "function");
  assert.equal(typeof bg.clamp, "function");
  assert.equal(bg.clamp(15, 0, 10), 10);
  assert.equal(bg.canonicalColor("#abc", 1), "#aabbcc");

  // Verify Border.qml's deeply frozen _noneSpec shape is immutable and never mutated by BorderGeometry
  const borderQmlSrc = fs.readFileSync(path.join(QS, "Backend/Config/Border.qml"), "utf8");
  const noneExprMatch = borderQmlSrc.match(/readonly property var _noneSpec:\s*(Object\.freeze\(\{[\s\S]*?\n\s*\}\))/);
  assert.ok(noneExprMatch, "Border.qml must declare frozen _noneSpec singleton");
  const noneSpec = vm.runInThisContext(`(${noneExprMatch[1]})`);
  assert.equal(Object.isFrozen(noneSpec), true);
  assert.equal(Object.isFrozen(noneSpec.widths), true);
  assert.equal(Object.isFrozen(noneSpec.gradient), true);
  assert.equal(Object.isFrozen(noneSpec.gradient.colors), true);
  assert.throws(() => {
    "use strict";
    noneSpec.color = "#ffffff";
  }, TypeError);
  assert.throws(() => {
    "use strict";
    noneSpec.widths.top = 2;
  }, TypeError);
  assert.throws(() => {
    "use strict";
    noneSpec.gradient.colors.push("#fff");
  }, TypeError);
  assert.equal(bg.needsOverlay(noneSpec), false);
  assert.equal(bg.canUseNative(noneSpec), false);
  assert.equal(bg.maxWidth(noneSpec.widths), 0);
  assert.equal(bg.ringPath(100, 40, 8, noneSpec.widths), "");
});

test("ScreensaverModel: O(1) reverse-BFS, maxLength=80 growth/tail-clear, and zero-alloc render pool", () => {
  const ss = loadQmlJs(path.join(MODELS, "ScreensaverModel.js"));
  assert.ok(ss, "ScreensaverModel.js loaded");

  // Verify blocky 16x16 grid, bold 4x4 eyes, integer-aligned 2x2 8-way tracking pupils, and pooled zero-alloc reuse
  const grid = ss.computeGrid(2880, 1800);
  assert.equal(grid.cellSize, grid.px * 16);
  assert.equal(grid.borderPx, grid.px * 2);
  const eng = ss.createEngine(grid, ss.normalizeConfig({}), ["#458588", "#cc241d"]);
  const f1 = ss.buildRenderFrame(eng, grid, 0.25, 2.0);
  assert.equal(f1.eyes.length, 4);
  const [e1, e2, p1, p2] = f1.eyes;
  assert.equal(e1.w, 4 * grid.px);
  assert.equal(e1.h, 4 * grid.px);
  assert.equal(e2.w, 4 * grid.px);
  assert.equal(e2.h, 4 * grid.px);
  assert.equal(p1.w, 2 * grid.px);
  assert.equal(p1.h, 2 * grid.px);
  const ox1 = p1.x - e1.x;
  const oy1 = p1.y - e1.y;
  assert.equal(ox1 % grid.px, 0);
  assert.equal(oy1 % grid.px, 0);
  assert.ok(ox1 >= 0 && ox1 <= 2 * grid.px);
  assert.ok(oy1 >= 0 && oy1 <= 2 * grid.px);
  assert.equal(p2.x - e2.x, ox1);
  assert.equal(p2.y - e2.y, oy1);

  // Verify 8-way tracking and strict object/array reference reuse across buildRenderFrame() calls
  const prevFillsArr = f1.fills;
  const prevBordersArr = f1.borders;
  const prevEyesArr = f1.eyes;
  const prevFoodArr = f1.foodSpans;
  const prevFill0 = f1.fills[0];
  const prevBorder0 = f1.borders[0];
  const prevEye0 = f1.eyes[0];
  const prevFood0 = f1.foodSpans[0];

  eng.foodX = 0;
  eng.foodY = 0;
  const f2 = ss.buildRenderFrame(eng, grid, 0.5, 2.0);
  assert.strictEqual(f2, f1, "buildRenderFrame must reuse pooled frame object");
  assert.strictEqual(f2.fills, prevFillsArr, "fills array must be reused");
  assert.strictEqual(f2.borders, prevBordersArr, "borders array must be reused");
  assert.strictEqual(f2.eyes, prevEyesArr, "eyes array must be reused");
  assert.strictEqual(f2.foodSpans, prevFoodArr, "foodSpans array must be reused");
  assert.strictEqual(f2.fills[0], prevFill0, "pooled fill rect object must be reused");
  assert.strictEqual(f2.borders[0], prevBorder0, "pooled border rect object must be reused");
  assert.strictEqual(f2.eyes[0], prevEye0, "pooled eye rect object must be reused");
  assert.strictEqual(f2.foodSpans[0], prevFood0, "pooled food rect object must be reused");
  assert.equal(f2.eyes[2].x - f2.eyes[0].x, 0);
  assert.equal(f2.eyes[2].y - f2.eyes[0].y, 0);
  assert.ok(f2.foodSpans.length >= 5, "blocky food spans generated");

  // Verify O(1) body-stamped bfsDist respects ignoreTail=0 vs ignoreTail=1 cleanly
  const smallGrid = { gridW: 10, gridH: 10, cellSize: 32, borderPx: 4, px: 2, offsetX: 0, offsetY: 0 };
  const bfsEng = ss.createEngine(smallGrid, ss.normalizeConfig({ "screensaver.max-length": 80 }), ["#458588"]);
  // Place a 3-cell horizontal snake at (2,5),(3,5),(4,5) -> tail=(2,5), head=(4,5)
  bfsEng.slen = 3;
  bfsEng.shead = 2;
  bfsEng.sx[0] = 2; bfsEng.sy[0] = 5;
  bfsEng.sx[1] = 3; bfsEng.sy[1] = 5;
  bfsEng.sx[2] = 4; bfsEng.sy[2] = 5;
  // Direct cell (1,5) to (3,5) through tail (2,5): blocked when ignoreTail=0 (must detour around), 2 steps when ignoreTail=1
  const distKeepTail = ss.bfsDist(bfsEng, 1, 5, 2, 4, 0);
  const distClearTail = ss.bfsDist(bfsEng, 1, 5, 2, 4, 1);
  assert.equal(distKeepTail, 2);
  assert.equal(distClearTail, 2);
  // Wall completely blocking row 5 except tail at (2,5): verify ignoreTail=1 passes through tail while ignoreTail=0 detours
  const wallEng = ss.createEngine(smallGrid, ss.normalizeConfig({ "screensaver.max-length": 80 }), ["#458588"]);
  const wallCells = [[2, 0], [2, 1], [2, 2], [2, 3], [2, 4], [2, 5], [2, 6], [2, 7], [2, 8], [2, 9]];
  wallEng.slen = wallCells.length;
  wallEng.shead = wallCells.length - 1;
  for (let i = 0; i < wallCells.length; i++) {
    wallEng.sx[i] = wallCells[i][0];
    wallEng.sy[i] = wallCells[i][1];
  }
  const unreach = smallGrid.gridW * smallGrid.gridH + 1000;
  // Tail is at (2,0); keeping tail blocks column 2 completely, clearing tail opens (2,0)
  assert.equal(ss.bfsDist(wallEng, 1, 0, 3, 0, 0), unreach);
  assert.equal(ss.bfsDist(wallEng, 1, 0, 3, 0, 1), 2);

  // Long simulation with maxLength=80 verifying food reach, growth, tail-clear transitions, bounds, & pool stability
  const simGrid = ss.computeGrid(1440, 900);
  const simEng = ss.createEngine(simGrid, ss.normalizeConfig({ "screensaver.max-length": 80 }), ["#458588", "#d79921"]);
  assert.equal(simEng.cfg.maxLength, 80);
  let foodEaten = 0;
  let maxSlen = simEng.slen;
  let sawTailAdvance = false;
  let sawTailRetire = false;
  const simFrame0 = ss.buildRenderFrame(simEng, simGrid, 0.0, 1.0);
  const simFillsRef = simFrame0.fills;
  for (let stepIdx = 0; stepIdx < 600; stepIdx++) {
    const prevFoodX = simEng.foodX;
    const prevFoodY = simEng.foodY;
    const prevTailOff = simEng.tailOffset;
    const didReset = ss.step(simEng);
    if (!didReset && (simEng.foodX !== prevFoodX || simEng.foodY !== prevFoodY)) {
      foodEaten++;
    }
    if (simEng.slen > maxSlen) maxSlen = simEng.slen;
    if (simEng.tailOffset > 0 && simEng.tailOffset < 1) sawTailAdvance = true;
    if (prevTailOff >= 1.0 - 1e-9 && simEng.tailOffset < prevTailOff) sawTailRetire = true;

    // Validate all segments are strictly in-bounds and head never overlaps body
    const base = simEng.shead - simEng.slen + 1 + 1024;
    const headX = simEng.sx[simEng.shead];
    const headY = simEng.sy[simEng.shead];
    assert.ok(headX >= 0 && headX < simGrid.gridW, `headX out of bounds: ${headX}`);
    assert.ok(headY >= 0 && headY < simGrid.gridH, `headY out of bounds: ${headY}`);
    for (let i = 1; i < simEng.slen - 1; i++) {
      const idx = (base + i) & 1023;
      assert.ok(
        !(simEng.sx[idx] === headX && simEng.sy[idx] === headY),
        `self-collision at step ${stepIdx}: (${headX},${headY})`
      );
    }

    if (stepIdx % 10 === 0) {
      const fr = ss.buildRenderFrame(simEng, simGrid, 0.4, 1.0);
      assert.strictEqual(fr, simFrame0);
      assert.strictEqual(fr.fills, simFillsRef);
    }
  }
  assert.ok(foodEaten >= 10, `expected snake to reach food repeatedly, ate ${foodEaten}`);
  assert.ok(maxSlen >= 14, `expected snake growth with maxLength=80, maxSlen=${maxSlen}`);
  assert.ok(sawTailAdvance, "expected smooth fractional tail advance during growth");
  assert.ok(sawTailRetire, "expected tail-clear retirement transitions");

  // B-22: horizontal -> vertical turns must keep the snout border and clip side borders cleanly
  const cell = grid.cellSize;
  const b = grid.borderPx;
  const cases = [
    { name: "right->down", segs: [[3, 5], [4, 5], [5, 5], [5, 6]], moveDy: 1, clippedSide: "left" },
    { name: "left->down",  segs: [[7, 5], [6, 5], [5, 5], [5, 6]], moveDy: 1, clippedSide: "right" },
    { name: "right->up",   segs: [[3, 5], [4, 5], [5, 5], [5, 4]], moveDy: -1, clippedSide: "left" },
    { name: "left->up",    segs: [[7, 5], [6, 5], [5, 5], [5, 4]], moveDy: -1, clippedSide: "right" },
  ];
  for (const c of cases) {
    const turnEng = ss.createEngine(grid, ss.normalizeConfig({}), ["#458588"]);
    turnEng.slen = c.segs.length;
    turnEng.shead = c.segs.length - 1;
    for (let i = 0; i < c.segs.length; i++) {
      turnEng.sx[i] = c.segs[i][0];
      turnEng.sy[i] = c.segs[i][1];
    }
    const prev = c.segs[c.segs.length - 2];
    turnEng.stepPrevHeadX = prev[0];
    turnEng.stepPrevHeadY = prev[1];
    const frame = ss.buildRenderFrame(turnEng, grid, 0.5, 2.0);
    const shift = Math.round(0.5 * cell * 2.0) / 2.0;
    const hx = prev[0] * cell + grid.offsetX;
    const hy = prev[1] * cell + grid.offsetY + c.moveDy * shift;
    const snoutY = c.moveDy > 0 ? hy + cell - b : hy;
    const hasSnout = frame.borders.some(
      (r) => r.x === hx && r.y === snoutY && r.w === cell && r.h === b
    );
    assert.ok(hasSnout, `snout border missing for ${c.name}`);
    const fullSideX = c.clippedSide === "left" ? hx + cell - b : hx;
    const hasFullSide = frame.borders.some(
      (r) => r.x === fullSideX && r.y === hy && r.w === b && r.h === cell
    );
    assert.ok(hasFullSide, `full outer side border missing for ${c.name}`);
    for (const r of frame.borders) {
      assert.ok(r.w > 0 && r.h > 0, `degenerate border rect in ${c.name}: ${JSON.stringify(r)}`);
    }
  }
});

test("SettingsModel: scope promotion, demotion materialization, single-item revert, override pruning", () => {
  const S = require(path.join(MODELS, "SettingsModel.js"));
  assert.equal(S.normalizeSectionId("fonts"), "theme_fonts");
  assert.equal(S.normalizeSectionId("panels"), "theme_surfaces");
  assert.equal(S.normalizeSectionId("effects"), "theme_hyprland");
  assert.equal(S.normalizeSectionId("unknown-tab"), "global_theme");
  assert.ok(S.sectionKeys("theme_fonts").includes("roles.body"));
  assert.equal(S.scalarEqual("1.0", 1), true);
  assert.equal(S.scalarEqual("true", true), true);
  assert.equal(S.scopeIsAllPerTheme({ fonts: "per-theme", surfaces: "per-theme", hyprland: "per-theme" }), true);
  assert.equal(S.scopeIsAllPerTheme({ fonts: "global", surfaces: "per-theme", hyprland: "per-theme" }), false);
  assert.ok(S.renderScopeToml({ fonts: "global" }).includes('fonts = "global"'));

  const baseCtx = () => ({
    themes: ["monochrome", "everforest", "iron-man"],
    effectiveTargetTheme: "monochrome",
    defaultFontFamily: "JetBrainsMono Nerd Font",
    builtinFontSizeDefaults: { "sizes.heading": "18", "sizes.body": "15", "sizes.mono": "15", "sizes.clock": "16", "sizes.terminal": "13", "sizes.gtk": "12" },
    builtinThemeSettingsDefaults: S.buildBuiltinThemeDefaults({}, {}),
    committedScope: { fonts: "per-theme", surfaces: "per-theme", hyprland: "per-theme" },
    pendingScope: { fonts: "per-theme", surfaces: "per-theme", hyprland: "per-theme" },
    draftScope: { fonts: "per-theme", surfaces: "per-theme", hyprland: "per-theme" },
    committedGlobalOv: { fonts: {}, surfaces: {}, hyprland: {} },
    pendingGlobalOv: { fonts: {}, surfaces: {}, hyprland: {} },
    committedThemeBases: {
      monochrome: {},
      everforest: {},
      "iron-man": { "roles.body": "Oxanium" },
    },
    committedThemeFontsOv: {
      monochrome: { "roles.body": "Oxanium" },
      everforest: { "roles.body": "Oxanium" },
      "iron-man": {},
    },
    committedThemeOv: {
      everforest: { "bar.transparent": true, "effects.enabled": true },
    },
    pendingThemeFontsDelta: {},
    pendingThemeOvDelta: {},
    draftThemeFonts: { "roles.body": "Oxanium", "sizes.body": "15" },
    draftThemeSettings: {},
    draftDemotedGlobalSnapshot: {},
  });

  // 1. Per-Theme -> Global promotion strips factory defaults and clears per-theme deltas
  const c1 = baseCtx();
  c1.draftScope.fonts = "global";
  c1.pendingThemeFontsDelta = { everforest: { "roles.body": "Hack" } };
  assert.equal(S.isThemeSectionDirty(c1, "theme_fonts"), true);
  const s1 = S.stageThemeSectionDraft(c1, "theme_fonts");
  assert.equal(s1.pendingScope.fonts, "global");
  assert.deepEqual(s1.pendingGlobalOv.fonts, { "roles.body": "Oxanium" });
  assert.equal("roles.body" in (s1.pendingThemeFontsDelta.everforest || {}), false);

  // 2. Global -> Per-Theme demotion materializes global snapshot into every theme (stripping each theme's base)
  const c2 = baseCtx();
  c2.committedScope.fonts = "global";
  c2.pendingScope.fonts = "global";
  c2.committedGlobalOv.fonts = { "roles.body": "Oxanium" };
  c2.pendingGlobalOv.fonts = { "roles.body": "Oxanium" };
  c2.committedThemeFontsOv = { monochrome: {}, everforest: {}, "iron-man": {} };
  c2.draftScope.fonts = "per-theme";
  c2.draftThemeFonts = { "roles.body": "Hack", "sizes.body": "15" };
  c2.draftDemotedGlobalSnapshot = { fonts: { "roles.body": "Oxanium", "sizes.body": "15" } };
  const s2 = S.stageThemeSectionDraft(c2, "theme_fonts");
  assert.equal(s2.pendingScope.fonts, "per-theme");
  assert.equal(s2.pendingThemeFontsDelta.monochrome["roles.body"], "Hack");
  assert.equal(s2.pendingThemeFontsDelta.everforest["roles.body"], "Oxanium");
  // iron-man base IS Oxanium -> stripped to null
  assert.equal(s2.pendingThemeFontsDelta["iron-man"]["roles.body"], null);

  // 3. Reverting single themeFont item during staged Global -> Per-Theme restores committed global (Oxanium), not JetBrainsMono
  const c3 = { ...c2, ...s2 };
  const items = S.buildPendingThemeItems(c3);
  const monoItem = items.find((it) => it.kind === "themeFont" && it.themeName === "monochrome" && it.key === "roles.body");
  assert.ok(monoItem, "monochrome roles.body pending item must exist");
  const rev = S.revertThemePendingItem(c3, monoItem);
  assert.equal(rev.pendingThemeFontsDelta.monochrome["roles.body"], "Oxanium");
  assert.equal(rev.pendingScope.fonts, "per-theme");

  // 4. Reverting tabScope rolls back scope + global override + theme deltas for that tab
  const revScope = S.revertThemePendingItem(c3, { kind: "tabScope", tab: "fonts" });
  assert.equal(revScope.pendingScope.fonts, "global");
  assert.equal(revScope.pendingGlobalOv.fonts["roles.body"], "Oxanium");
  assert.equal("roles.body" in (revScope.pendingThemeFontsDelta.monochrome || {}), false);

  // 5. Override pruning keeps surfaces keys when only hyprland is Global
  const c5 = baseCtx();
  const pruned = S.computeNextThemeOverrideMap(c5, "everforest", "theme", {
    fonts: "per-theme",
    surfaces: "per-theme",
    hyprland: "global",
  });
  assert.equal(pruned["bar.transparent"], true);
  assert.equal("effects.enabled" in pruned, false);
});

test("PickerCatalog: font tabs/tags/fallback/active injection, icon/cursor fallback, desktop entries", () => {
  const PC = require(path.join(QS, "Launcher/PickerCatalog.js"));

  // Terminal font picker: restricted tabs + active injection when missing
  const term = PC.buildFontPicker("apps.terminal", "MissingTerm", [
    { family: "Hack", category: "mono", categoryLabel: "Mono", isMono: true, isNerd: false },
    { family: "JetBrainsMono Nerd Font", category: "mono", categoryLabel: "Mono", isMono: true, isNerd: true },
  ]);
  assert.deepEqual(term.tabs.map((t) => t.id), ["all", "plain", "nerd"]);
  assert.equal(term.defaultTab, "all");
  assert.equal(term.categoryFilter, "");
  assert.equal(term.items[0].label, "MissingTerm");
  assert.equal(term.items[0].isActive, true);
  assert.equal(term.items[1].tags, "mono,plain");
  assert.equal(term.items[2].tags, "mono,nerd");

  // Non-terminal roles.mono picker defaults to mono tab
  const mono = PC.buildFontPicker("roles.mono", "Hack", [
    { family: "Inter", category: "sans", categoryLabel: "Sans", isMono: false, isNerd: false },
    { family: "Hack", category: "mono", categoryLabel: "Mono", isMono: true, isNerd: false },
  ]);
  assert.deepEqual(mono.tabs.map((t) => t.id), ["all", "mono", "sans", "serif", "display"]);
  assert.equal(mono.defaultTab, "mono");
  assert.equal(mono.categoryFilter, "mono");
  assert.equal(mono.items[1].isActive, true);
  assert.equal(PC.findActiveRow(mono.items), 1);

  // Fallback list when C++ discovery is empty
  const fb = PC.buildFontPicker(["Fira Code", "Hack"], "Hack", []);
  assert.equal(fb.items.length, 2);
  assert.equal(fb.items[1].isActive, true);

  // Icon & cursor fallback + initial row
  const icons = PC.buildIconPicker(["Adwaita", "Flat-Remix-Grey-Dark"], "Flat-Remix-Grey-Dark", "Adwaita", []);
  assert.equal(icons.items.length, 2);
  assert.equal(icons.initialRow, 1);

  const cursors = PC.buildCursorPicker(["Bibata", "Simp1e"], "", []);
  assert.equal(cursors.items.length, 2);
  assert.equal(cursors.initialRow, 1);

  // Desktop entry filtering & keyword assembly
  const apps = PC.buildDesktopEntries([
    { id: "hidden.desktop", name: "Hidden", noDisplay: true },
    { id: "foot.desktop", name: "Foot", genericName: "Terminal", icon: "foot", keywords: ["shell"], categories: ["System"] },
    null,
  ]);
  assert.equal(apps.length, 1);
  assert.equal(apps[0].actionValue, "foot.desktop");
  assert.equal(apps[0].keywords, "shell System foot");
});

test("PanelCursorModel: Audio floor -1, BT actions, Network bands, empty/vanished sections, header clamp", () => {
  const CM = require(path.join(QS, "Frontend/Ui/PanelCursorModel.js"));

  // Audio: sections with floor -1 (volume slider above device list)
  const audioSecs = [
    { id: "output", count: 2, floor: -1, horizontal: "none" },
    { id: "input", count: 1, floor: -1, horizontal: "none" },
  ];
  let st = CM.initialState(audioSecs, 2);
  assert.equal(st.section, "output");
  assert.equal(st.index, -1);
  st = CM.moveVertical(st, 1, audioSecs, 2);
  assert.deepEqual({ section: st.section, index: st.index }, { section: "output", index: 0 });
  st = CM.moveVertical(st, 1, audioSecs, 2);
  assert.deepEqual({ section: st.section, index: st.index }, { section: "output", index: 1 });
  st = CM.moveVertical(st, 1, audioSecs, 2);
  assert.deepEqual({ section: st.section, index: st.index }, { section: "input", index: -1 });
  st = CM.moveVertical(st, -1, audioSecs, 2);
  assert.deepEqual({ section: st.section, index: st.index }, { section: "output", index: 1 });
  st = CM.moveVertical(st, -1, audioSecs, 2);
  st = CM.moveVertical(st, -1, audioSecs, 2);
  assert.deepEqual({ section: st.section, index: st.index }, { section: "output", index: -1 });
  st = CM.moveVertical(st, -1, audioSecs, 2);
  assert.equal(st.section, "header");

  // Bluetooth: action focus, reselectByKey, scrollRowIndex
  const btSecs = [
    { id: "connected", count: 1, floor: 0, horizontal: "action" },
    { id: "known", count: 2, floor: 0, horizontal: "action" },
  ];
  const btCanAction = (secId, idx) => !(secId === "connected" && idx === 0);
  let bst = { section: "connected", index: 0, headerIndex: 0, actionFocused: false, active: true };
  // Disallowed action stays false
  bst = CM.moveHorizontal(bst, 1, btSecs, 2, btCanAction);
  assert.equal(bst.actionFocused, false);
  // Allowed action toggles on/off and clears on vertical move
  bst = CM.moveVertical(bst, 1, btSecs, 2);
  assert.deepEqual({ section: bst.section, index: bst.index }, { section: "known", index: 0 });
  bst = CM.moveHorizontal(bst, 1, btSecs, 2, btCanAction);
  assert.equal(bst.actionFocused, true);
  bst = CM.moveHorizontal(bst, -1, btSecs, 2, btCanAction);
  assert.equal(bst.actionFocused, false);
  bst = CM.moveHorizontal(bst, 1, btSecs, 2, btCanAction);
  assert.equal(bst.actionFocused, true);
  bst = CM.moveVertical(bst, 1, btSecs, 2);
  assert.equal(bst.index, 1);
  assert.equal(bst.actionFocused, false);

  const btKeys = { connected: ["AA:11"], known: ["BB:22", "CC:33"] };
  const findBt = (secId, key) => (btKeys[secId] || []).indexOf(key);
  const movedKey = CM.reselectByKey(bst, btSecs, 2, "AA:11", findBt);
  assert.deepEqual({ section: movedKey.section, index: movedKey.index }, { section: "connected", index: 0 });
  const missingKey = CM.reselectByKey(bst, btSecs, 2, "ZZ:99", findBt);
  assert.deepEqual({ section: missingKey.section, index: missingKey.index }, { section: "known", index: 1 });

  const flatRows = [
    { section: "header", kind: "title" },
    { section: "connected", key: "AA:11" },
    { section: "divider", kind: "sep" },
    { section: "known", key: "BB:22" },
    { section: "known", key: "CC:33" },
  ];
  assert.equal(CM.scrollRowIndex("connected", 0, flatRows), 1);
  assert.equal(CM.scrollRowIndex("known", 1, flatRows), 4);
  assert.equal(CM.scrollRowIndex("known", 5, flatRows), -1);
  assert.equal(CM.scrollRowIndex("known", -1, flatRows), -1);

  // Network: band pills (horizontal: "index"), enterUpIndex, resetHeaderOnEnter
  const netSecs = [
    { id: "band", count: 3, floor: 0, horizontal: "index" },
    { id: "wifi", count: 2, floor: 0, horizontal: "action" },
  ];
  let nst = { section: "band", index: 0, headerIndex: 1, actionFocused: false, active: true };
  nst = CM.moveHorizontal(nst, -1, netSecs, 3);
  assert.equal(nst.index, 0);
  nst = CM.moveHorizontal(nst, 1, netSecs, 3);
  nst = CM.moveHorizontal(nst, 1, netSecs, 3);
  nst = CM.moveHorizontal(nst, 1, netSecs, 3);
  assert.equal(nst.index, 2);
  nst = CM.moveVertical(nst, 1, netSecs, 3);
  assert.deepEqual({ section: nst.section, index: nst.index }, { section: "wifi", index: 0 });
  nst = CM.moveVertical(nst, -1, netSecs, 3, {
    enterUpIndex: (sec) => (sec.id === "band" ? 1 : 0),
    resetHeaderOnEnter: true,
  });
  assert.deepEqual({ section: nst.section, index: nst.index }, { section: "band", index: 1 });
  nst = CM.moveVertical(nst, -1, netSecs, 3, { resetHeaderOnEnter: true });
  assert.deepEqual({ section: nst.section, index: nst.index }, { section: "band", index: 0 });
  nst = CM.moveVertical(nst, -1, netSecs, 3, { resetHeaderOnEnter: true });
  assert.equal(nst.section, "header");
  assert.equal(nst.headerIndex, 0);

  // Empty & vanished sections + header clamping
  assert.deepEqual(CM.initialState([], 2), {
    section: "header",
    index: -1,
    headerIndex: 0,
    actionFocused: false,
    active: false,
  });
  assert.equal(CM.initialState([], 2, { emptyToHeader: false }).section, "");
  assert.equal(CM.clampHeaderIndex(-5, 3), 0);
  assert.equal(CM.clampHeaderIndex(99, 3), 2);
  assert.equal(CM.clampHeaderIndex(2, 0), 0);
  const vanished = CM.clampState(
    { section: "gone", index: 3, headerIndex: 9, actionFocused: true, active: true },
    btSecs,
    2
  );
  assert.deepEqual(vanished, {
    section: "connected",
    index: 0,
    headerIndex: 1,
    actionFocused: false,
    active: true,
  });
  const emptied = CM.clampState(
    { section: "known", index: 1, headerIndex: 0, actionFocused: true, active: true },
    [{ id: "connected", count: 1, floor: 0, horizontal: "action" }, { id: "known", count: 0, floor: 0, horizontal: "action" }],
    2
  );
  assert.deepEqual({ section: emptied.section, index: emptied.index, actionFocused: emptied.actionFocused }, {
    section: "connected",
    index: 0,
    actionFocused: false,
  });
});

test("SettingsModel: SETTING_SCHEMA completeness, formatVal units, unified round-trip, splitThemeMap, bar-layout helpers", () => {
  const S = require(path.join(MODELS, "SettingsModel.js"));

  // 1. SETTING_SCHEMA completeness against FONT_ROLE_GROUPS, DECLARATIVE_SECTIONS, KEY_SECTIONS, FONT_KEYS, navGroups
  for (const grp of S.FONT_ROLE_GROUPS) {
    for (const r of grp.roles) {
      for (const k of [r.key, r.sizeKey, r.weightKey]) {
        assert.ok(k in S.SETTING_SCHEMA, `missing FONT_ROLE_GROUPS key in SETTING_SCHEMA: ${k}`);
      }
    }
  }
  for (const [secId, spec] of Object.entries(S.DECLARATIVE_SECTIONS)) {
    assert.ok(S.SECTIONS.some((s) => s.id === secId), `DECLARATIVE_SECTIONS id missing from SECTIONS: ${secId}`);
    for (const grp of spec.groups) {
      for (const item of grp.items) {
        assert.ok(item.key in S.SETTING_SCHEMA, `missing DECLARATIVE_SECTIONS key in SETTING_SCHEMA: ${item.key}`);
      }
    }
  }
  const navIds = S.buildNavGroups().flatMap((g) => g.items.map((it) => it.id));
  assert.deepEqual(navIds, S.SECTIONS.map((s) => s.id));
  for (const k of Object.keys(S.KEY_SECTIONS)) assert.ok(k in S.SETTING_SCHEMA, `KEY_SECTIONS orphan: ${k}`);
  for (const k of S.FONT_KEYS) assert.equal(S.SETTING_SCHEMA[k].store, "fonts.toml");

  // 2. formatVal unit derivation
  assert.equal(S.formatVal("cursor.size", 24), "24px");
  assert.equal(S.formatVal("screensaver.speed-ms", 40), "40 ms");
  assert.equal(S.formatVal("screensaver.max-length", 16), "16 seg");
  assert.equal(S.formatVal("screensaver.dim-brightness", 15), "15%");
  assert.equal(S.formatVal("monitor_scale", 1.5), "1.50x");
  assert.equal(S.formatVal("monitor_scale", 0), "Auto (Hardware default)");
  assert.equal(S.formatVal("bar.transparent", true), "On");
  assert.equal(S.formatVal("bar.transparent", "false"), "Off");
  assert.equal(S.formatVal("roles.body", null), "Theme default");
  assert.equal(S.formatVal("roles.body", "  "), "Default");

  // 3. splitThemeMap & empty cleanup
  const mixed = {
    "roles.body": "Oxanium",
    "apps.terminal": "Hack",
    "sizes.body": "15",
    "weights.heading": "700",
    "bar.transparent": true,
    "panels.background-alpha": 0.9,
    "hyprland.blur_enabled": false,
  };
  const sp = S.splitThemeMap(mixed);
  assert.deepEqual(sp.fonts, {
    "roles.body": "Oxanium",
    "apps.terminal": "Hack",
    "sizes.body": "15",
    "weights.heading": "700",
  });
  assert.deepEqual(sp.theme, {
    "bar.transparent": true,
    "panels.background-alpha": 0.9,
    "hyprland.blur_enabled": false,
  });
  assert.deepEqual(S.splitThemeMap({}), { fonts: {}, theme: {} });

  // 4. Unified committedThemeOv / pendingThemeDelta / draftThemeOv round-trip matches legacy split
  const uCtx = {
    themes: ["monochrome", "everforest"],
    effectiveTargetTheme: "monochrome",
    defaultFontFamily: "JetBrainsMono Nerd Font",
    builtinFontSizeDefaults: { "sizes.heading": "18", "sizes.body": "15", "sizes.mono": "15", "sizes.clock": "16", "sizes.terminal": "13", "sizes.gtk": "12" },
    builtinThemeSettingsDefaults: S.buildBuiltinThemeDefaults({}, {}),
    committedScope: S.defaultScope(),
    pendingScope: S.defaultScope(),
    draftScope: S.defaultScope(),
    committedGlobalOv: S.defaultGlobalOv(),
    pendingGlobalOv: S.defaultGlobalOv(),
    committedThemeBases: { monochrome: {}, everforest: {} },
    committedThemeOv: { monochrome: { "roles.body": "Hack", "bar.transparent": true }, everforest: {} },
    pendingThemeDelta: {},
    draftThemeOv: {
      ...S.buildBuiltinThemeDefaults({}, {}),
      "roles.body": "Oxanium",
      "roles.heading": "JetBrainsMono Nerd Font",
      "roles.mono": "JetBrainsMono Nerd Font",
      "roles.clock": "JetBrainsMono Nerd Font",
      "apps.terminal": "JetBrainsMono Nerd Font",
      "apps.gtk": "JetBrainsMono Nerd Font",
      "sizes.heading": "18",
      "sizes.body": "15",
      "sizes.mono": "15",
      "sizes.clock": "16",
      "sizes.terminal": "13",
      "sizes.gtk": "12",
      "bar.transparent": true,
    },
    draftDemotedGlobalSnapshot: {},
  };
  assert.equal(S.isThemeSectionDirty(uCtx, "theme_fonts"), true);
  assert.equal(S.isThemeSectionDirty(uCtx, "theme_surfaces"), false);
  const staged = S.stageThemeSectionDraft(uCtx, "theme_fonts");
  assert.ok("pendingThemeDelta" in staged);
  assert.equal("pendingThemeFontsDelta" in staged, false);
  assert.equal(staged.pendingThemeDelta.monochrome["roles.body"], "Oxanium");

  const uCtx2 = { ...uCtx, ...staged, draftThemeOv: { ...uCtx.draftThemeOv, "bar.transparent": false } };
  const staged2 = S.stageThemeSectionDraft(uCtx2, "theme_surfaces");
  const uCtx3 = { ...uCtx2, ...staged2 };
  const pending = S.buildPendingThemeItems(uCtx3);
  assert.ok(pending.some((it) => it.kind === "themeFont" && it.key === "roles.body"));
  assert.ok(pending.some((it) => it.kind === "themeSetting" && it.key === "bar.transparent"));

  const revOne = S.revertThemePendingItem(uCtx3, pending.find((it) => it.key === "bar.transparent"));
  assert.equal("bar.transparent" in (revOne.pendingThemeDelta.monochrome || {}), false);
  assert.equal(revOne.pendingThemeDelta.monochrome["roles.body"], "Oxanium");

  const nextUnified = S.computeNextThemeOverrideMap(uCtx3, "monochrome", uCtx3.pendingScope);
  const splitNext = S.splitThemeMap(nextUnified);
  assert.deepEqual(splitNext.fonts, { "roles.body": "Oxanium" });
  assert.deepEqual(splitNext.theme, {}); // bar.transparent reverted to default false -> empty (file deleted)

  // Parity with legacy split-domain computeNextThemeOverrideMap
  assert.deepEqual(S.computeNextThemeOverrideMap(uCtx3, "monochrome", "fonts", uCtx3.pendingScope), splitNext.fonts);
  assert.deepEqual(S.computeNextThemeOverrideMap(uCtx3, "monochrome", "theme", uCtx3.pendingScope), splitNext.theme);

  // 5. Bar-layout helpers: layoutHasWidget, toggleBarWidget, moveBarWidget
  const layout = { left: [{ id: "hyprvibe.media" }, { id: "hyprvibe.workspaces" }], right: ["hyprvibe.clock"] };
  assert.equal(S.layoutHasWidget(layout, "left", "hyprvibe.media"), true);
  assert.equal(S.layoutHasWidget(layout, "right", "hyprvibe.clock"), true);
  assert.equal(S.layoutHasWidget(layout, "right", "hyprvibe.audio"), false);
  assert.equal(S.layoutHasWidget(layout, "center", "hyprvibe.clock"), false);

  const added = S.toggleBarWidget(layout, "right", "hyprvibe.audio", true);
  assert.equal(S.layoutHasWidget(added, "right", "hyprvibe.audio"), true);
  assert.equal(S.layoutHasWidget(layout, "right", "hyprvibe.audio"), false); // original untouched
  const addedAgain = S.toggleBarWidget(added, "right", "hyprvibe.audio", true);
  assert.equal(addedAgain.right.length, added.right.length); // idempotent add
  const removed = S.toggleBarWidget(addedAgain, "right", "hyprvibe.audio", false);
  assert.equal(removed.right.length, 1);

  const moved = S.moveBarWidget(layout, "left", 0, 1);
  assert.deepEqual(moved.left.map((e) => e.id), ["hyprvibe.workspaces", "hyprvibe.media"]);
  assert.deepEqual(layout.left.map((e) => e.id), ["hyprvibe.media", "hyprvibe.workspaces"]);
  // Out-of-bounds & same-index moves are clean no-ops
  assert.deepEqual(S.moveBarWidget(layout, "left", -1, 1), layout);
  assert.deepEqual(S.moveBarWidget(layout, "left", 0, 99), layout);
  assert.deepEqual(S.moveBarWidget(layout, "left", 1, 1), layout);
});
