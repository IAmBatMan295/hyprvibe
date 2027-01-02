#!/usr/bin/env python3
"""Sandboxed end-to-end tests: Quickshell QML/JS compilation, full Stow matrix, and install.sh orchestration."""

import json
import os
import re
import shutil
import subprocess
import tempfile
import textwrap
import unittest

from harness import QS_DIR, REPO, make_exec, make_qs_sandbox, run_qs_probe, sandbox_env


class TestQuickshellCompileAndEndToEnd(unittest.TestCase):
    def test_quickshell_qml_and_js_compile_cleanly(self):
        self.assertTrue(shutil.which("qmllint"), "qmllint is required")
        self.assertTrue(shutil.which("node"), "node is required for JS syntax verification")

        with tempfile.TemporaryDirectory() as tmp:
            qtmp = os.path.join(tmp, "quickshell")
            shutil.copytree(QS_DIR, qtmp)

            js_files = []
            qml_files = []
            for root, _, files in os.walk(qtmp):
                for name in sorted(files):
                    full = os.path.join(root, name)
                    if name.endswith(".js"):
                        with open(full, "r", encoding="utf-8") as f:
                            txt = f.read()
                        stripped = re.sub(r"^\.(pragma|import)\s+.*\n", "", txt, flags=re.M)
                        with open(full, "w", encoding="utf-8") as f:
                            f.write(stripped)
                        js_files.append(full)
                    elif name.endswith(".qml"):
                        with open(full, "r", encoding="utf-8") as f:
                            txt = f.read()
                        # Strip Quickshell TypeScript-style IpcHandler return annotations for standard qmllint
                        stripped = re.sub(
                            r"(function\s+[A-Za-z0-9_]+\([^)]*\))\s*:\s*[A-Za-z0-9_<>.]+",
                            r"\1",
                            txt,
                        )
                        with open(full, "w", encoding="utf-8") as f:
                            f.write(stripped)
                        qml_files.append(full)

            self.assertGreater(len(qml_files), 5)
            for jsf in js_files:
                jres = subprocess.run(["node", "--check", jsf], capture_output=True, text=True)
                self.assertEqual(jres.returncode, 0, f"JS syntax error in {jsf}:\n{jres.stderr}")

            qres = subprocess.run(["qmllint", *qml_files], capture_output=True, text=True)
            self.assertEqual(
                qres.returncode,
                0,
                f"qmllint reported errors in Quickshell QML:\n{qres.stderr}\n{qres.stdout}",
            )

    def test_stow_dotfiles_all_packages_clean_matrix(self):
        self.assertTrue(shutil.which("stow"), "stow is required")
        with tempfile.TemporaryDirectory() as tmp:
            fake_repo = os.path.join(tmp, "repo")
            fake_home = os.path.join(tmp, "home")
            os.makedirs(fake_home)
            shutil.copytree(os.path.join(REPO, "bin"), os.path.join(fake_repo, "bin"))
            shutil.copytree(os.path.join(REPO, "dotfiles"), os.path.join(fake_repo, "dotfiles"), symlinks=True)

            # Seed both an unrelated user file (must survive IN PLACE) and a conflicting managed file (must be backed up)
            os.makedirs(os.path.join(fake_home, ".config/hypr"), exist_ok=True)
            with open(os.path.join(fake_home, ".config/hypr/user_custom.conf"), "w", encoding="utf-8") as f:
                f.write("# user note\n")
            with open(os.path.join(fake_home, ".config/hypr/hyprland.lua"), "w", encoding="utf-8") as f:
                f.write("-- pre-existing conflict\n")
            # Seed pre-existing user systemd unit to verify aria2 stow NEVER moves ~/.config/systemd
            os.makedirs(os.path.join(fake_home, ".config/systemd/user"), exist_ok=True)
            with open(os.path.join(fake_home, ".config/systemd/user/pipewire.service"), "w", encoding="utf-8") as f:
                f.write("[Unit]\nDescription=User Unit\n")

            env = sandbox_env(tmp, home=fake_home, extra={"HYPRVIBE_SKIP_LAUNCHER_BUILD": "1"})

            res = subprocess.run(
                ["bash", os.path.join(fake_repo, "bin/stow-dotfiles.sh")],
                env=env,
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                timeout=15,
            )
            self.assertEqual(res.returncode, 0, f"stow-dotfiles.sh failed:\n{res.stderr}\n{res.stdout}")
            # Leaf-file pre-clean: unrelated user_custom.conf & ~/.config/systemd/user/pipewire.service survive in place!
            self.assertTrue(os.path.isfile(os.path.join(fake_home, ".config/hypr/user_custom.conf")))
            self.assertTrue(os.path.isfile(os.path.join(fake_home, ".config/systemd/user/pipewire.service")))
            hypr_entries = os.listdir(os.path.join(fake_home, ".config/hypr"))
            backups = [n for n in hypr_entries if n.startswith("hyprland.lua.hyprvibe_bak_")]
            self.assertEqual(len(backups), 1, f"Expected leaf backup of conflicting hyprland.lua, got: {hypr_entries}")
            self.assertTrue(os.path.isdir(os.path.join(fake_home, ".config/hypr")))
            self.assertFalse(os.path.islink(os.path.join(fake_home, ".config/hypr")))
            self.assertTrue(os.path.islink(os.path.join(fake_home, ".config/hypr/hyprland.lua")))
            self.assertTrue(os.path.islink(os.path.join(fake_home, ".config/hypr/hyprlock.conf")))
            self.assertTrue(os.path.islink(os.path.join(fake_home, ".config/hypr/config/binds.lua")))
            self.assertTrue(os.path.islink(os.path.join(fake_home, ".config/quickshell/shell.qml")))
            self.assertTrue(os.path.islink(os.path.join(fake_home, ".config/fontconfig/conf.d/60-hyprvibe-nerd-symbols.conf")))
            self.assertTrue(os.path.islink(os.path.join(fake_home, ".zshrc")))
            self.assertTrue(os.path.islink(os.path.join(fake_home, ".local/bin/btop")))
            dunst_link = os.path.join(fake_home, ".config/dunst/dunstrc.d/00-hyprvibe-theme.conf")
            self.assertTrue(os.path.islink(dunst_link))
            self.assertEqual(os.readlink(dunst_link), f"{fake_home}/.local/state/hyprvibe/current/dunst.conf")

            # Dynamically verify every Backend/Frontend/Launcher QML & JS module stows via --no-folding symlinks
            stowed_qs_count = 0
            for subtree in ("Backend", "Frontend", "Launcher"):
                src_tree = os.path.join(QS_DIR, subtree)
                for root_dir, dirs, files in os.walk(src_tree):
                    dirs[:] = [d for d in dirs if d != "engine"]
                    for fname in files:
                        if not fname.endswith((".qml", ".js")):
                            continue
                        rel = os.path.relpath(os.path.join(root_dir, fname), QS_DIR)
                        self.assertTrue(
                            os.path.islink(os.path.join(fake_home, ".config/quickshell", rel)),
                            f"Expected stowed symlink for {rel}",
                        )
                        stowed_qs_count += 1
            self.assertGreater(stowed_qs_count, 50)
            for new_rel in (
                "Backend/Models/BatteryAlertModel.js",
                "Frontend/Settings/ScopeMenuPopup.qml",
                "Frontend/Ui/ScreenHelper.qml",
            ):
                self.assertTrue(
                    os.path.islink(os.path.join(fake_home, ".config/quickshell", new_rel)),
                    f"Expected newly added Stage A module symlink: {new_rel}",
                )
            self.assertFalse(
                os.path.exists(os.path.join(fake_home, ".config/quickshell/Frontend/Ui/PanelActionButton.qml")),
                "Deleted PanelActionButton.qml must not be stowed",
            )

    def test_stow_rerun_preserves_runtime_files_and_fails_on_bad_cpp_build(self):
        self.assertTrue(shutil.which("stow"), "stow is required")
        with tempfile.TemporaryDirectory() as tmp:
            fake_repo = os.path.join(tmp, "repo")
            fake_home = os.path.join(tmp, "home")
            sbin = os.path.join(tmp, "sbin")
            os.makedirs(fake_home)
            os.makedirs(sbin)
            shutil.copytree(os.path.join(REPO, "bin"), os.path.join(fake_repo, "bin"))
            shutil.copytree(os.path.join(REPO, "dotfiles"), os.path.join(fake_repo, "dotfiles"), symlinks=True)

            env = sandbox_env(tmp, home=fake_home, extra={"HYPRVIBE_SKIP_LAUNCHER_BUILD": "1"})

            r1 = subprocess.run(["bash", os.path.join(fake_repo, "bin/stow-dotfiles.sh")], env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True)
            self.assertEqual(r1.returncode, 0, r1.stderr + r1.stdout)

            # Seed untracked runtime user configs created after initial install
            qs_user_cfg = os.path.join(fake_home, ".config/quickshell/user-shell.json")
            dunst_cfg = os.path.join(fake_home, ".config/dunst/dunstrc.d/99-hyprvibe-settings.conf")
            hypr_entry = os.path.join(fake_home, ".config/hypr/hyprland.lua")
            hypr_entry_ino = os.lstat(hypr_entry).st_ino
            with open(qs_user_cfg, "w", encoding="utf-8") as f:
                f.write('{"version":1,"bar":{"autohide":true}}\n')
            with open(dunst_cfg, "w", encoding="utf-8") as f:
                f.write("[global]\n    corner_radius = 12\n")

            # Re-run stow: runtime user files must survive AND already-stowed packages (hypr/xfce4) must be skipped completely
            thunar_cfg = os.path.join(fake_home, ".config/xfce4/xfconf/xfce-perchannel-xml/thunar.xml")
            os.makedirs(os.path.dirname(thunar_cfg), exist_ok=True)
            with open(thunar_cfg, "w", encoding="utf-8") as f:
                f.write("<custom-thunar/>\n")
            r2 = subprocess.run(["bash", os.path.join(fake_repo, "bin/stow-dotfiles.sh")], env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True)
            self.assertEqual(r2.returncode, 0, r2.stderr + r2.stdout)
            self.assertIn("already stowed", r2.stdout)
            cfg_entries = os.listdir(os.path.join(fake_home, ".config"))
            self.assertFalse(any(n.startswith("quickshell.hyprvibe_bak_") for n in cfg_entries), f"Re-run backed up quickshell dir: {cfg_entries}")
            self.assertFalse(any(n.startswith("dunst.hyprvibe_bak_") for n in cfg_entries), f"Re-run backed up dunst dir: {cfg_entries}")
            self.assertTrue(os.path.isfile(qs_user_cfg), "user-shell.json must survive stow re-run in place")
            self.assertTrue(os.path.isfile(dunst_cfg), "99-hyprvibe-settings.conf must survive stow re-run in place")
            self.assertEqual(os.lstat(hypr_entry).st_ino, hypr_entry_ino, "Valid hyprland.lua symlink must not be unlinked/recreated on re-stow")
            with open(thunar_cfg, "r", encoding="utf-8") as f:
                self.assertEqual(f.read(), "<custom-thunar/>\n", "thunar.xml must not be overwritten when xfce4 is already stowed")

            # Remove only yazi -> re-running full stow-dotfiles.sh must skip hypr and stow only yazi
            shutil.rmtree(os.path.join(fake_home, ".config/yazi"))
            r_partial = subprocess.run(["bash", os.path.join(fake_repo, "bin/stow-dotfiles.sh")], env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True)
            self.assertEqual(r_partial.returncode, 0, r_partial.stderr + r_partial.stdout)
            self.assertIn("Skipping already-stowed package(s):", r_partial.stdout)
            self.assertIn("Stowing pending package(s) into", r_partial.stdout)
            self.assertIn("yazi", r_partial.stdout.split("Stowing pending package(s)", 1)[1])
            self.assertTrue(os.path.islink(os.path.join(fake_home, ".config/yazi/theme.toml")))
            self.assertEqual(os.lstat(hypr_entry).st_ino, hypr_entry_ino)

            # Touch Plugin.cpp newer than .so with failing cmake -> must detect rebuild needed and fail cleanly!
            so_path = os.path.join(fake_repo, "dotfiles/quickshell/.config/quickshell/Launcher/HyprVibeLauncher/libhyprvibelauncher.so")
            plugin_cpp = os.path.join(fake_repo, "dotfiles/quickshell/.config/quickshell/Launcher/engine/Plugin.cpp")
            dmenu_bin = os.path.join(fake_home, ".local/bin/hyprvibe-dmenu")
            os.makedirs(os.path.dirname(dmenu_bin), exist_ok=True)
            make_exec(dmenu_bin, "#!/usr/bin/env bash\nexit 0\n")
            if os.path.exists(so_path):
                now = os.stat(so_path).st_mtime + 10
                os.utime(plugin_cpp, (now, now))
            make_exec(os.path.join(sbin, "cmake"), "#!/usr/bin/env bash\necho 'simulated cmake failure' >&2\nexit 2\n")
            env_build = os.environ.copy()
            env_build["HOME"] = fake_home
            env_build["USER_HOME"] = fake_home
            env_build["XDG_CACHE_HOME"] = os.path.join(fake_home, ".cache")
            env_build["PATH"] = f"{sbin}:{env_build.get('PATH', '')}"
            env_build.pop("HYPRVIBE_SKIP_LAUNCHER_BUILD", None)
            r3 = subprocess.run(["bash", os.path.join(fake_repo, "bin/stow-dotfiles.sh")], env=env_build, stdin=subprocess.DEVNULL, capture_output=True, text=True)
            self.assertNotEqual(r3.returncode, 0, "stow-dotfiles.sh must fail when Plugin.cpp rebuild fails!")

    def test_cpp_qmltypes_metadata_present(self):
        qmltypes_path = os.path.join(QS_DIR, "Launcher/HyprVibeLauncher/hyprvibelauncher.qmltypes")
        with open(qmltypes_path, "r", encoding="utf-8") as f:
            qmltypes = f.read()
        self.assertIn("LauncherModel", qmltypes)
        self.assertIn("SystemCore", qmltypes)

    def test_install_sh_end_to_end_orchestration_sandbox(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake_home = os.path.join(tmp, "home")
            fake_repo = os.path.join(fake_home, "hyprvibe")
            sbin = os.path.join(tmp, "sbin")
            os.makedirs(fake_home)
            os.makedirs(sbin)

            os.makedirs(os.path.join(fake_repo, "bin/lib"))
            os.makedirs(os.path.join(fake_repo, "dotfiles"))
            os.makedirs(os.path.join(fake_repo, "themes"))
            shutil.copy(os.path.join(REPO, "bin/install.sh"), os.path.join(fake_repo, "bin/install.sh"))
            shutil.copy(os.path.join(REPO, "bin/lib/common.sh"), os.path.join(fake_repo, "bin/lib/common.sh"))
            shutil.copy(os.path.join(REPO, "bin/lib/sys.sh"), os.path.join(fake_repo, "bin/lib/sys.sh"))
            shutil.copy(os.path.join(REPO, "bin/lib/hardware-detect.sh"), os.path.join(fake_repo, "bin/lib/hardware-detect.sh"))

            module_log = os.path.join(tmp, "modules.log")
            for mod in ("github-auth.sh", "install-packages.sh", "theme-assets-installer.sh", "stow-dotfiles.sh", "miscellaneous.sh"):
                make_exec(
                    os.path.join(fake_repo, "bin", mod),
                    f"#!/usr/bin/env bash\necho {mod!r} >> {module_log!r}\n",
                )
            make_exec(
                os.path.join(fake_repo, "bin/hyprvibe-theme"),
                f"#!/usr/bin/env bash\necho \"hyprvibe-theme $*\" >> {module_log!r}\n",
            )
            make_exec(os.path.join(sbin, "sudo"), "#!/usr/bin/env bash\nexit 0\n")
            make_exec(os.path.join(sbin, "hyprctl"), "#!/usr/bin/env bash\necho '[]'\n")

            subprocess.run(["git", "-C", fake_repo, "init", "-q"], check=True)
            subprocess.run(["git", "-C", fake_repo, "config", "user.email", "test@example.com"], check=True)
            subprocess.run(["git", "-C", fake_repo, "config", "user.name", "Test"], check=True)
            subprocess.run(["git", "-C", fake_repo, "add", "."], check=True)
            subprocess.run(["git", "-C", fake_repo, "commit", "-q", "-m", "init"], check=True)

            # Override git pull in sbin so no network access is needed
            make_exec(
                os.path.join(sbin, "git"),
                "#!/usr/bin/env bash\nif [[ \"$1\" == \"-C\" && \"$3\" == \"pull\" ]]; then exit 0; fi\nexec /usr/bin/git \"$@\"\n",
            )

            os_rel = os.path.join(tmp, "os-release")
            with open(os_rel, "w", encoding="utf-8") as f:
                f.write('ID=cachyos\nPRETTY_NAME="CachyOS Linux"\n')

            env = sandbox_env(
                tmp,
                home=fake_home,
                extra_path=sbin,
                extra={"HYPRVIBE_SKIP_LAUNCHER_BUILD": "1", "OS_RELEASE_FILE": os_rel},
            )

            res = subprocess.run(
                ["bash", os.path.join(fake_repo, "bin/install.sh"), "--yes"],
                env=env,
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                timeout=15,
            )
            self.assertEqual(res.returncode, 0, f"install.sh --yes failed:\n{res.stderr}\n{res.stdout}")
            self.assertIn("hyprvibe Installation Summary", res.stdout)
            self.assertIn("After Reboot Checklist", res.stdout)
            checklist_path = os.path.join(fake_home, ".local/state/hyprvibe/post-install.txt")
            self.assertTrue(os.path.isfile(checklist_path))
            with open(checklist_path, "r", encoding="utf-8") as f:
                checklist = f.read()
            self.assertIn("legacyUserProfileCustomizations.stylesheets=true", checklist)
            self.assertIn("github-auth.sh", checklist)
            with open(module_log, "r", encoding="utf-8") as f:
                ran = f.read().splitlines()
            self.assertEqual(
                ran,
                [
                    "install-packages.sh",
                    "theme-assets-installer.sh",
                    "stow-dotfiles.sh",
                    "hyprvibe-theme set monochrome",
                    "miscellaneous.sh",
                ],
            )
            self.assertTrue(os.path.isfile(os.path.join(fake_home, "hyprvibe-log.txt")))

            # Verify ~/.local/share/hyprvibe is ALSO an allowed canonical install path (while arbitrary paths fail)
            alt_home = os.path.join(tmp, "alt_home")
            alt_repo = os.path.join(alt_home, ".local/share/hyprvibe")
            os.makedirs(os.path.join(alt_repo, "bin/lib"), exist_ok=True)
            os.makedirs(os.path.join(alt_repo, "dotfiles"), exist_ok=True)
            os.makedirs(os.path.join(alt_repo, "themes"), exist_ok=True)
            shutil.copy2(os.path.join(REPO, "bin/install.sh"), os.path.join(alt_repo, "bin/install.sh"))
            shutil.copy2(os.path.join(REPO, "bin/lib/common.sh"), os.path.join(alt_repo, "bin/lib/common.sh"))
            shutil.copy2(os.path.join(REPO, "bin/lib/sys.sh"), os.path.join(alt_repo, "bin/lib/sys.sh"))
            res_alt = subprocess.run(
                ["bash", os.path.join(alt_repo, "bin/install.sh"), "--dry-run"],
                env={**env, "HOME": alt_home, "USER_HOME": alt_home, "TERM": "linux", "COLUMNS": "120"},
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertEqual(res_alt.returncode, 0, res_alt.stderr + res_alt.stdout)
            self.assertNotIn("Profile    :", res_alt.stdout)
            self.assertNotIn("Recommended (Unopinionated Core)", res_alt.stdout)
            self.assertIn("INSTALLATION PLAN (DRY RUN)", res_alt.stdout)
            res_prof = subprocess.run(
                ["bash", os.path.join(alt_repo, "bin/install.sh"), "--dry-run", "--profile", "minimal"],
                env={**env, "HOME": alt_home, "USER_HOME": alt_home, "TERM": "linux", "COLUMNS": "120"},
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertNotEqual(res_prof.returncode, 0)

            bad_repo = os.path.join(alt_home, "Downloads/hyprvibe")
            os.makedirs(os.path.join(bad_repo, "bin/lib"), exist_ok=True)
            os.makedirs(os.path.join(bad_repo, "dotfiles"), exist_ok=True)
            os.makedirs(os.path.join(bad_repo, "themes"), exist_ok=True)
            shutil.copy2(os.path.join(REPO, "bin/install.sh"), os.path.join(bad_repo, "bin/install.sh"))
            shutil.copy2(os.path.join(REPO, "bin/lib/common.sh"), os.path.join(bad_repo, "bin/lib/common.sh"))
            shutil.copy2(os.path.join(REPO, "bin/lib/sys.sh"), os.path.join(bad_repo, "bin/lib/sys.sh"))
            res_bad = subprocess.run(
                ["bash", os.path.join(bad_repo, "bin/install.sh"), "--dry-run"],
                env={**env, "HOME": alt_home, "USER_HOME": alt_home},
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertNotEqual(res_bad.returncode, 0, "Arbitrary path outside ~ or ~/.local/share must fail")

            # Verify --dry-run renders monochrome banner & summary without mutating or re-running modules
            os.remove(module_log)
            res_dry = subprocess.run(
                ["bash", os.path.join(fake_repo, "bin/install.sh"), "--dry-run"],
                env={**env, "TERM": "linux", "COLUMNS": "120"},
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertEqual(res_dry.returncode, 0, res_dry.stderr + res_dry.stdout)
            self.assertIn("HYPRVIBE PRE-FLIGHT SUMMARY", res_dry.stdout)
            self.assertIn("INSTALLATION PLAN (DRY RUN)", res_dry.stdout)
            self.assertFalse(os.path.exists(module_log), "--dry-run must not execute install modules")

            # Verify vanilla Arch Linux is accepted and --resume skips checkpointed steps
            arch_rel = os.path.join(tmp, "os-release-arch")
            with open(arch_rel, "w", encoding="utf-8") as f:
                f.write('ID=arch\nPRETTY_NAME="Arch Linux"\n')
            state_dir = os.path.join(fake_home, ".local/state/hyprvibe")
            os.makedirs(state_dir, exist_ok=True)
            with open(os.path.join(state_dir, "install.state"), "w", encoding="utf-8") as f:
                f.write("step1_github_auth\nstep2_packages\n")
            env_arch = {**env, "OS_RELEASE_FILE": arch_rel, "XDG_STATE_HOME": os.path.join(fake_home, ".local/state")}
            res_arch = subprocess.run(
                ["bash", os.path.join(fake_repo, "bin/install.sh"), "--yes", "--resume"],
                env=env_arch,
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                timeout=15,
            )
            self.assertEqual(res_arch.returncode, 0, res_arch.stderr + res_arch.stdout)
            self.assertIn("Arch Linux [arch]", res_arch.stdout)
            with open(module_log, "r", encoding="utf-8") as f:
                resumed_ran = f.read().splitlines()
            self.assertNotIn("github-auth.sh", resumed_ran)
            self.assertNotIn("install-packages.sh", resumed_ran)
            self.assertIn("stow-dotfiles.sh", resumed_ran)

            # Verify non-Arch distros are rejected cleanly
            ubuntu_rel = os.path.join(tmp, "os-release-ubuntu")
            with open(ubuntu_rel, "w", encoding="utf-8") as f:
                f.write('ID=ubuntu\nPRETTY_NAME="Ubuntu 24.04"\n')
            res_bad = subprocess.run(
                ["bash", os.path.join(fake_repo, "bin/install.sh"), "--dry-run"],
                env={**env, "OS_RELEASE_FILE": ubuntu_rel},
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertNotEqual(res_bad.returncode, 0)
            self.assertIn("Unsupported distribution", res_bad.stderr)

    def test_install_packages_arch_drops_cachyos_and_routes_aur(self):
        with tempfile.TemporaryDirectory() as tmp:
            arch_rel = os.path.join(tmp, "os-release")
            with open(arch_rel, "w", encoding="utf-8") as f:
                f.write('ID=arch\nPRETTY_NAME="Arch Linux"\n')
            sbin = os.path.join(tmp, "sbin")
            os.makedirs(sbin)
            # Mock pacman -Slq returning only vanilla Arch repo packages (excluding edid-decode & mpdris2-git)
            make_exec(
                os.path.join(sbin, "pacman"),
                "#!/usr/bin/env bash\nif [[ \"$1\" == \"-Slq\" ]]; then printf 'hyprland\\nfoot\\nquickshell\\n'; exit 0; fi\nexit 0\n",
            )
            script = f"""
                set -euo pipefail
                export PATH="{sbin}:$PATH"
                export OS_RELEASE_FILE="{arch_rel}"
                source "{os.path.join(REPO, 'bin/install-packages.sh')}"
                detect_package_profile
                PACMAN_PKGS=(hyprland foot cachyos-settings linux-cachyos chwd aur-only-sample-pkg mpdris2-git yay)
                YAY_PKGS=(xcursor-simp1e)
                filter_packages_for_hardware
                route_non_repo_packages_to_aur
                printf 'PROFILE=%s\\n' "$PACKAGE_PROFILE"
                printf 'PAC=%s\\n' "${{PACMAN_PKGS[*]}}"
                printf 'YAY=%s\\n' "${{YAY_PKGS[*]}}"
            """
            res = subprocess.run(["bash", "-c", script], capture_output=True, text=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            self.assertIn("PROFILE=arch", res.stdout)
            pac_line = next(ln for ln in res.stdout.splitlines() if ln.startswith("PAC="))
            yay_line = next(ln for ln in res.stdout.splitlines() if ln.startswith("YAY="))
            for bad in ("cachyos-settings", "linux-cachyos", "chwd", "yay"):
                self.assertNotIn(bad, pac_line)
                self.assertNotIn(bad, yay_line)
            self.assertIn("hyprland", pac_line)
            self.assertIn("aur-only-sample-pkg", yay_line)
            self.assertIn("mpdris2-git", yay_line)

    def test_install_packages_cachyos_drops_gamemode_arch_keeps_it(self):
        with tempfile.TemporaryDirectory() as tmp:
            for profile, expect_kept in (("cachyos", False), ("arch", True)):
                rel = os.path.join(tmp, f"os-release-{profile}")
                with open(rel, "w", encoding="utf-8") as f:
                    f.write(f'ID={profile}\nPRETTY_NAME="{profile}"\n')
                script = f"""
                    set -euo pipefail
                    export OS_RELEASE_FILE="{rel}"
                    source "{os.path.join(REPO, 'bin/install-packages.sh')}"
                    detect_package_profile
                    set_package_files
                    PACMAN_PKGS=()
                    YAY_PKGS=()
                    load_packages "$PACMAN_LIST" PACMAN_PKGS
                    filter_packages_for_hardware
                    printf 'PAC=%s\\n' "${{PACMAN_PKGS[*]}}"
                """
                res = subprocess.run(["bash", "-c", script], capture_output=True, text=True, timeout=10)
                self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
                pac_tokens = next(ln for ln in res.stdout.splitlines() if ln.startswith("PAC="))[4:].split()
                self.assertIn("hyprland", pac_tokens)
                if expect_kept:
                    self.assertIn("gamemode", pac_tokens)
                    self.assertIn("lib32-gamemode", pac_tokens)
                    self.assertNotIn("cachyos-settings", pac_tokens)
                else:
                    self.assertNotIn("gamemode", pac_tokens)
                    self.assertNotIn("lib32-gamemode", pac_tokens)
                    self.assertIn("cachyos-settings", pac_tokens)

    def test_settings_service_global_scope_transitions(self):
        if shutil.which("quickshell") is None:
            self.skipTest("quickshell not installed")
        with tempfile.TemporaryDirectory() as tmp:
            home, qs_dir, env = make_qs_sandbox(tmp, theme="monochrome")
            ov_dir = os.path.join(home, ".config/hyprvibe/theme-overrides")
            scope_file = os.path.join(home, ".config/hyprvibe/theme-scope.toml")
            gov_dir = os.path.join(home, ".config/hyprvibe/global-overrides")
            os.makedirs(os.path.join(ov_dir, "everforest"))
            os.makedirs(os.path.join(ov_dir, "monochrome"))

            # Seed live-like overrides: everforest has fonts + bar.transparent=true; monochrome has fonts
            with open(os.path.join(ov_dir, "everforest", "fonts.toml"), "w", encoding="utf-8") as f:
                f.write('[roles]\nbody = "Oxanium"\n')
            with open(os.path.join(ov_dir, "everforest", "theme.toml"), "w", encoding="utf-8") as f:
                f.write("[bar]\ntransparent = true\n")
            with open(os.path.join(ov_dir, "monochrome", "fonts.toml"), "w", encoding="utf-8") as f:
                f.write('[roles]\nbody = "Oxanium"\n')

            # Stub hyprvibe-theme CLI so applyPendingChanges completes cleanly offline
            cli_path = os.path.join(home, ".local/bin/hyprvibe-theme")
            make_exec(cli_path, "#!/usr/bin/env bash\nexit 0\n")

            env.update({
                "HYPRVIBE_THEME_OVERRIDES_DIR": ov_dir,
                "HYPRVIBE_THEME_SCOPE_FILE": scope_file,
                "HYPRVIBE_GLOBAL_OVERRIDES_DIR": gov_dir,
            })

            res = run_qs_probe(
                qs_dir,
                env,
                "shell.qml",
                """
                import QtQuick
                import Quickshell
                import qs.Backend.Services

                ShellRoot {
                  property int phase: 0
                  property var results: ({})

                  function fail(msg) {
                    console.log("SCOPE_TEST_FAIL=" + msg)
                    Qt.exit(1)
                  }

                  Timer {
                    interval: 120
                    repeat: true
                    running: true
                    onTriggered: {
                      if (phase === 0) {
                        SettingsService.refreshEnvironment()
                        SettingsService.setTargetScope("monochrome")
                        SettingsService.enterSection("theme_fonts")
                        if (SettingsService.activeSectionIsGlobal) { fail("expected initial per-theme"); return }

                        // 0. Unsaved OFF -> ON -> OFF on inactive iron-man must NOT jump targetScope to monochrome
                        SettingsService.setTargetScope("iron-man")
                        SettingsService.enableGlobalForSection("theme_fonts")
                        SettingsService.disableGlobalForSection("theme_fonts")
                        if (SettingsService.targetScope !== "iron-man") {
                          fail("expected targetScope to remain iron-man after unsaved OFF->ON->OFF, got " + SettingsService.targetScope)
                          return
                        }
                        if (SettingsService.activeSectionIsGlobal) { fail("expected per-theme after unsaved cancel"); return }
                        if (SettingsService.sectionDraftDirty("theme_fonts")) { fail("expected clean draft after unsaved OFF->ON->OFF"); return }
                        SettingsService.setTargetScope("monochrome")

                        // 1. Toggle OFF -> ON, save, verify pending tabScope, revert, verify clean undo
                        SettingsService.enableGlobalForSection("theme_fonts")
                        if (!SettingsService.sectionDraftDirty("theme_fonts")) { fail("expected dirty after enable"); return }
                        SettingsService.saveSectionDraft("theme_fonts")
                        var scopeItem = null
                        for (var i = 0; i < SettingsService.pendingItems.length; i++) {
                          if (SettingsService.pendingItems[i].kind === "tabScope") scopeItem = SettingsService.pendingItems[i]
                        }
                        if (!scopeItem) { fail("missing tabScope pending item"); return }
                        SettingsService.revertPendingItem(scopeItem)
                        if (SettingsService.hasPendingChanges) { fail("expected no pending after revert tabScope"); return }

                        // 2. Toggle OFF -> ON, save, apply
                        SettingsService.enableGlobalForSection("theme_fonts")
                        SettingsService.saveSectionDraft("theme_fonts")
                        SettingsService.applyPendingChanges()
                        phase = 1
                        return
                      }
                      if (phase === 1) {
                        if (SettingsService.applying) return
                        if (SettingsService.applyError !== "") { fail("apply1 error: " + SettingsService.applyError); return }
                        if (!SettingsService.isTabGlobal("theme_fonts")) { fail("fonts should be global after apply1"); return }

                        // 3. Toggle ON -> OFF, change body font on monochrome only, save
                        SettingsService.disableGlobalForSection("theme_fonts")
                        SettingsService.setDraftThemeFont("roles.body", "Hack")
                        SettingsService.saveSectionDraft("theme_fonts")

                        // 3a. Reverting only monochrome's roles.body while keeping ON -> OFF must restore Oxanium (not factory default)
                        var fontItem = null
                        for (var j = 0; j < SettingsService.pendingItems.length; j++) {
                          var cand = SettingsService.pendingItems[j]
                          if (cand.kind === "themeFont" && cand.themeName === "monochrome" && cand.key === "roles.body") {
                            fontItem = cand
                            break
                          }
                        }
                        if (!fontItem) { fail("missing monochrome roles.body pending item"); return }
                        SettingsService.revertPendingItem(fontItem)
                        if (SettingsService.draftThemeFonts["roles.body"] !== "Oxanium") {
                          fail("expected Oxanium after revert during ON->OFF, got " + SettingsService.draftThemeFonts["roles.body"])
                          return
                        }
                        var hasFontsScope = false
                        for (var k = 0; k < SettingsService.pendingItems.length; k++) {
                          var pItem = SettingsService.pendingItems[k]
                          if (pItem.kind === "tabScope" && pItem.tab === "fonts") hasFontsScope = true
                          if (pItem.kind === "themeFont" && pItem.themeName === "monochrome" && pItem.key === "roles.body") {
                            fail("monochrome roles.body should no longer be pending after revert")
                            return
                          }
                        }
                        if (!hasFontsScope) { fail("fonts tabScope should remain pending after reverting font item"); return }

                        // 3b. Re-apply Hack edit on monochrome and apply
                        SettingsService.setDraftThemeFont("roles.body", "Hack")
                        SettingsService.saveSectionDraft("theme_fonts")
                        SettingsService.applyPendingChanges()
                        phase = 2
                        return
                      }
                      if (phase === 2) {
                        if (SettingsService.applying) return
                        if (SettingsService.applyError !== "") { fail("apply2 error: " + SettingsService.applyError); return }
                        if (SettingsService.isTabGlobal("theme_fonts")) { fail("fonts should be per-theme after apply2"); return }

                        // 4. stageResetAllDefaults + discardAllPending leaves committed state clean
                        SettingsService.stageResetAllDefaults()
                        if (!SettingsService.hasPendingChanges) { fail("expected pending after reset all"); return }
                        SettingsService.discardAllPending()
                        if (SettingsService.hasPendingChanges) { fail("expected clean after discard all"); return }
                        console.log("SCOPE_TEST_OK=1")
                        Qt.quit()
                      }
                    }
                  }
                }
                """,
                timeout=20,
            )
            self.assertEqual(res.returncode, 0, f"QML scope test failed:\n{res.stdout}\n{res.stderr}")
            self.assertIn("SCOPE_TEST_OK=1", res.stdout + res.stderr)

            # After phase 2 (ON -> OFF with monochrome changed to Hack):
            # - theme-scope.toml removed (all per-theme)
            # - global-overrides/fonts.toml removed
            # - everforest/theme.toml (bar.transparent = true) preserved untouched!
            # - monochrome/fonts.toml has Hack
            # - iron-man/fonts.toml base IS Oxanium, so stripped
            self.assertFalse(os.path.exists(scope_file), "theme-scope.toml should be deleted when all per-theme")
            self.assertFalse(os.path.exists(os.path.join(gov_dir, "fonts.toml")))
            self.assertTrue(os.path.isfile(os.path.join(ov_dir, "everforest", "theme.toml")))
            with open(os.path.join(ov_dir, "monochrome", "fonts.toml"), "r", encoding="utf-8") as f:
                self.assertIn('body = "Hack"', f.read())
            # everforest still has Oxanium explicitly materialized (its base is JetBrainsMono)
            with open(os.path.join(ov_dir, "everforest", "fonts.toml"), "r", encoding="utf-8") as f:
                self.assertIn('body = "Oxanium"', f.read())

    def test_quickshell_stage_a_ui_primitives_and_services_behavior(self):
        if shutil.which("quickshell") is None:
            self.skipTest("quickshell not installed")

        # Structural zero-timer / single-clock verification on services
        with open(os.path.join(QS_DIR, "Backend/Services/PowerService.qml"), "r", encoding="utf-8") as f:
            power_qml = f.read()
        self.assertEqual(re.findall(r"\bTimer\s*\{", power_qml), [], "PowerService.qml must be event-driven with zero Timers")

        with open(os.path.join(QS_DIR, "Backend/Services/TelemetryService.qml"), "r", encoding="utf-8") as f:
            tele_qml = f.read()
        repeating_timers = re.findall(r"property\s+Timer\s+(\w+)\s*:\s*Timer\s*\{[^}]*repeat\s*:\s*true", tele_qml, flags=re.S)
        self.assertEqual(repeating_timers, ["masterPollTimer"], f"Expected single aligned repeating masterPollTimer, got {repeating_timers}")

        with tempfile.TemporaryDirectory() as tmp:
            _, qs_dir, env = make_qs_sandbox(tmp)
            res = run_qs_probe(
                qs_dir,
                env,
                "_stage_a_ui_probe.qml",
                """
                import QtQuick
                import Quickshell
                import qs.Backend.Config
                import qs.Backend.Services
                import qs.Frontend.Ui
                import qs.Frontend.Settings
                import qs.Frontend.Bar.Widgets
                import qs.Frontend.Screensaver

                ShellRoot {
                  property var sliderMoved: []
                  property var sliderReleased: []
                  property var settingCommitted: []

                  QtObject {
                    id: mockBarH
                    property bool vertical: false
                    property int barSize: 32
                    property bool effectsSuspended: false
                    property string monoFontFamily: "JetBrainsMono Nerd Font"
                    property color foreground: "#ffffff"
                    property color background: "#000000"
                    property color accent: "#aaaaaa"
                  }

                  QtObject {
                    id: mockBarV
                    property bool vertical: true
                    property int barSize: 32
                    property bool effectsSuspended: false
                    property string monoFontFamily: "JetBrainsMono Nerd Font"
                    property color foreground: "#ffffff"
                    property color background: "#000000"
                    property color accent: "#aaaaaa"
                  }

                  Item {
                    width: 600
                    height: 400

                    BorderSurface { id: bs0; width: 40; height: 40; radius: 0; roundingPower: 4.0; borderSpec: Border.flat("#ffffff", 1) }
                    BorderSurface { id: bs3; width: 40; height: 40; radius: 3; roundingPower: 4.0; borderSpec: Border.flat("#ffffff", 1) }
                    BorderSurface { id: bs39; width: 40; height: 40; radius: 3.9; roundingPower: 4.0; borderSpec: Border.flat("#ffffff", 1) }
                    BorderSurface { id: bs4; width: 40; height: 40; radius: 4; roundingPower: 4.0; borderSpec: Border.flat("#ffffff", 1) }
                    BorderSurface { id: bsCirc; width: 40; height: 40; radius: 10; roundingPower: 2.0; borderSpec: Border.flat("#ffffff", 1) }

                    PanelSlider {
                      id: pSlider
                      width: 200
                      minimum: 0
                      maximum: 10
                      step: 2
                      value: 4
                      onMoved: function(v) { sliderMoved.push(v) }
                      onReleased: function(v) {
                        sliderReleased.push(v)
                        pSlider.value = v
                      }
                    }

                    SettingSlider {
                      id: sSlider
                      width: 400
                      label: "Scale"
                      minimum: 0
                      maximum: 100
                      step: 5
                      value: 20
                      onMovedValue: function(v) {
                        settingCommitted.push(v)
                        sSlider.value = v
                      }
                    }

                    Button { id: iconBtn; iconText: "󰑓"; text: ""; iconButtonSize: 28 }
                    Button { id: hoverIconBtn; iconText: "󰑓"; text: ""; borderHoverOnly: true }
                    TextField { id: tf; width: 200; height: 32 }
                    MarqueeButton { id: mqShort; width: 260; height: 28; text: "Hi" }
                    MarqueeButton { id: mqLong; width: 40; height: 28; text: "Very Long Scrolling Track Title Name" }
                    Cpu { id: cpuH; bar: mockBarH }
                    Cpu { id: cpuV; bar: mockBarV }
                    Memory { id: memH; bar: mockBarH }
                    Memory { id: memV; bar: mockBarV }
                    ScreensaverOverlay { id: ssOv; suppressExternalCommands: true }
                  }

                  function findFirstChild(item, pred) {
                    if (!item) return null
                    if (pred(item)) return item
                    var kids = item.children || []
                    for (var i = 0; i < kids.length; i++) {
                      var hit = findFirstChild(kids[i], pred)
                      if (hit) return hit
                    }
                    return null
                  }

                  Timer {
                    interval: 80
                    running: true
                    repeat: false
                    onTriggered: {
                      var out = {}

                      // 1. Border.none() deep freeze + singleton identity
                      var n1 = Border.none()
                      var n2 = Border.none()
                      var mutateThrew = false
                      try {
                        (function() {
                          "use strict"
                          n1.color = "#ff0000"
                        })()
                      } catch (e) {
                        mutateThrew = true
                      }
                      out.borderNoneSame = (n1 === n2)
                      out.borderNoneFrozen = Object.isFrozen(n1)
                        && Object.isFrozen(n1.widths)
                        && Object.isFrozen(n1.gradient)
                        && Object.isFrozen(n1.gradient.colors)
                        && n1.color === "transparent"
                      out.borderNoneMutateThrew = mutateThrew

                      // 2. BorderSurface.usesSquircle threshold (radius < 4 vs >= 4, power > 2.05)
                      out.squircle0 = bs0.usesSquircle
                      out.squircle3 = bs3.usesSquircle
                      out.squircle39 = bs39.usesSquircle
                      out.squircle4 = bs4.usesSquircle
                      out.squircleCirc = bsCirc.usesSquircle

                      // 3. PanelSlider.stepBy + SettingSlider commit-on-release
                      pSlider.stepBy(1)
                      pSlider.stepBy(-1)
                      pSlider.value = 10
                      pSlider.stepBy(1) // clamped at maximum -> no emit
                      out.sliderMoved = sliderMoved
                      out.sliderReleased = sliderReleased

                      var innerSlider = findFirstChild(sSlider, function(c) { return typeof c.stepBy === "function" })
                      out.hasInnerSlider = !!innerSlider
                      if (innerSlider) {
                        innerSlider.moved(45) // drag tick alone must NOT commit
                        out.commitAfterDragTick = settingCommitted.length
                        innerSlider.stepBy(1) // release commits
                        out.commitAfterRelease = settingCommitted.slice()
                      }

                      // 4. Button icon-only & borderHoverOnly
                      out.iconBtnSquare = (iconBtn.implicitWidth === 28 && iconBtn.implicitHeight === 28 && iconBtn._iconOnly === true)
                      out.hoverIdleNone = (hoverIconBtn.borderSpec === Border.none())
                      hoverIconBtn.hasCursor = true
                      out.hoverHotWidth = Border.uniformWidth(hoverIconBtn.borderSpec)
                      hoverIconBtn.enabled = false
                      out.hoverDisabledHot = hoverIconBtn.hot
                      out.hoverDisabledNone = (hoverIconBtn.borderSpec === Border.none())

                      // 5. TextField transparent bg, MarqueeButton layer.enabled, Cpu/Memory leadingComponent
                      out.textFieldTransparent = !!(tf.background && tf.background.color.a === 0)
                      var mqShortTrack = findFirstChild(mqShort, function(c) { return c.layer && c.layer.smooth === true })
                      var mqLongTrack = findFirstChild(mqLong, function(c) { return c.layer && c.layer.smooth === true })
                      out.mqShortLayer = !!(mqShortTrack && mqShortTrack.layer.enabled)
                      out.mqLongScroll = mqLong.shouldScroll
                      out.mqLongLayer = !!(mqLongTrack && mqLongTrack.layer.enabled)
                      mqLong.suspended = true
                      out.mqSuspendedLayer = !!(mqLongTrack && mqLongTrack.layer.enabled)

                      var cpuBtnH = findFirstChild(cpuH, function(c) { return c.hasOwnProperty("leadingComponent") })
                      var cpuBtnV = findFirstChild(cpuV, function(c) { return c.hasOwnProperty("leadingComponent") })
                      var memBtnH = findFirstChild(memH, function(c) { return c.hasOwnProperty("leadingComponent") })
                      var memBtnV = findFirstChild(memV, function(c) { return c.hasOwnProperty("leadingComponent") })
                      out.cpuHHasLeading = !!(cpuBtnH && cpuBtnH.leadingComponent)
                      out.cpuVHasLeading = !!(cpuBtnV && cpuBtnV.leadingComponent)
                      out.memHHasLeading = !!(memBtnH && memBtnH.leadingComponent)
                      out.memVHasLeading = !!(memBtnV && memBtnV.leadingComponent)

                      // 6. PowerService bridge & TelemetryService masterPollTimer
                      var batLow = PowerService.evaluateBatteryAlert(true, true, 30, false, false)
                      out.powerAlertLevel = batLow && batLow.alert ? batLow.alert.level : ""
                      out.teleInterval = TelemetryService.masterPollTimer ? TelemetryService.masterPollTimer.interval : -1
                      out.teleRepeat = TelemetryService.masterPollTimer ? TelemetryService.masterPollTimer.repeat : false

                      // 7. ScreensaverOverlay behavioral lifecycle
                      out.ssIdleOpen = ssOv.open
                      out.ssIdleLoaded = ssOv.loaded
                      out.ssOpenRc = ssOv.openScreensaver(true)
                      out.ssOpened = ssOv.open && ssOv.loaded
                      var rev0 = ssOv.frameRevision
                      ssOv.advanceFrame(0.016, 1.0) // first frame skipped cleanly
                      ssOv.advanceFrame(0.016, 1.0)
                      out.ssFrameAdvanced = ssOv.frameRevision > rev0
                      ssOv.polkitActive = true
                      out.ssClosedOnPolkit = !ssOv.open && !ssOv.loaded

                      console.log("STAGE_A_UI=" + JSON.stringify(out))
                      Qt.quit()
                    }
                  }
                }
                """,
                timeout=15,
            )
            combined = res.stdout + "\n" + res.stderr
            self.assertNotIn("TypeError", combined, f"Unexpected QML TypeError:\n{combined}")
            self.assertNotIn("ReferenceError", combined, f"Unexpected QML ReferenceError:\n{combined}")
            m = re.search(r"STAGE_A_UI=(\{.*\})", combined)
            self.assertIsNotNone(m, f"Stage A UI probe failed:\n{combined}")
            d = json.loads(m.group(1))

            self.assertTrue(d["borderNoneSame"], "Border.none() must return stable singleton reference")
            self.assertTrue(d["borderNoneFrozen"], "Border.none() must be deeply frozen")
            self.assertTrue(d["borderNoneMutateThrew"], "Mutating Border.none() in strict mode must throw")

            self.assertFalse(d["squircle0"])
            self.assertFalse(d["squircle3"])
            self.assertFalse(d["squircle39"])
            self.assertTrue(d["squircle4"])
            self.assertFalse(d["squircleCirc"])

            self.assertEqual(d["sliderMoved"], [6, 4])
            self.assertEqual(d["sliderReleased"], [6, 4])
            self.assertTrue(d["hasInnerSlider"])
            self.assertEqual(d["commitAfterDragTick"], 0, "SettingSlider must NOT commit during drag moved ticks")
            self.assertEqual(d["commitAfterRelease"], [25], "SettingSlider must commit on slider release/stepBy")

            self.assertTrue(d["iconBtnSquare"])
            self.assertTrue(d["hoverIdleNone"])
            self.assertEqual(d["hoverHotWidth"], 1)
            self.assertFalse(d["hoverDisabledHot"])
            self.assertTrue(d["hoverDisabledNone"])

            self.assertTrue(d["textFieldTransparent"])
            self.assertFalse(d["mqShortLayer"])
            self.assertTrue(d["mqLongScroll"])
            self.assertTrue(d["mqLongLayer"])
            self.assertFalse(d["mqSuspendedLayer"])

            self.assertTrue(d["cpuHHasLeading"])
            self.assertFalse(d["cpuVHasLeading"])
            self.assertTrue(d["memHHasLeading"])
            self.assertFalse(d["memVHasLeading"])

            self.assertEqual(d["powerAlertLevel"], "low")
            self.assertEqual(d["teleInterval"], 2000)
            self.assertTrue(d["teleRepeat"])

            self.assertFalse(d["ssIdleOpen"])
            self.assertFalse(d["ssIdleLoaded"])
            self.assertEqual(d["ssOpenRc"], "opened")
            self.assertTrue(d["ssOpened"])
            self.assertTrue(d["ssFrameAdvanced"])
            self.assertTrue(d["ssClosedOnPolkit"])

    def test_launcher_view_preview_debounce_and_has_query(self):
        if shutil.which("quickshell") is None:
            self.skipTest("quickshell not installed")

        with tempfile.TemporaryDirectory() as tmp:
            _, qs_dir, env = make_qs_sandbox(tmp)
            res = run_qs_probe(
                qs_dir,
                env,
                "_launcher_debounce_probe.qml",
                """
                import QtQuick
                import Quickshell
                import HyprVibeLauncher
                import "Launcher"

                ShellRoot {
                  property var out: ({})

                  LauncherModel { id: lm }

                  Item {
                    width: 600
                    height: 600
                    LauncherView {
                      id: lv
                      model: lm
                      renderItemFontPreview: true
                      showFooter: true
                    }
                  }

                  Timer {
                    id: step1
                    interval: 40
                    running: true
                    repeat: false
                    onTriggered: {
                      lm.loadItems([
                        { label: "Font Alpha", actionValue: "FontA", subtext: "Mono", icon: "" },
                        { label: "Font Beta", actionValue: "FontB", subtext: "Sans", icon: "" },
                        { label: "Font Gamma", actionValue: "FontC", subtext: "Serif", icon: "" }
                      ])
                      // Verify hasQuery trims whitespace
                      lm.query = ""
                      out.hasQueryEmpty = lv.hasQuery
                      lm.query = "   "
                      out.hasQuerySpaces = lv.hasQuery
                      lm.query = "Font"
                      out.hasQueryText = lv.hasQuery
                      lm.query = ""

                      lv.selectedRow = 0
                      lv.prepareOpen()
                      out.afterPrepareOpen = lv.focusedPreviewAction

                      // Rapid selection changes must debounce (stay on FontA synchronously, coalesce to FontC after 45ms)
                      lv.selectedRow = 1
                      lv.selectedRow = 2
                      out.rawImmediately = lv.rawPreviewAction
                      out.focusedImmediately = lv.focusedPreviewAction
                      step2.start()
                    }
                  }

                  Timer {
                    id: step2
                    interval: 90
                    running: false
                    repeat: false
                    onTriggered: {
                      out.focusedAfterDebounce = lv.focusedPreviewAction

                      // Filtering to 0 items must clear focusedPreviewAction immediately (no 45ms wait)
                      lm.query = "zzz_no_match_zzz"
                      out.focusedAfterEmpty = lv.focusedPreviewAction

                      console.log("LAUNCHER_PROBE=" + JSON.stringify(out))
                      Qt.quit()
                    }
                  }
                }
                """,
                timeout=12,
            )
            combined = res.stdout + "\n" + res.stderr
            self.assertNotIn("TypeError", combined, f"Unexpected QML TypeError:\n{combined}")
            self.assertNotIn("ReferenceError", combined, f"Unexpected QML ReferenceError:\n{combined}")
            m = re.search(r"LAUNCHER_PROBE=(\{.*\})", combined)
            self.assertIsNotNone(m, f"LauncherView probe failed:\n{combined}")
            d = json.loads(m.group(1))

            self.assertFalse(d["hasQueryEmpty"])
            self.assertFalse(d["hasQuerySpaces"])
            self.assertTrue(d["hasQueryText"])
            self.assertEqual(d["afterPrepareOpen"], "FontA")
            self.assertEqual(d["rawImmediately"], "FontC")
            self.assertEqual(d["focusedImmediately"], "FontA", "Rapid selection change must be debounced (45ms)")
            self.assertEqual(d["focusedAfterDebounce"], "FontC", "Debounced preview must coalesce to latest selection")
            self.assertEqual(d["focusedAfterEmpty"], "", "Empty match set must flush preview immediately to empty")

    def test_stage_c_declarative_sections_pickers_tokens_and_services(self):
        if shutil.which("quickshell") is None:
            self.skipTest("quickshell not installed")

        # GlitchBus must retain compositor refresh triggers for movewindowv2/closewindow/destroywindow
        with open(os.path.join(QS_DIR, "Frontend/Ui/GlitchBus.qml"), "r", encoding="utf-8") as f:
            glitch_qml = f.read()
        for ev in ("movewindowv2", "closewindow", "destroywindow"):
            self.assertIn(f'"{ev}"', glitch_qml, f"GlitchBus.qml must retain {ev} refresh trigger")

        # LauncherHost.qml uses PanelWindow (Wayland-only); verify picker registry & lifecycle contract statically
        with open(os.path.join(QS_DIR, "Launcher/LauncherHost.qml"), "r", encoding="utf-8") as f:
            lh_qml = f.read()
        for kind in ("fonts:", "icons:", "cursors:"):
            self.assertIn(kind, lh_qml, f"LauncherHost.pickerDescriptors missing {kind}")
        for snippet in (
            'r.renderItemFontPreview = (r.presetName === "fonts")',
            'r.renderItemIconPreview = (r.presetName === "icons")',
            'r.renderItemCursorPreview = (r.presetName === "cursors")',
            "root.activePicker = k",
            "SettingsService.activePicker = k",
            "root._clearPickerState()",
            "if (typeof pickCb === \"function\")",
            "pickCb(actionValue)",
        ):
            self.assertIn(snippet, lh_qml, f"LauncherHost.qml missing picker contract: {snippet}")

        with tempfile.TemporaryDirectory() as tmp:
            _, qs_dir, env = make_qs_sandbox(
                tmp,
                extra_shell_toml='[edge]\nempty = ""\nws = "   "\nfallback = 1.25\n',
            )
            res = run_qs_probe(
                qs_dir,
                env,
                "_stage_c_probe.qml",
                """
                import QtQuick
                import Quickshell
                import qs.Backend.Config
                import qs.Backend.Services
                import qs.Frontend.Styles
                import qs.Frontend.Ui
                import qs.Frontend.Settings.Sections
                import "Launcher/PickerCatalog.js" as PickerCatalog

                ShellRoot {
                  property int pcAcquiredCount: 0
                  property int pcReleasedAllCount: 0
                  property int scRestarts: 0
                  property int scFinishes: 0
                  property var out: ({})

                  PanelConsumer {
                    id: pc
                    onAcquired: pcAcquiredCount += 1
                    onReleasedAll: pcReleasedAllCount += 1
                  }

                  ScanCycle {
                    id: sc
                    restartInterval: 35
                    duration: 130
                    onRestartRequested: scRestarts += 1
                    onFinished: scFinishes += 1
                  }

                  Item {
                    width: 640
                    height: 800
                    DeclarativeSection { id: secSaver; sectionId: "global_screensaver"; width: 600 }
                    DeclarativeSection { id: secSurf; sectionId: "theme_surfaces"; width: 600 }
                    DeclarativeSection { id: secHypr; sectionId: "theme_hyprland"; width: 600 }
                    ThemeFontsSection { id: secFonts; width: 600 }
                  }

                  function countByCheck(root, pred) {
                    var n = 0
                    function walk(item) {
                      if (!item) return
                      if (pred(item)) n += 1
                      var kids = item.children || []
                      for (var i = 0; i < kids.length; i++) walk(kids[i])
                      var rkids = item.resources || []
                      for (var j = 0; j < rkids.length; j++) walk(rkids[j])
                    }
                    walk(root)
                    return n
                  }

                  function sectionCounts(sec) {
                    return {
                      sliders: countByCheck(sec, function(o) { return o.toString().indexOf("SettingSlider") === 0 }),
                      toggles: countByCheck(sec, function(o) { return o.toString().indexOf("SettingToggle") === 0 }),
                      choices: countByCheck(sec, function(o) { return o.toString().indexOf("SettingChoices") === 0 }),
                      pickers: countByCheck(sec, function(o) { return o.toString().indexOf("SettingFontPicker") === 0 })
                    }
                  }

                  function near(a, b) {
                    return Math.abs(Number(a) - Number(b)) < 0.01
                  }

                  function colorMatches(c, r, g, b, a) {
                    return !!c && c.r !== undefined && near(c.r, r) && near(c.g, g) && near(c.b, b) && near(c.a, a)
                  }

                  Timer {
                    id: t1
                    interval: 120
                    running: true
                    repeat: false
                    onTriggered: {
                      // 1. DeclarativeSection + ThemeFontsSection control counts
                      out.secSaver = sectionCounts(secSaver)
                      out.secSurf = sectionCounts(secSurf)
                      out.secHypr = sectionCounts(secHypr)
                      out.secFonts = sectionCounts(secFonts)

                      // 2. ThemeStore.resolveColor B-20 + valReal skipping empty/whitespace
                      var cHex8 = ThemeStore.resolveColor("#11223380", "#000000", 1)
                      var cRgba = ThemeStore.resolveColor("rgba(11223380)", "#000000", 1)
                      var c0x = ThemeStore.resolveColor("0x80112233", "#000000", 1)
                      var cObj = ThemeStore.resolveColor(Qt.rgba(0.1, 0.2, 0.3, 0.5), "#000000", 1)
                      var cRoleFg = ThemeStore.resolveColor("foreground", "#000000", 1)
                      var cRoleAcc = ThemeStore.resolveColor("accent", "#000000", 0.5)
                      var cTrans = ThemeStore.resolveColor("transparent", "#ffffff", 1)
                      out.hex8Ok = colorMatches(cHex8, 0x11/255, 0x22/255, 0x33/255, 0x80/255)
                      out.rgbaOk = colorMatches(cRgba, 0x11/255, 0x22/255, 0x33/255, 0x80/255)
                      out.oxOk = colorMatches(c0x, 0x11/255, 0x22/255, 0x33/255, 0x80/255)
                      out.objOk = colorMatches(cObj, 0.1, 0.2, 0.3, 0.5)
                      out.roleFgOk = colorMatches(cRoleFg, ThemeStore.foreground.r, ThemeStore.foreground.g, ThemeStore.foreground.b, 1)
                      out.roleAccOk = colorMatches(cRoleAcc, ThemeStore.accent.r, ThemeStore.accent.g, ThemeStore.accent.b, 0.5)
                      out.transOk = colorMatches(cTrans, 0, 0, 0, 0)
                      out.valRealSkipped = ThemeStore.valReal(["edge.empty", "edge.ws", "edge.fallback"], -1)

                      // 3. GlitchBus / TelemetryService fullscreen single source of truth
                      out.fsSame = (GlitchBus.allMonitorsFullscreen === TelemetryService.allMonitorsFullscreen)

                      // 4. PanelConsumer multi-acquire/release + idempotent release at 0
                      pc.release()
                      var initOk = (pc.count === 0 && !pc.open && pcReleasedAllCount === 0)
                      pc.acquire()
                      pc.acquire()
                      var twoOk = (pc.count === 2 && pc.open && pcAcquiredCount === 2 && pcReleasedAllCount === 0)
                      pc.release()
                      var oneOk = (pc.count === 1 && pc.open && pcReleasedAllCount === 0)
                      pc.release()
                      pc.release()
                      out.pcOk = initOk && twoOk && oneOk && pc.count === 0 && !pc.open && pcReleasedAllCount === 1

                      // 5. Picker preset resolution + SettingsService.activePicker round-trip (PanelWindow requires Wayland)
                      var pFonts = LauncherStyle.resolve("fonts", null)
                      var pIcons = LauncherStyle.resolve("icons", null)
                      var pCursors = LauncherStyle.resolve("cursors", null)
                      SettingsService.activePicker = "fonts"
                      out.svcPickerSet = SettingsService.activePicker
                      SettingsService.activePicker = ""
                      out.svcPickerClear = SettingsService.activePicker
                      out.pickerPresets = {
                        fonts: pFonts.presetName,
                        icons: pIcons.presetName,
                        cursors: pCursors.presetName
                      }
                      out.pickerCatalogCounts = {
                        fonts: PickerCatalog.buildFontPicker(["Hack"], "Hack", []).items.length,
                        icons: PickerCatalog.buildIconPicker(["Adwaita"], "Adwaita", "Adwaita", []).items.length,
                        cursors: PickerCatalog.buildCursorPicker(["Simp1e"], "Simp1e", []).items.length
                      }

                      // 6. ScanCycle start -> restart -> finish, then cancel
                      out.scStart1 = sc.start(true)
                      out.scStart2 = sc.start(true)
                      out.scActiveAfterStart = sc.active
                      t2.start()
                    }
                  }

                  Timer {
                    id: t2
                    interval: 210
                    running: false
                    repeat: false
                    onTriggered: {
                      out.scAfterFinish = { active: sc.active, restarts: scRestarts, finishes: scFinishes }
                      sc.start(true)
                      var beforeCancelR = scRestarts
                      var beforeCancelF = scFinishes
                      sc.cancel()
                      out.scActiveAfterCancel = sc.active
                      out.scBeforeCancel = { r: beforeCancelR, f: beforeCancelF }
                      t3.start()
                    }
                  }

                  Timer {
                    id: t3
                    interval: 180
                    running: false
                    repeat: false
                    onTriggered: {
                      out.scAfterCancelWait = { r: scRestarts, f: scFinishes }
                      console.log("STAGE_C_PROBE=" + JSON.stringify(out))
                      Qt.quit()
                    }
                  }
                }
                """,
                timeout=15,
            )
            combined = res.stdout + "\n" + res.stderr
            self.assertNotIn("TypeError", combined, f"Unexpected QML TypeError:\n{combined}")
            self.assertNotIn("ReferenceError", combined, f"Unexpected QML ReferenceError:\n{combined}")
            self.assertNotIn("is not a type", combined, f"Unexpected QML type error:\n{combined}")
            m = re.search(r"STAGE_C_PROBE=(\{.*\})", combined)
            self.assertIsNotNone(m, f"Stage C probe failed:\n{combined}")
            d = json.loads(m.group(1))

            self.assertEqual(d["secSaver"], {"sliders": 3, "toggles": 0, "choices": 0, "pickers": 0})
            self.assertEqual(d["secSurf"], {"sliders": 3, "toggles": 1, "choices": 0, "pickers": 0})
            self.assertEqual(d["secHypr"], {"sliders": 4, "toggles": 3, "choices": 1, "pickers": 0})
            self.assertEqual(d["secFonts"], {"sliders": 6, "toggles": 0, "choices": 0, "pickers": 6})

            for k in ("hex8Ok", "rgbaOk", "oxOk", "objOk", "roleFgOk", "roleAccOk", "transOk"):
                self.assertTrue(d[k], f"ThemeStore.resolveColor failed for {k}: {d}")
            self.assertAlmostEqual(d["valRealSkipped"], 1.25, places=3)
            self.assertTrue(d["fsSame"])
            self.assertTrue(d["pcOk"])

            self.assertEqual(d["svcPickerSet"], "fonts")
            self.assertEqual(d["svcPickerClear"], "")
            self.assertEqual(d["pickerPresets"], {"fonts": "fonts", "icons": "icons", "cursors": "cursors"})
            self.assertEqual(d["pickerCatalogCounts"], {"fonts": 1, "icons": 1, "cursors": 1})

            self.assertTrue(d["scStart1"])
            self.assertFalse(d["scStart2"])
            self.assertTrue(d["scActiveAfterStart"])
            self.assertEqual(d["scAfterFinish"], {"active": False, "restarts": 1, "finishes": 1})
            self.assertFalse(d["scActiveAfterCancel"])
            self.assertEqual(d["scAfterCancelWait"], d["scBeforeCancel"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
