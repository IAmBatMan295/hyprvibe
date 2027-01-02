#!/usr/bin/env python3
"""TDD functional and security tests for HyprVibe's native single-process Polkit agent."""

import json
import os
import re
import tempfile
import textwrap
import unittest

from harness import QS_DIR, REPO, make_qs_sandbox, run_qs_probe


class TestNativePolkitAgent(unittest.TestCase):
    def test_no_qt_env_isolation_pragmas_in_shell(self):
        with open(os.path.join(QS_DIR, "shell.qml"), "r", encoding="utf-8") as f:
            shell_txt = f.read()
        for key in ("QT_QPA_PLATFORMTHEME", "QT_STYLE_OVERRIDE", "QT_QUICK_CONTROLS_STYLE", "QT_QUICK_CONTROLS_CONF"):
            self.assertNotIn(key, shell_txt, f"Unexpected Qt env isolation pragma for {key}")

    def test_themestore_exposes_polkit_tokens(self):
        with tempfile.TemporaryDirectory() as tmp:
            polkit_toml = textwrap.dedent(
                """
                [polkit]
                background = "#112233"
                background-alpha = 0.8
                text = "#ddeeff"
                text-error = "#ff3344"
                border = "#4488ff"
                border-error = "#ff5566"
                border-alpha = 0.9
                scrim = "#010203"
                scrim-alpha = 0.6
                accent = "#aa55ff"
                """
            )
            _, qs_dir, env = make_qs_sandbox(tmp, extra_shell_toml=polkit_toml)
            res = run_qs_probe(
                qs_dir,
                env,
                "_polkit_theme_probe.qml",
                """
                import QtQuick
                import Quickshell
                import qs.Backend.Config

                ShellRoot {
                  function emitAndQuit() {
                    var p = ThemeStore.polkit
                    console.log("POLKIT_THEME=" + JSON.stringify({
                      hasPolkit: !!p,
                      text: p ? String(p.text) : "",
                      textError: p ? String(p.textError) : "",
                      borderError: p ? String(p.borderError) : "",
                      accent: p ? String(p.accent) : "",
                      bgAlpha: p ? Math.round(p.background.a * 100) / 100 : -1,
                      scrimAlpha: p ? Math.round(p.scrim.a * 100) / 100 : -1
                    }))
                    Qt.quit()
                  }

                  Connections {
                    target: ThemeStore
                    function onShellValuesChanged() {
                      if (ThemeStore.shellValues["polkit.text"] !== undefined) {
                        Qt.callLater(emitAndQuit)
                      }
                    }
                  }

                  Timer {
                    interval: 600
                    running: true
                    repeat: false
                    onTriggered: emitAndQuit()
                  }
                }
                """,
                timeout=10,
            )
            combined = res.stdout + "\n" + res.stderr
            m = re.search(r"POLKIT_THEME=(\{.*\})", combined)
            self.assertIsNotNone(m, f"Missing POLKIT_THEME:\n{combined}")
            data = json.loads(m.group(1))
            self.assertTrue(data["hasPolkit"], "ThemeStore.polkit must exist")
            self.assertEqual(data["text"], "#ddeeff")
            self.assertEqual(data["textError"], "#ff3344")
            self.assertEqual(data["borderError"], "#ff5566")
            self.assertEqual(data["accent"], "#aa55ff")
            self.assertAlmostEqual(data["bgAlpha"], 0.8, places=2)
            self.assertAlmostEqual(data["scrimAlpha"], 0.6, places=2)

    def test_polkit_overlay_lazy_idle_and_mounted_in_shell(self):
        overlay_qml = os.path.join(QS_DIR, "Frontend/Polkit/PolkitOverlay.qml")
        dialog_qml = os.path.join(QS_DIR, "Frontend/Polkit/PolkitDialog.qml")
        self.assertTrue(os.path.exists(overlay_qml), f"Missing {overlay_qml}")
        self.assertTrue(os.path.exists(dialog_qml), f"Missing {dialog_qml}")

        with open(os.path.join(QS_DIR, "shell.qml"), "r", encoding="utf-8") as f:
            shell_txt = f.read()
        self.assertIn("PolkitOverlay", shell_txt, "shell.qml must host PolkitOverlay in single process")

        overlay_win_qml = os.path.join(QS_DIR, "Frontend/Polkit/PolkitOverlayWindow.qml")
        self.assertTrue(os.path.exists(overlay_win_qml), f"Missing {overlay_win_qml}")

        with open(overlay_qml, "r", encoding="utf-8") as f:
            ov_txt = f.read()
        with open(overlay_win_qml, "r", encoding="utf-8") as f:
            ov_win_txt = f.read()
        self.assertIn("Quickshell.Services.Polkit", ov_txt)
        self.assertIn("PolkitAgent", ov_txt)
        self.assertIn("Loader", ov_txt, "Dialog must load lazily only during active auth")
        self.assertIn('namespace: "hyprvibe-polkit"', ov_win_txt)
        self.assertIn("WlrKeyboardFocus.Exclusive", ov_win_txt)

        # Security check: ensure no rich/styled text injection surface exists in Polkit dialog
        with open(dialog_qml, "r", encoding="utf-8") as f:
            dlg_txt = f.read()
        self.assertNotIn("Text.RichText", dlg_txt)
        self.assertNotIn("Text.StyledText", dlg_txt)

        with tempfile.TemporaryDirectory() as tmp:
            _, qs_dir, env = make_qs_sandbox(tmp)
            res = run_qs_probe(
                qs_dir,
                env,
                "_polkit_overlay_probe.qml",
                """
                import QtQuick
                import Quickshell
                import "Frontend/Polkit"

                ShellRoot {
                  PolkitOverlay { id: po }
                  Timer {
                    interval: 80
                    running: true
                    repeat: false
                    onTriggered: {
                      console.log("POLKIT_OVERLAY=" + JSON.stringify({
                        hasActiveProp: typeof po.active === "boolean",
                        idleActive: po.active,
                        dialogLoaded: po.dialogLoaded === true
                      }))
                      Qt.quit()
                    }
                  }
                }
                """,
                timeout=10,
            )
            combined = res.stdout + "\n" + res.stderr
            m = re.search(r"POLKIT_OVERLAY=(\{.*\})", combined)
            self.assertIsNotNone(m, f"PolkitOverlay failed to instantiate:\n{combined}")
            data = json.loads(m.group(1))
            self.assertTrue(data["hasActiveProp"])
            self.assertFalse(data["idleActive"])
            self.assertFalse(data["dialogLoaded"], "Dialog Loader must stay inactive when idle")

    def test_polkit_dialog_credential_wipe_security_and_double_submit_guard(self):
        dialog_qml = os.path.join(QS_DIR, "Frontend/Polkit/PolkitDialog.qml")
        self.assertTrue(os.path.exists(dialog_qml), f"Missing {dialog_qml}")

        with tempfile.TemporaryDirectory() as tmp:
            _, qs_dir, env = make_qs_sandbox(tmp)
            res = run_qs_probe(
                qs_dir,
                env,
                "_polkit_security_probe.qml",
                """
                import QtQuick
                import Quickshell
                import "Frontend/Polkit"

                ShellRoot {
                  property var submittedValues: []
                  property int cancelCount: 0

                  QtObject {
                    id: mockIdentity
                    property string displayName: "testuser"
                    property string name: "testuser"
                  }

                  QtObject {
                    id: mockFlow
                    property string message: "Authentication is needed to run `/usr/bin/gparted` as the super user"
                    property string actionId: "org.freedesktop.policykit.exec"
                    property var identities: [mockIdentity]
                    property var selectedIdentity: mockIdentity
                    property bool isResponseRequired: true
                    property string inputPrompt: "Password:"
                    property bool responseVisible: false
                    property string supplementaryMessage: ""
                    property bool supplementaryIsError: false
                    property bool isCompleted: false
                    property bool isSuccessful: false
                    property bool isCancelled: false
                    property bool failed: false
                    signal authenticationSucceeded()
                    signal authenticationFailed()
                    signal authenticationRequestCancelled()
                  }

                  Item {
                    width: 600
                    height: 400
                    PolkitDialog {
                      id: dlg
                      flow: mockFlow
                      onSubmitRequested: function(response) {
                        submittedValues.push(response)
                      }
                      onCancelRequested: {
                        cancelCount++
                      }
                    }
                  }

                  Timer {
                    interval: 60
                    running: true
                    repeat: false
                    onTriggered: {
                      var results = {}
                      // 1. Default password masking must never expose echo by default
                      results.maskedByDefault = dlg.passwordMasked === true

                      // 2. Submitting clears input immediately and blocks double submit while awaiting PAM
                      dlg.setInputForTest("TopSecret123!")
                      dlg.submit()
                      results.afterSubmitText = dlg.currentInputText
                      results.firstSubmitVal = submittedValues.length === 1 ? submittedValues[0] : ""
                      dlg.setInputForTest("DuplicateAttempt")
                      dlg.submit()
                      results.doubleSubmitBlocked = submittedValues.length === 1

                      // 3. Authentication failure resets submitting, clears partial text, and flags error
                      mockFlow.supplementaryMessage = "Authentication failed."
                      mockFlow.supplementaryIsError = true
                      mockFlow.authenticationFailed()
                      results.hasErrorOnFail = dlg.hasError === true
                      results.afterFailCleared = dlg.currentInputText === ""

                      // 4. Losing isResponseRequired clears leftover draft secret immediately
                      dlg.setInputForTest("DraftWhileWaiting")
                      mockFlow.isResponseRequired = false
                      results.afterNotRequiredCleared = dlg.currentInputText === ""

                      // 5. Cancel wipes draft secret and requests cancellation
                      mockFlow.isResponseRequired = true
                      dlg.setInputForTest("AbandonedSecret")
                      dlg.cancel()
                      results.afterCancelCleared = dlg.currentInputText === ""
                      results.cancelCount = cancelCount
                      results.dialogWidth = Math.round(dlg.width)
                      results.dialogHeight = Math.round(dlg.implicitHeight)
                      results.layoutCancelBeforeAuth = dlg.cancelBeforeAuthForTest === true
                      results.passwordFontLarger = dlg.passwordFontLargerForTest === true
                      results.inputStaysEnabledWhileAuthenticating = dlg.inputEnabledDuringSubmitForTest() === true
                      results.earlyCharsPreserved = dlg.earlyTypingPreservedForTest(mockFlow) === true
                      results.maskedLetterSpacing = dlg.passwordLetterSpacingForTest(false)
                      results.visibleLetterSpacing = dlg.passwordLetterSpacingForTest(true)
                      results.fingerprintFontBigger = dlg.fingerprintFontBiggerForTest === true

                      console.log("POLKIT_SEC=" + JSON.stringify(results))
                      Qt.quit()
                    }
                  }
                }
                """,
                timeout=10,
            )
            combined = res.stdout + "\n" + res.stderr
            self.assertNotIn("TypeError", combined, f"Unexpected QML TypeError:\n{combined}")
            self.assertNotIn("ReferenceError", combined, f"Unexpected QML ReferenceError:\n{combined}")
            m = re.search(r"POLKIT_SEC=(\{.*\})", combined)
            self.assertIsNotNone(m, f"PolkitDialog security probe failed:\n{combined}")
            sec = json.loads(m.group(1))
            self.assertGreater(sec["dialogWidth"], 300)
            self.assertGreater(sec["dialogHeight"], 150)
            self.assertTrue(sec["layoutCancelBeforeAuth"], "Cancel button must sit on left and Authenticate on right")
            self.assertTrue(sec["passwordFontLarger"], "Password field font must be slightly larger than body size")
            self.assertTrue(sec["inputStaysEnabledWhileAuthenticating"], "Password input must stay enabled (readOnly, not disabled) to preserve focus")
            self.assertTrue(sec["earlyCharsPreserved"], "Initial startup must keep focus on password input so early keystrokes are not dropped")
            self.assertGreater(sec["maskedLetterSpacing"], 0, "Masked password dots must have positive letter spacing")
            self.assertEqual(sec["visibleLetterSpacing"], 0, "Visible password text must keep normal 0 letter spacing")
            self.assertTrue(sec["fingerprintFontBigger"], "Fingerprint prompt must use larger font than caption/small text")
            self.assertTrue(sec["maskedByDefault"], "Password input must be masked when responseVisible=false")
            self.assertEqual(sec["firstSubmitVal"], "TopSecret123!")
            self.assertEqual(sec["afterSubmitText"], "", "Submit must wipe password field immediately")
            self.assertTrue(sec["doubleSubmitBlocked"], "Second submit while PAM reply pending must be blocked")
            self.assertTrue(sec["hasErrorOnFail"])
            self.assertTrue(sec["afterFailCleared"], "Auth failure must wipe password field")
            self.assertTrue(sec["afterNotRequiredCleared"], "Loss of isResponseRequired must wipe password field")
            self.assertTrue(sec["afterCancelCleared"], "Cancel must wipe draft password immediately")
            self.assertEqual(sec["cancelCount"], 1)

    def test_compositor_packages_and_autostart_use_native_polkit_as_default(self):
        with open(os.path.join(REPO, "dotfiles/hypr/.config/hypr/config/rules.lua"), "r", encoding="utf-8") as f:
            rules = f.read()
        self.assertIn('"hyprvibe-polkit"', rules)

        with open(os.path.join(REPO, "dotfiles/hypr/.config/hypr/config/binds.lua"), "r", encoding="utf-8") as f:
            binds = f.read()
        self.assertIn('["hyprvibe-polkit"]', binds)

        with open(os.path.join(REPO, "dotfiles/hypr/.config/hypr/config/autostart.lua"), "r", encoding="utf-8") as f:
            autostart = f.read()
        self.assertNotIn("polkit-gnome-authentication-agent-1", autostart)
        self.assertNotIn("polkit-kde-authentication-agent-1", autostart)

        with open(os.path.join(REPO, "packages/pacman.txt"), "r", encoding="utf-8") as f:
            pkgs = {ln.split("#", 1)[0].strip() for ln in f if ln.split("#", 1)[0].strip()}
        self.assertNotIn("polkit-gnome", pkgs)
        self.assertNotIn("polkit-kde-agent", pkgs)

        with open(os.path.join(REPO, "packages/exclude.txt"), "r", encoding="utf-8") as f:
            excl = {ln.split("#", 1)[0].strip() for ln in f if ln.split("#", 1)[0].strip()}
        self.assertIn("polkit-gnome", excl)
        self.assertIn("polkit-kde-agent", excl)

        with open(os.path.join(REPO, "bin/install-packages.sh"), "r", encoding="utf-8") as f:
            inst_pkg = f.read()
        self.assertIn('load_packages "${PACKAGES_DIR}/exclude.txt"', inst_pkg)


if __name__ == "__main__":
    unittest.main(verbosity=2)
