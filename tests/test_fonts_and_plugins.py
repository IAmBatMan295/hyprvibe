#!/usr/bin/env python3
"""TDD tests for flat core default fonts, optional plugins, and extra-fonts .tar.zst plugin."""

import hashlib
import os
import re
import stat
import subprocess
import tempfile
import textwrap
import unittest

from harness import REPO, make_exec, sandbox_env

PACKAGES_DIR = os.path.join(REPO, "packages")
INSTALL_SH = os.path.join(REPO, "bin", "install.sh")
EXTRA_FONTS_DIR = os.path.join(REPO, "plugins", "extra-fonts")
EXTRA_FONTS_INSTALL = os.path.join(EXTRA_FONTS_DIR, "install.sh")
EXTRA_FONTS_BUILD = os.path.join(EXTRA_FONTS_DIR, "build-pack.sh")

FONT_PKG_RE = re.compile(
    r"^(ttf-|otf-|noto-fonts|cantarell-fonts|gnu-free-fonts|wqy-|"
    r"awesome-terminal-fonts|audiowide-font|inter-font|terminus-font|adobe-source-)"
)

EXPECTED_CORE_PACMAN_FONTS = {
    "noto-fonts",
    "noto-fonts-emoji",
    "otf-monaspace-nerd",
    "ttf-0xproto-nerd",
    "ttf-jetbrains-mono-nerd",
    "ttf-nerd-fonts-symbols",
    "ttf-nerd-fonts-symbols-common",
    "ttf-nerd-fonts-symbols-mono",
    "wqy-microhei",
}

# Hard dependencies pulled in by system/gaming packages (e.g. cachyos-gaming-meta, librewolf, sddm, steam)
SYSTEM_HARD_DEP_FONTS = {
    "ttf-liberation",
}

EXPECTED_CORE_YAY_FONTS = {
    "audiowide-font",
    "ttf-orbitron",
    "ttf-oxanium",
}


def _read_font_pkgs(filename: str) -> set[str]:
    path = os.path.join(PACKAGES_DIR, filename)
    pkgs = set()
    with open(path, "r", encoding="utf-8") as f:
        for raw in f:
            line = raw.split("#", 1)[0].strip()
            if line and FONT_PKG_RE.match(line):
                pkgs.add(line)
    return pkgs


class TestCoreDefaultFonts(unittest.TestCase):
    def test_single_manifest_has_no_minimal_files(self):
        self.assertFalse(os.path.exists(os.path.join(PACKAGES_DIR, "minimal-pacman.txt")))
        self.assertFalse(os.path.exists(os.path.join(PACKAGES_DIR, "minimal-yay.txt")))

    def test_pacman_fonts_match_core_set(self):
        pac_fonts = _read_font_pkgs("pacman.txt")
        self.assertEqual(pac_fonts - SYSTEM_HARD_DEP_FONTS, EXPECTED_CORE_PACMAN_FONTS)

    def test_yay_fonts_match_core_set(self):
        yay_fonts = _read_font_pkgs("yay.txt")
        self.assertEqual(yay_fonts, EXPECTED_CORE_YAY_FONTS)

    def test_cjk_fallback_fontconfig_rule_present_and_valid(self):
        import xml.etree.ElementTree as ET

        conf_path = os.path.join(
            REPO,
            "dotfiles",
            "fontconfig",
            ".config",
            "fontconfig",
            "conf.d",
            "68-hyprvibe-cjk-fallback.conf",
        )
        self.assertTrue(os.path.isfile(conf_path), f"Missing {conf_path}")
        with open(conf_path, "r", encoding="utf-8") as f:
            raw = f.read()
        ET.fromstring(raw)
        self.assertIn("WenQuanYi Micro Hei", raw)
        self.assertIn('binding="weak"', raw)


class TestOptionalPlugins(unittest.TestCase):
    def _run_manage_plugins(self, chassis: str = "Laptop (battery detected)", auto_yes: str = "false") -> tuple[str, str]:
        with tempfile.TemporaryDirectory() as tmp:
            plugins = os.path.join(tmp, "plugins")
            os.makedirs(os.path.join(plugins, "battery-conservation"))
            os.makedirs(os.path.join(plugins, "extra-fonts"))
            prompts_log = os.path.join(tmp, "prompts.log")
            ran_log = os.path.join(tmp, "ran.log")

            with open(os.path.join(plugins, "battery-conservation", "install.sh"), "w", encoding="utf-8") as f:
                f.write(textwrap.dedent(f"""\
                    #!/usr/bin/env bash
                    PLUGIN_TITLE="Battery Conservation Mode"
                    PLUGIN_DESC="Charge cap"
                    PLUGIN_REQUIRES="laptop"
                    echo "battery-conservation" >> "{ran_log}"
                """))
            with open(os.path.join(plugins, "extra-fonts", "install.sh"), "w", encoding="utf-8") as f:
                f.write(textwrap.dedent(f"""\
                    #!/usr/bin/env bash
                    PLUGIN_TITLE="Extra Theme Fonts Pack"
                    PLUGIN_DESC="Curated fonts"
                    PLUGIN_REQUIRES=""
                    echo "extra-fonts" >> "{ran_log}"
                """))

            script = textwrap.dedent(f"""\
                set -euo pipefail
                source "{INSTALL_SH}"
                HYPRVIBE_TARGET_DIR="{tmp}"
                HYPRVIBE_AUTO_YES="{auto_yes}"
                COLOR_CYAN="" COLOR_RESET="" COLOR_BOLD="" COLOR_BRIGHT="" COLOR_MUTED=""
                ui_content_pad() {{ printf ''; }}
                log_phase() {{ :; }}
                log_warn() {{ :; }}
                log_info() {{ :; }}
                detect_summary_field_chassis() {{ printf '{chassis}'; }}
                ui_gum_confirm() {{
                    echo "$1" >> "{prompts_log}"
                    return 0
                }}
                manage_optional_plugins
            """)
            res = subprocess.run(["bash", "-c", script], capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            prompts = ""
            if os.path.exists(prompts_log):
                with open(prompts_log, encoding="utf-8") as f:
                    prompts = f.read()
            ran = ""
            if os.path.exists(ran_log):
                with open(ran_log, encoding="utf-8") as f:
                    ran = f.read()
            return prompts, ran

    def test_laptop_offers_battery_and_extra_fonts(self):
        prompts, ran = self._run_manage_plugins("Laptop (battery detected)")
        self.assertIn("Battery Conservation Mode", prompts)
        self.assertIn("Extra Theme Fonts Pack", prompts)
        self.assertIn("battery-conservation", ran)
        self.assertIn("extra-fonts", ran)

    def test_desktop_skips_battery_but_offers_extra_fonts(self):
        prompts, ran = self._run_manage_plugins("Desktop")
        self.assertNotIn("Battery Conservation Mode", prompts)
        self.assertIn("Extra Theme Fonts Pack", prompts)
        self.assertNotIn("battery-conservation", ran)
        self.assertIn("extra-fonts", ran)

    def test_auto_yes_skips_all_optional_plugins(self):
        prompts, ran = self._run_manage_plugins("Laptop (battery detected)", auto_yes="true")
        self.assertEqual(prompts, "")
        self.assertEqual(ran, "")

    def test_battery_conservation_ideapad_node_does_not_crash_on_local(self):
        with tempfile.TemporaryDirectory() as tmp:
            platform_dir = os.path.join(tmp, "devices", "platform", "VPC2004:00")
            empty_ps = os.path.join(tmp, "power_supply")
            rule_file = os.path.join(tmp, "etc", "99-battery-conservation.rules")
            os.makedirs(platform_dir)
            os.makedirs(empty_ps)
            with open(os.path.join(platform_dir, "conservation_mode"), "w", encoding="utf-8") as f:
                f.write("0\n")
            env = os.environ.copy()
            env.update({
                "SYSFS_PLATFORM_DIR": os.path.join(tmp, "devices"),
                "SYSFS_POWER_SUPPLY_DIR": empty_ps,
                "UDEV_RULE_FILE": rule_file,
                "HYPRVIBE_SKIP_SUDO": "1",
            })
            bc_script = os.path.join(REPO, "plugins", "battery-conservation", "install.sh")
            res = subprocess.run(["bash", bc_script], env=env, capture_output=True, text=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            self.assertTrue(os.path.isfile(rule_file))
            with open(rule_file, "r", encoding="utf-8") as f:
                self.assertIn('KERNEL=="VPC2004:*"', f.read())


def _sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


class TestExtraFontsPlugin(unittest.TestCase):
    def _make_stub_bin(self, tmp: str) -> tuple[str, str]:
        sbin = os.path.join(tmp, "bin")
        fc_log = os.path.join(tmp, "fc-cache.log")
        make_exec(os.path.join(sbin, "fc-cache"), f'#!/usr/bin/env bash\necho "$*" >> "{fc_log}"\n')
        return sbin, fc_log

    def _make_tar_zst(self, src_dir: str, out_path: str, entries: list[str] | None = None) -> str:
        cmd = ["tar", "--zstd", "-cf", out_path, "-C", src_dir]
        cmd.extend(entries if entries is not None else ["."])
        subprocess.run(cmd, check=True)
        digest = _sha256_file(out_path)
        with open(out_path + ".sha256", "w", encoding="utf-8") as f:
            f.write(f"{digest}  {os.path.basename(out_path)}\n")
        return digest

    def test_plugin_metadata_and_permissions(self):
        self.assertTrue(os.path.isfile(EXTRA_FONTS_INSTALL))
        self.assertTrue(os.path.isfile(EXTRA_FONTS_BUILD))
        self.assertTrue(os.stat(EXTRA_FONTS_INSTALL).st_mode & stat.S_IXUSR)
        self.assertTrue(os.stat(EXTRA_FONTS_BUILD).st_mode & stat.S_IXUSR)
        with open(EXTRA_FONTS_INSTALL, "r", encoding="utf-8") as f:
            content = f.read()
        self.assertNotIn("PLUGIN_PROFILES=", content)
        self.assertIn('PLUGIN_REQUIRES=""', content)
        self.assertIn("PLUGIN_TITLE=", content)
        self.assertIn("PLUGIN_DESC=", content)

    def test_install_idempotent_replace_and_uninstall(self):
        with tempfile.TemporaryDirectory() as tmp:
            sbin, fc_log = self._make_stub_bin(tmp)
            env = sandbox_env(tmp, extra_path=sbin)
            home = env["HOME"]

            # Archive v1 with one ttf + one otf
            src1 = os.path.join(tmp, "src1")
            os.makedirs(os.path.join(src1, "sans"))
            with open(os.path.join(src1, "sans", "Demo.ttf"), "wb") as f:
                f.write(b"TTF_V1")
            with open(os.path.join(src1, "OFL.txt"), "w", encoding="utf-8") as f:
                f.write("SIL OFL")
            arc1 = os.path.join(tmp, "pack1.tar.zst")
            self._make_tar_zst(src1, arc1)

            env["HYPRVIBE_EXTRA_FONTS_ARCHIVE"] = arc1
            res1 = subprocess.run([EXTRA_FONTS_INSTALL], env=env, capture_output=True, text=True)
            self.assertEqual(res1.returncode, 0, res1.stderr + res1.stdout)

            dest = os.path.join(home, ".local", "share", "fonts", "hyprvibe-extra")
            self.assertTrue(os.path.isfile(os.path.join(dest, "sans", "Demo.ttf")))
            self.assertTrue(os.path.isfile(os.path.join(dest, "OFL.txt")))
            with open(fc_log, encoding="utf-8") as f:
                self.assertIn("-f", f.read())

            # Archive v2 replaces v1 cleanly (stale file removed)
            src2 = os.path.join(tmp, "src2")
            os.makedirs(os.path.join(src2, "serif"))
            with open(os.path.join(src2, "serif", "New.otf"), "wb") as f:
                f.write(b"OTF_V2")
            arc2 = os.path.join(tmp, "pack2.tar.zst")
            self._make_tar_zst(src2, arc2)
            env["HYPRVIBE_EXTRA_FONTS_ARCHIVE"] = arc2
            res2 = subprocess.run([EXTRA_FONTS_INSTALL], env=env, capture_output=True, text=True)
            self.assertEqual(res2.returncode, 0, res2.stderr + res2.stdout)
            self.assertFalse(os.path.exists(os.path.join(dest, "sans", "Demo.ttf")))
            self.assertTrue(os.path.isfile(os.path.join(dest, "serif", "New.otf")))

            # No leftover temp dirs alongside destination
            parent_entries = os.listdir(os.path.dirname(dest))
            self.assertEqual(parent_entries, ["hyprvibe-extra"])

            # Uninstall removes destination and refreshes fontconfig
            open(fc_log, "w", encoding="utf-8").close()
            res_u = subprocess.run([EXTRA_FONTS_INSTALL, "--uninstall"], env=env, capture_output=True, text=True)
            self.assertEqual(res_u.returncode, 0, res_u.stderr + res_u.stdout)
            self.assertFalse(os.path.exists(dest))
            with open(fc_log, encoding="utf-8") as f:
                self.assertIn("-f", f.read())

    def test_tampered_sha256_fails_closed(self):
        with tempfile.TemporaryDirectory() as tmp:
            sbin, _ = self._make_stub_bin(tmp)
            src = os.path.join(tmp, "src")
            os.makedirs(src)
            with open(os.path.join(src, "Good.ttf"), "wb") as f:
                f.write(b"DATA")
            arc = os.path.join(tmp, "pack.tar.zst")
            self._make_tar_zst(src, arc)

            env = sandbox_env(
                tmp,
                extra_path=sbin,
                extra={"HYPRVIBE_EXTRA_FONTS_ARCHIVE": arc, "HYPRVIBE_EXTRA_FONTS_SHA256": "0" * 64},
            )
            home = env["HOME"]
            res = subprocess.run([EXTRA_FONTS_INSTALL], env=env, capture_output=True, text=True)
            self.assertNotEqual(res.returncode, 0)
            dest = os.path.join(home, ".local", "share", "fonts", "hyprvibe-extra")
            self.assertFalse(os.path.exists(dest))

    def test_rejects_path_traversal_and_non_font_payload(self):
        with tempfile.TemporaryDirectory() as tmp:
            sbin, _ = self._make_stub_bin(tmp)
            env = sandbox_env(tmp, extra_path=sbin)
            home = env["HOME"]
            dest = os.path.join(home, ".local", "share", "fonts", "hyprvibe-extra")

            # Non-font script entry
            src_bad = os.path.join(tmp, "src_bad")
            os.makedirs(src_bad)
            with open(os.path.join(src_bad, "evil.sh"), "w", encoding="utf-8") as f:
                f.write("echo pwn\n")
            arc_bad = os.path.join(tmp, "bad.tar.zst")
            self._make_tar_zst(src_bad, arc_bad)
            env["HYPRVIBE_EXTRA_FONTS_ARCHIVE"] = arc_bad
            res_bad = subprocess.run([EXTRA_FONTS_INSTALL], env=env, capture_output=True, text=True)
            self.assertNotEqual(res_bad.returncode, 0)
            self.assertFalse(os.path.exists(dest))

            # Path traversal entry (../escape.ttf)
            import tarfile, io
            raw_tar = os.path.join(tmp, "trav.tar")
            with tarfile.open(raw_tar, "w") as tf:
                data = b"ESCAPE"
                ti = tarfile.TarInfo("../escape.ttf")
                ti.size = len(data)
                tf.addfile(ti, io.BytesIO(data))
            arc_trav = os.path.join(tmp, "trav.tar.zst")
            subprocess.run(["zstd", "-q", "-f", raw_tar, "-o", arc_trav], check=True)
            with open(arc_trav + ".sha256", "w", encoding="utf-8") as f:
                f.write(f"{_sha256_file(arc_trav)}  trav.tar.zst\n")
            env["HYPRVIBE_EXTRA_FONTS_ARCHIVE"] = arc_trav
            res_trav = subprocess.run([EXTRA_FONTS_INSTALL], env=env, capture_output=True, text=True)
            self.assertNotEqual(res_trav.returncode, 0)
            self.assertFalse(os.path.exists(os.path.join(home, ".local", "share", "fonts", "escape.ttf")))

            # Symlink entry must be rejected
            sym_tar = os.path.join(tmp, "sym.tar")
            with tarfile.open(sym_tar, "w") as tf:
                ti = tarfile.TarInfo("evil_link.ttf")
                ti.type = tarfile.SYMTYPE
                ti.linkname = "/etc/passwd"
                tf.addfile(ti)
            arc_sym = os.path.join(tmp, "sym.tar.zst")
            subprocess.run(["zstd", "-q", "-f", sym_tar, "-o", arc_sym], check=True)
            with open(arc_sym + ".sha256", "w", encoding="utf-8") as f:
                f.write(f"{_sha256_file(arc_sym)}  sym.tar.zst\n")
            env["HYPRVIBE_EXTRA_FONTS_ARCHIVE"] = arc_sym
            res_sym = subprocess.run([EXTRA_FONTS_INSTALL], env=env, capture_output=True, text=True)
            self.assertNotEqual(res_sym.returncode, 0)
            self.assertFalse(os.path.exists(dest))

            # Hardlink entry must be rejected
            hl_tar = os.path.join(tmp, "hl.tar")
            with tarfile.open(hl_tar, "w") as tf:
                ti = tarfile.TarInfo("evil_hl.ttf")
                ti.type = tarfile.LNKTYPE
                ti.linkname = "other.ttf"
                tf.addfile(ti)
            arc_hl = os.path.join(tmp, "hl.tar.zst")
            subprocess.run(["zstd", "-q", "-f", hl_tar, "-o", arc_hl], check=True)
            with open(arc_hl + ".sha256", "w", encoding="utf-8") as f:
                f.write(f"{_sha256_file(arc_hl)}  hl.tar.zst\n")
            env["HYPRVIBE_EXTRA_FONTS_ARCHIVE"] = arc_hl
            res_hl = subprocess.run([EXTRA_FONTS_INSTALL], env=env, capture_output=True, text=True)
            self.assertNotEqual(res_hl.returncode, 0)
            self.assertFalse(os.path.exists(dest))

            # Non-text doc entry (README.desktop) must be rejected
            desk_src = os.path.join(tmp, "desk_src")
            os.makedirs(desk_src)
            with open(os.path.join(desk_src, "Good.ttf"), "wb") as f:
                f.write(b"DATA")
            with open(os.path.join(desk_src, "README.desktop"), "w", encoding="utf-8") as f:
                f.write("[Desktop Entry]\nExec=sh\n")
            arc_desk = os.path.join(tmp, "desk.tar.zst")
            self._make_tar_zst(desk_src, arc_desk)
            env["HYPRVIBE_EXTRA_FONTS_ARCHIVE"] = arc_desk
            res_desk = subprocess.run([EXTRA_FONTS_INSTALL], env=env, capture_output=True, text=True)
            self.assertNotEqual(res_desk.returncode, 0)
            self.assertFalse(os.path.exists(dest))

    def test_build_pack_round_trips_through_installer(self):
        with tempfile.TemporaryDirectory() as tmp:
            src = os.path.join(tmp, "fonts_src")
            os.makedirs(os.path.join(src, "TTF"))
            os.makedirs(os.path.join(src, "noto"))
            with open(os.path.join(src, "TTF", "KeepMe.ttf"), "wb") as f:
                f.write(b"TTF_KEEP" * 100)
            with open(os.path.join(src, "TTF", "TooBig.ttf"), "wb") as f:
                f.write(b"X" * (2 * 1024 * 1024))
            with open(os.path.join(src, "TTF", "IgnoreMe.txt"), "w", encoding="utf-8") as f:
                f.write("not a font")
            with open(os.path.join(src, "noto", "NotoSans-Regular.ttf"), "wb") as f:
                f.write(b"EXCLUDED")
            with open(os.path.join(src, "TTF", "JetBrainsMonoNerdFont-Regular.ttf"), "wb") as f:
                f.write(b"EXCLUDED")

            out_arc = os.path.join(tmp, "out", "hyprvibe-extra-fonts.tar.zst")
            res_b = subprocess.run(
                [EXTRA_FONTS_BUILD, "--source-dir", src, "--out", out_arc, "--max-file-mb", "1"],
                capture_output=True, text=True,
            )
            self.assertEqual(res_b.returncode, 0, res_b.stderr + res_b.stdout)
            self.assertTrue(os.path.isfile(out_arc))
            self.assertTrue(os.path.isfile(out_arc + ".sha256"))

            sbin, _ = self._make_stub_bin(tmp)
            env = sandbox_env(tmp, extra_path=sbin, extra={"HYPRVIBE_EXTRA_FONTS_ARCHIVE": out_arc})
            home = env["HOME"]
            res_i = subprocess.run([EXTRA_FONTS_INSTALL], env=env, capture_output=True, text=True)
            self.assertEqual(res_i.returncode, 0, res_i.stderr + res_i.stdout)

            dest = os.path.join(home, ".local", "share", "fonts", "hyprvibe-extra")
            self.assertTrue(os.path.isfile(os.path.join(dest, "KeepMe.ttf")))
            self.assertFalse(os.path.exists(os.path.join(dest, "TooBig.ttf")))
            self.assertFalse(os.path.exists(os.path.join(dest, "IgnoreMe.txt")))
            self.assertFalse(os.path.exists(os.path.join(dest, "NotoSans-Regular.ttf")))
            self.assertFalse(os.path.exists(os.path.join(dest, "JetBrainsMonoNerdFont-Regular.ttf")))


if __name__ == "__main__":
    unittest.main(verbosity=2)
