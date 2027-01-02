#!/usr/bin/env python3
"""Sandboxed tests for bin/hyprvibe-doctor (strictly read-only on /tmp fixtures)."""

import os
import subprocess
import tempfile
import unittest

from harness import REPO, make_exec

DOCTOR = os.path.join(REPO, "bin/hyprvibe-doctor")


class TestHyprVibeDoctor(unittest.TestCase):
    def test_doctor_exists_and_help(self):
        self.assertTrue(os.path.isfile(DOCTOR), "Missing bin/hyprvibe-doctor")
        self.assertTrue(os.access(DOCTOR, os.X_OK), "bin/hyprvibe-doctor must be executable")
        res = subprocess.run([DOCTOR, "--help"], capture_output=True, text=True)
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("--home", res.stdout)

    def test_sandbox_healthy_and_broken_checks_without_mutation(self):
        with tempfile.TemporaryDirectory() as sandbox:
            fake_home = os.path.join(sandbox, "home")
            fake_sddm = os.path.join(sandbox, "sddm-hyprvibe")
            os.makedirs(os.path.join(fake_home, ".config"), exist_ok=True)
            os.makedirs(os.path.join(fake_home, ".local/bin"), exist_ok=True)
            os.makedirs(os.path.join(fake_home, ".local/state/hyprvibe/current"), exist_ok=True)
            os.makedirs(fake_sddm, exist_ok=True)

            # Create broken symlink to verify detection
            os.symlink("/nonexistent/target", os.path.join(fake_home, ".config/hypr"))
            # Create insecure writable Main.qml fixture
            qml = os.path.join(fake_sddm, "Main.qml")
            with open(qml, "w") as f:
                f.write("// test fixture\n")
            os.chmod(qml, 0o775)

            before_snapshot = sorted(
                (root, sorted(dirs), sorted(files)) for root, dirs, files in os.walk(sandbox)
            )

            res = subprocess.run(
                [DOCTOR, "--home", fake_home, "--sddm-dir", fake_sddm, "--no-pkg-query"],
                capture_output=True,
                text=True,
            )
            after_snapshot = sorted(
                (root, sorted(dirs), sorted(files)) for root, dirs, files in os.walk(sandbox)
            )
            # Non-destructive check: doctor must never create/delete files
            self.assertEqual(before_snapshot, after_snapshot)
            # Non-zero exit when broken symlink or insecure Main.qml detected
            self.assertNotEqual(res.returncode, 0, res.stdout)
            self.assertIn("BROKEN", res.stdout + res.stderr)
            self.assertIn("Main.qml", res.stdout + res.stderr)

    def test_no_folding_stowed_dirs_and_backup_ignore(self):
        with tempfile.TemporaryDirectory() as sandbox:
            fake_home = os.path.join(sandbox, "home")
            fake_repo = os.path.join(sandbox, "repo")
            cfg_dirs = [
                "aria2", "git", "hypr", "nvim", "foot", "fontconfig", "tmux", "btop", "dunst",
                "gtk-3.0", "gtk-4.0", "mpd", "mpv",
                "ohmyposh", "quickshell", "rmpc", "Thunar", "yazi",
            ]
            os.makedirs(os.path.join(fake_repo, ".git"), exist_ok=True)
            os.makedirs(os.path.join(fake_repo, "dotfiles/hypr/.config/hypr"), exist_ok=True)
            os.makedirs(os.path.join(fake_home, ".config"), exist_ok=True)
            os.makedirs(os.path.join(fake_home, ".local/bin"), exist_ok=True)
            state_dir = os.path.join(fake_home, ".local/state/hyprvibe/current")
            os.makedirs(state_dir, exist_ok=True)
            for fname in ("theme.name", "colors.toml", "hyprland.lua", "dunst.conf", "gtk.css", "shell.toml"):
                with open(os.path.join(state_dir, fname), "w") as f:
                    f.write("ok\n")

            # Simulate stow --no-folding: real directories under ~/.config/<d>, symlinks inside
            for d in cfg_dirs:
                target_file = os.path.join(fake_repo, "dotfiles", d, ".config", d, "sample.conf")
                os.makedirs(os.path.dirname(target_file), exist_ok=True)
                with open(target_file, "w") as f:
                    f.write("ok\n")
                link_dir = os.path.join(fake_home, ".config", d)
                os.makedirs(link_dir, exist_ok=True)
                os.symlink(target_file, os.path.join(link_dir, "sample.conf"))

            for rel_target, home_link in (
                ("aria2/.local/bin/hyprvibe-aria2d", ".local/bin/hyprvibe-aria2d"),
                ("aria2/.config/systemd/user/aria2.service", ".config/systemd/user/aria2.service"),
                ("shell-config/.zshrc", ".zshrc"),
                ("gtk-2.0/.gtkrc-2.0", ".gtkrc-2.0"),
                ("btop/.local/bin/btop", ".local/bin/btop"),
            ):
                tpath = os.path.join(fake_repo, "dotfiles", rel_target)
                os.makedirs(os.path.dirname(tpath), exist_ok=True)
                with open(tpath, "w") as f:
                    f.write("ok\n")
                dst_link = os.path.join(fake_home, home_link)
                os.makedirs(os.path.dirname(dst_link), exist_ok=True)
                os.symlink(tpath, dst_link)

            # Simulate stale *.hyprvibe_bak_* broken symlinks that should be ignored by doctor
            bak_dir = os.path.join(fake_home, ".config/xfce4.hyprvibe_bak_20261125_183203")
            os.makedirs(bak_dir, exist_ok=True)
            os.symlink("../../HyprVibe/dotfiles/xfce4/.config/xfce4/helpers.rc", os.path.join(bak_dir, "helpers.rc"))
            os.symlink(
                "../../HyprVibe/dotfiles/btop/.local/bin/btop",
                os.path.join(fake_home, ".local/bin/btop.hyprvibe_bak_20261125_183203"),
            )

            res = subprocess.run(
                [DOCTOR, "--home", fake_home, "--repo", fake_repo, "--sddm-dir", "/nonexistent/sddm", "--no-pkg-query"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            self.assertIn("hyprvibe Doctor", res.stdout)
            self.assertNotIn("exists as a regular path", res.stdout)
            self.assertNotIn("BROKEN hyprvibe symlink", res.stdout)

    def test_regular_unstowed_directory_still_warns(self):
        with tempfile.TemporaryDirectory() as sandbox:
            fake_home = os.path.join(sandbox, "home")
            fake_repo = os.path.join(sandbox, "repo")
            os.makedirs(os.path.join(fake_repo, ".git"), exist_ok=True)
            os.makedirs(os.path.join(fake_repo, "dotfiles/hypr/.config/hypr"), exist_ok=True)
            hypr_dir = os.path.join(fake_home, ".config/hypr")
            os.makedirs(hypr_dir, exist_ok=True)
            with open(os.path.join(hypr_dir, "user_only.conf"), "w") as f:
                f.write("# not stowed\n")

            res = subprocess.run(
                [DOCTOR, "--home", fake_home, "--repo", fake_repo, "--sddm-dir", "/nonexistent/sddm", "--no-pkg-query"],
                capture_output=True,
                text=True,
            )
            self.assertIn("~/.config/hypr exists as a regular path (not stowed symlink)", res.stdout)

    def test_local_bin_command_without_path_not_flagged_missing(self):
        with tempfile.TemporaryDirectory() as sandbox:
            fake_home = os.path.join(sandbox, "home")
            fake_bin = os.path.join(fake_home, ".local/bin")
            fake_repo = os.path.join(sandbox, "repo")
            os.makedirs(fake_bin, exist_ok=True)
            os.makedirs(os.path.join(fake_repo, ".git"), exist_ok=True)
            make_exec(os.path.join(fake_bin, "hyprvibe-dmenu"), "#!/usr/bin/env bash\nexit 0\n")

            env = {**os.environ, "PATH": "/usr/bin:/bin"}
            res = subprocess.run(
                [DOCTOR, "--home", fake_home, "--repo", fake_repo, "--sddm-dir", "/nonexistent/sddm"],
                env=env,
                capture_output=True,
                text=True,
            )
            self.assertIn("Command available: hyprvibe-dmenu", res.stdout)
            self.assertNotIn("Missing runtime command: hyprvibe-dmenu", res.stdout)

    def test_gparted_stow_and_sddm_drift_detection(self):
        with tempfile.TemporaryDirectory() as sandbox:
            fake_home = os.path.join(sandbox, "home")
            fake_repo = os.path.join(sandbox, "repo")
            sddm_dir = os.path.join(sandbox, "sddm")
            sddm_lua = os.path.join(sandbox, "sddm-hyprland.lua")
            sddm_fonts = os.path.join(sandbox, "sddm-fonts")
            os.makedirs(os.path.join(fake_repo, ".git"))
            os.makedirs(os.path.join(fake_repo, "dotfiles/gparted/.local/bin"))
            os.makedirs(os.path.join(fake_repo, "dotfiles/gparted/.local/share/applications"))
            os.makedirs(os.path.join(fake_repo, "dotfiles/sddm/themes/hyprvibe"))
            os.makedirs(sddm_dir)
            os.makedirs(sddm_fonts)

            gp_src = os.path.join(fake_repo, "dotfiles/gparted/.local/bin/gparted")
            gp_desk = os.path.join(fake_repo, "dotfiles/gparted/.local/share/applications/gparted.desktop")
            with open(gp_src, "w", encoding="utf-8") as f:
                f.write("#!/usr/bin/env bash\n")
            os.chmod(gp_src, 0o755)
            with open(gp_desk, "w", encoding="utf-8") as f:
                f.write("[Desktop Entry]\nName=GParted\n")
            with open(os.path.join(fake_repo, "dotfiles/sddm/themes/hyprvibe/Main.qml"), "w", encoding="utf-8") as f:
                f.write("// canonical\n")
            with open(os.path.join(sddm_dir, "Main.qml"), "w", encoding="utf-8") as f:
                f.write("// drifted\n")
            with open(sddm_lua, "w", encoding="utf-8") as f:
                f.write("-- drifted lua\n")

            os.makedirs(os.path.join(fake_home, ".local/bin"))
            os.makedirs(os.path.join(fake_home, ".local/share/applications"))
            os.symlink(gp_src, os.path.join(fake_home, ".local/bin/gparted"))
            os.symlink(gp_desk, os.path.join(fake_home, ".local/share/applications/gparted.desktop"))

            env = {
                **os.environ,
                "HYPRVIBE_DOCTOR_CHECK_SDDM_DRIFT": "1",
                "SDDM_SYS_HYPRLAND_LUA": sddm_lua,
                "SDDM_SYS_FONTS_DIR": sddm_fonts,
            }
            res = subprocess.run(
                [DOCTOR, "--home", fake_home, "--repo", fake_repo, "--sddm-dir", sddm_dir, "--no-pkg-query"],
                env=env,
                capture_output=True,
                text=True,
            )
            self.assertIn("[OK]   ~/.local/bin/gparted ->", res.stdout)
            self.assertIn("[OK]   ~/.local/share/applications/gparted.desktop ->", res.stdout)
            self.assertIn("SDDM theme drift: Main.qml differs from repo", res.stdout)

            # Align live file and confirm drift warning disappears
            with open(os.path.join(sddm_dir, "Main.qml"), "w", encoding="utf-8") as f:
                f.write("// canonical\n")
            res2 = subprocess.run(
                [DOCTOR, "--home", fake_home, "--repo", fake_repo, "--sddm-dir", sddm_dir, "--no-pkg-query"],
                env=env,
                capture_output=True,
                text=True,
            )
            self.assertNotIn("SDDM theme drift:", res2.stdout)
            self.assertIn("SDDM live code and compositor config match repo", res2.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
