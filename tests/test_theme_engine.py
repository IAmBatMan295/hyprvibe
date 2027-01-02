#!/usr/bin/env python3
"""Sandboxed tests for Theme Switching Engine, fonts.toml, theme defaults, templates & symlinks."""

import os
import re
import shutil
import subprocess
import tempfile
import textwrap
import time
import unittest

from harness import REPO, THEME_BIN, THEME_LIB, TEMPLATES_DIR, make_exec, make_theme_sandbox


class TestThemeEngineAndSwitcher(unittest.TestCase):
    def test_theme_engine_escapes_sed_chars_atomic_and_preserves_caller_trap(self):
        with tempfile.TemporaryDirectory() as tmp:
            tpl_dir = os.path.join(tmp, "tpls")
            out_dir = os.path.join(tmp, "out")
            os.makedirs(tpl_dir)
            colors = os.path.join(tmp, "colors.toml")
            with open(colors, "w", encoding="utf-8") as f:
                f.write('background = "#112233"\n')
                f.write('foreground = "#ddeeff"\n')
                f.write('accent = "#445566"\n')
                f.write('special_val = "a&b|c\\d"\n')
            with open(os.path.join(tpl_dir, "demo.conf.tpl"), "w", encoding="utf-8") as f:
                f.write("val={{ special_val }}\nbg={{ background }}\nmode={{ mode }}\n")

            script = f"""
            set -euo pipefail
            trap 'echo CALLER_EXIT_OK' EXIT
            source {THEME_LIB!r}
            load_colors_file {colors!r}
            render_all_templates {tpl_dir!r} {out_dir!r}
            """
            res = subprocess.run(["bash", "-c", textwrap.dedent(script)], capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertIn("CALLER_EXIT_OK", res.stdout, "render_all_templates clobbered caller EXIT trap!")

            with open(os.path.join(out_dir, "demo.conf"), "r", encoding="utf-8") as f:
                rendered = f.read()
            self.assertIn("val=a&b|c\\d", rendered, f"sed corrupted special characters:\n{rendered}")
            self.assertIn("bg=#112233", rendered)
            self.assertIn("mode=dark", rendered)
            leftovers = [n for n in os.listdir(out_dir) if n.startswith(".render")]
            self.assertEqual(leftovers, [])

    def test_hyprvibe_theme_symlink_wallpapers_underscore_sddm_and_ipc(self):
        with tempfile.TemporaryDirectory() as tmp:
            themes = os.path.join(tmp, "themes")
            sb = make_theme_sandbox(
                tmp,
                themes_dir=themes,
                noop_bins=("hyprctl", "dunstctl", "tmux", "gsettings", "notify-send"),
            )
            sbin, home, state_dir, sddm_dir = sb.sbin, sb.home, sb.state_dir, sb.sddm_dir
            wall_dir = os.path.join(home, "Pictures/Current-Wallpapers")
            os.makedirs(wall_dir)

            # Seed stale SDDM bg + stale copied/symlinked wallpapers
            with open(os.path.join(sddm_dir, "assets/default-bg.jpg"), "wb") as f:
                f.write(b"oldjpg")
            with open(os.path.join(wall_dir, "stale.jpg"), "wb") as f:
                f.write(b"stale")
            os.symlink("/nonexistent/old.png", os.path.join(wall_dir, "old.png"))

            # Underscore theme with .png background + 0-byte icons.theme
            tok = os.path.join(themes, "tokyo_night")
            os.makedirs(os.path.join(tok, "backgrounds"))
            with open(os.path.join(tok, "colors.toml"), "w", encoding="utf-8") as f:
                f.write('mode = "dark"\nbackground = "#1a1b26"\nforeground = "#c0caf5"\naccent = "#7aa2f7"\n')
            png_src = os.path.join(tok, "backgrounds/night_1.png")
            with open(png_src, "wb") as f:
                f.write(b"PNGIMAGE")
            with open(os.path.join(tok, "icons.theme"), "w", encoding="utf-8"):
                pass

            mono = os.path.join(themes, "monochrome")
            os.makedirs(os.path.join(mono, "backgrounds"))
            with open(os.path.join(mono, "colors.toml"), "w", encoding="utf-8") as f:
                f.write('mode = "dark"\nbackground = "#000000"\nforeground = "#ffffff"\naccent = "#aaaaaa"\n')
            with open(os.path.join(mono, "backgrounds/mono_1.jpg"), "wb") as f:
                f.write(b"JPGIMAGE")

            # Invoke through symlinked path to verify readlink -f resolution
            sym_bin = os.path.join(sbin, "hyprvibe-theme")
            os.symlink(THEME_BIN, sym_bin)

            qs_log = os.path.join(tmp, "qs_ipc.log")
            dmenu_log = os.path.join(tmp, "dmenu.log")
            make_exec(
                os.path.join(sbin, "quickshell"),
                f"#!/usr/bin/env bash\nprintf '%s\\n' \"$*\" >> {qs_log!r}\n",
            )
            make_exec(
                os.path.join(sbin, "pgrep"),
                "#!/usr/bin/env bash\n[[ \"$*\" == *quickshell* ]] && exit 0\nexit 1\n",
            )
            make_exec(
                os.path.join(sbin, "hyprvibe-dmenu"),
                f"#!/usr/bin/env bash\nprintf '%s\\n' \"$*\" >> {dmenu_log!r}\ncat >/dev/null\nprintf 'Tokyo Night\\n'\n",
            )

            env = sb.env

            # Test symlinked CLI invocation & underscore theme via hyprvibe-dmenu menu
            res = subprocess.run([sym_bin, "menu"], env=env, capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, f"menu failed for tokyo_night:\n{res.stderr}\n{res.stdout}")
            with open(dmenu_log, "r", encoding="utf-8") as f:
                dmenu_args = f.read()
            self.assertIn("--preset theme", dmenu_args)
            self.assertIn("--mode search", dmenu_args)

            with open(os.path.join(state_dir, "theme.name"), "r", encoding="utf-8") as f:
                self.assertEqual(f.read().strip(), "tokyo_night")

            # Option B Union Read: ~/Pictures/Wallpapers/<theme> directories auto-created with ZERO symlinks;
            # defaults stay in theme/backgrounds/ and user images live cleanly as real files in ~/Pictures/Wallpapers/<theme>/
            user_wall_root = os.path.join(home, "Pictures/Wallpapers")
            self.assertTrue(os.path.isdir(os.path.join(user_wall_root, "tokyo_night")))
            self.assertTrue(os.path.isdir(os.path.join(user_wall_root, "monochrome")))
            self.assertEqual(os.listdir(os.path.join(user_wall_root, "tokyo_night")), [])
            self.assertTrue(os.path.islink(os.path.join(state_dir, "theme")))
            self.assertEqual(os.path.realpath(os.path.join(state_dir, "theme")), os.path.realpath(tok))

            # Verify Theme Manager helper: creates user theme from monochrome palette with empty wallpaper dir,
            # protects built-in themes from deletion, and cleanly deletes user themes
            tm_bin = os.path.join(REPO, "bin/helpers/theme-manager.sh")
            tm_env = {**env, "WALL_ROOT": user_wall_root}
            res_create = subprocess.run([tm_bin, "--create", "cyber-slate"], env=tm_env, capture_output=True, text=True)
            self.assertEqual(res_create.returncode, 0, res_create.stderr + res_create.stdout)
            self.assertIn("monochrome", res_create.stdout.lower())
            new_theme_dir = os.path.join(env["USER_THEMES_DIR"], "cyber-slate")
            self.assertTrue(os.path.isfile(os.path.join(new_theme_dir, "colors.toml")))
            self.assertTrue(os.path.isdir(os.path.join(user_wall_root, "cyber-slate")))
            self.assertEqual(os.listdir(os.path.join(user_wall_root, "cyber-slate")), [])

            # Built-in theme deletion must be refused
            res_del_bi = subprocess.run([tm_bin, "--delete", "monochrome"], env=tm_env, capture_output=True, text=True)
            self.assertNotEqual(res_del_bi.returncode, 0)
            self.assertTrue(os.path.isdir(mono))

            # User theme deletion succeeds cleanly
            res_del_usr = subprocess.run([tm_bin, "--delete", "cyber-slate"], env=tm_env, capture_output=True, text=True)
            self.assertEqual(res_del_usr.returncode, 0, res_del_usr.stderr + res_del_usr.stdout)
            self.assertFalse(os.path.exists(new_theme_dir))

            # Verify SDDM extension matches .png, cleaned stale .jpg, and files are world-readable (0644) for sddm user
            self.assertFalse(os.path.exists(os.path.join(sddm_dir, "assets/default-bg.jpg")))
            png_bg_out = os.path.join(sddm_dir, "assets/default-bg.png")
            conf_out = os.path.join(sddm_dir, "theme.conf")
            self.assertTrue(os.path.isfile(png_bg_out))
            self.assertEqual(os.stat(png_bg_out).st_mode & 0o444, 0o444, "SDDM background must be readable by sddm user")
            self.assertEqual(os.stat(conf_out).st_mode & 0o444, 0o444, "SDDM theme.conf must be readable by sddm user")
            with open(conf_out, "r", encoding="utf-8") as f:
                sddm_conf = f.read()
            self.assertIn("background=assets/default-bg.png", sddm_conf)

            # Verify Quickshell applyTheme IPC triggered cleanly once after first switch
            with open(qs_log, "r", encoding="utf-8") as f:
                qs_calls = f.read()
            self.assertIn("ipc call shell applyTheme", qs_calls)
            self.assertEqual(qs_calls.strip().count("applyTheme"), 1)

            # Verify hardened SDDM layout: root/read-only theme dir (0555), writable assets/ (0755) + theme.conf (0644)
            os.chmod(sddm_dir, 0o555)
            try:
                res_ro = subprocess.run([sym_bin, "set", "monochrome"], env=env, capture_output=True, text=True)
                self.assertEqual(res_ro.returncode, 0, res_ro.stderr)
                jpg_bg_out = os.path.join(sddm_dir, "assets/default-bg.jpg")
                self.assertTrue(os.path.isfile(jpg_bg_out))
                self.assertEqual(os.stat(jpg_bg_out).st_mode & 0o444, 0o444)
                self.assertFalse(os.path.exists(png_bg_out))
                with open(conf_out, "r", encoding="utf-8") as f:
                    ro_conf = f.read()
                self.assertIn("surfaceColor=#000000", ro_conf)
                self.assertIn("background=assets/default-bg.jpg", ro_conf)
            finally:
                os.chmod(sddm_dir, 0o755)

            with open(qs_log, "r", encoding="utf-8") as f:
                qs_calls_after = f.read()
            self.assertEqual(qs_calls_after.strip().count("applyTheme"), 2)

            # Dynamically verify every theme directory in repo themes/ in a single batched bash pass
            repo_themes_dir = os.path.join(REPO, "themes")
            discovered_themes = sorted(
                d for d in os.listdir(repo_themes_dir)
                if os.path.isdir(os.path.join(repo_themes_dir, d))
            )
            self.assertGreater(len(discovered_themes), 0, "Expected at least one theme in themes/")
            render_base = os.path.join(tmp, "theme_render_check")
            for t in discovered_themes:
                tdir = os.path.join(repo_themes_dir, t)
                self.assertTrue(os.path.isfile(os.path.join(tdir, "colors.toml")), f"Missing colors.toml in {t}")
                self.assertTrue(os.path.isdir(os.path.join(tdir, "backgrounds")), f"Missing backgrounds/ in {t}")
                # Global icon theme is configured via global-shell.toml (default Flat-Remix-Grey-Dark);
                # empty per-theme icons.theme files are intentionally removed.
                self.assertFalse(os.path.exists(os.path.join(tdir, "icons.theme")), f"Empty legacy icons.theme should be removed in {t}")

            batch_script = textwrap.dedent(f"""
                set -euo pipefail
                source {THEME_LIB!r}
                for t in "$@"; do
                    load_colors_file {repo_themes_dir!r}/"$t"/colors.toml
                    render_all_templates {TEMPLATES_DIR!r} {render_base!r}/"$t"
                done
            """)
            render_res = subprocess.run(
                ["bash", "-c", batch_script, "_", *discovered_themes],
                capture_output=True,
                text=True,
            )
            self.assertEqual(render_res.returncode, 0, f"Batched template render failed:\n{render_res.stderr}")

            tpl_token_map = {}
            for tpl_name in os.listdir(TEMPLATES_DIR):
                if tpl_name.endswith(".tpl"):
                    with open(os.path.join(TEMPLATES_DIR, tpl_name), "r", encoding="utf-8") as tf:
                        tpl_token_map[tpl_name[:-4]] = {
                            m for m in re.findall(r"\{\{\s*([a-z0-9_]+)\s*\}\}", tf.read())
                            if m != "end"
                        }
            for t in discovered_themes:
                render_out = os.path.join(render_base, t)
                for fname in os.listdir(render_out):
                    with open(os.path.join(render_out, fname), "r", encoding="utf-8") as rf:
                        rendered_text = rf.read()
                    for tok in tpl_token_map.get(fname, ()):
                        self.assertNotRegex(
                            rendered_text,
                            rf"\{{\{{\s*{re.escape(tok)}\s*\}}\}}",
                            f"Unrendered theme placeholder '{tok}' in {t}/{fname}",
                        )

    def test_templates_and_dunst_git_hygiene(self):
        with open(os.path.join(TEMPLATES_DIR, "shell.toml.tpl"), "r", encoding="utf-8") as f:
            shell_tpl = f.read()
        self.assertNotIn("[launcher]", shell_tpl)
        self.assertNotIn("[image-picker]", shell_tpl)

        # Render foot.ini.tpl in light mode & dark mode
        with tempfile.TemporaryDirectory() as tmp:
            tpl_copy = os.path.join(tmp, "tpls")
            out_dir = os.path.join(tmp, "out")
            os.makedirs(tpl_copy)
            with open(os.path.join(TEMPLATES_DIR, "foot.ini.tpl"), "r", encoding="utf-8") as src:
                with open(os.path.join(tpl_copy, "foot.ini.tpl"), "w", encoding="utf-8") as dst:
                    dst.write(src.read())

            light_colors = os.path.join(tmp, "light.toml")
            with open(light_colors, "w", encoding="utf-8") as f:
                f.write('mode = "light"\nbackground = "#eff1f5"\nforeground = "#4c4f69"\naccent = "#1e66f5"\n')

            res = subprocess.run(
                [
                    "bash",
                    "-c",
                    f"source {THEME_LIB!r} && load_colors_file {light_colors!r} && render_all_templates {tpl_copy!r} {out_dir!r}",
                ],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            with open(os.path.join(out_dir, "foot.ini"), "r", encoding="utf-8") as f:
                foot_out = f.read()
            self.assertIn("[colors-light]", foot_out)
            self.assertIn("initial-color-theme=light", foot_out)
            self.assertIn("background=eff1f5", foot_out)

        # Untracked Dunst git symlink check
        ls_dunst = subprocess.run(
            ["git", "-C", REPO, "ls-files", "dotfiles/dunst/"],
            capture_output=True,
            text=True,
        )
        self.assertNotIn("00-hyprvibe-theme.conf", ls_dunst.stdout, "Hardcoded Dunst symlink must be untracked from git")
        with open(os.path.join(REPO, ".gitignore"), "r", encoding="utf-8") as f:
            gi = f.read()
        self.assertIn("00-hyprvibe-theme.conf", gi)

        # Critical Dunst notifications must auto-dismiss on the same timeout as normal notifications
        import configparser
        cp = configparser.ConfigParser()
        cp.read(os.path.join(REPO, "dotfiles/dunst/.config/dunst/dunstrc"), encoding="utf-8")
        normal_t = cp.getint("urgency_normal", "timeout")
        critical_t = cp.getint("urgency_critical", "timeout")
        self.assertGreater(normal_t, 0, "urgency_normal timeout must auto-dismiss")
        self.assertEqual(
            critical_t,
            normal_t,
            f"urgency_critical timeout ({critical_t}) must match urgency_normal ({normal_t}) instead of persisting forever",
        )

    def test_hyprvibe_theme_restarts_stale_wallpaper_changer_daemon(self):
        with tempfile.TemporaryDirectory() as tmp:
            themes = os.path.join(tmp, "themes")
            sb = make_theme_sandbox(tmp, themes_dir=themes)
            home, rt = sb.home, sb.rt
            changer_dir = os.path.join(home, ".config/hypr/scripts")
            os.makedirs(changer_dir)

            # Theme with 1 wallpaper
            mono = os.path.join(themes, "monochrome")
            os.makedirs(os.path.join(mono, "backgrounds"))
            with open(os.path.join(mono, "colors.toml"), "w", encoding="utf-8") as f:
                f.write('mode = "dark"\nbackground = "#000000"\nforeground = "#ffffff"\naccent = "#aaaaaa"\n')
            with open(os.path.join(mono, "backgrounds/mono_1.jpg"), "wb") as f:
                f.write(b"JPG")

            # Fake old daemon running BEFORE changer script timestamp is bumped
            pid_file = os.path.join(rt, "hyprvibe-wallpaper-changer.pid")
            restarted_log = os.path.join(tmp, "restarted.log")
            changer_script = make_exec(
                os.path.join(changer_dir, "wallpaper-changer.sh"),
                f"""
                #!/usr/bin/env bash
                printf 'STARTED\\n' >> {restarted_log!r}
                """,
            )
            # Launch dummy old sleeping process and wait briefly so script mtime can exceed /proc/<pid> mtime
            old_proc = subprocess.Popen(["sleep", "30"])
            try:
                with open(pid_file, "w", encoding="utf-8") as f:
                    f.write(f"{old_proc.pid}\n")
                time.sleep(0.1)
                future_t = time.time() + 120
                os.utime(changer_script, (future_t, future_t))

                env = {**sb.env, "WALLPAPER_PID_FILE": pid_file}
                res = subprocess.run([THEME_BIN, "set", "monochrome"], env=env, capture_output=True, text=True)
                self.assertEqual(res.returncode, 0, res.stderr)

                deadline = time.monotonic() + 2.0
                while time.monotonic() < deadline:
                    if os.path.exists(restarted_log) and old_proc.poll() is not None:
                        break
                    time.sleep(0.05)

                self.assertIsNotNone(old_proc.poll(), "Stale wallpaper-changer PID must be terminated when script is newer")
                self.assertTrue(os.path.exists(restarted_log), "New wallpaper-changer script must be started after terminating stale daemon")
            finally:
                if old_proc.poll() is None:
                    old_proc.kill()
                    old_proc.wait()

    def test_per_theme_fonts_toml_defaults_toml_and_override_pipeline(self):
        # 1. Verify all repo themes provide fonts.toml (heading/body + terminal/gtk)
        repo_themes_dir = os.path.join(REPO, "themes")
        discovered = sorted(
            d for d in os.listdir(repo_themes_dir)
            if os.path.isdir(os.path.join(repo_themes_dir, d))
        )
        self.assertGreaterEqual(len(discovered), 5)
        for t in discovered:
            tdir = os.path.join(repo_themes_dir, t)
            fonts_path = os.path.join(tdir, "fonts.toml")
            self.assertTrue(os.path.isfile(fonts_path), f"Missing fonts.toml in theme {t}")
            with open(fonts_path, "r", encoding="utf-8") as f:
                ftxt = f.read()
            self.assertIn("[roles]", ftxt)
            self.assertIn("[apps]", ftxt)
            if t == "iron-man":
                self.assertIn('heading = "Orbitron"', ftxt)
                self.assertIn('body = "Oxanium"', ftxt)
                self.assertIn('mono = "0xProto Nerd Font"', ftxt)
                self.assertIn('clock = "Audiowide"', ftxt)
                self.assertIn('terminal = "0xProto Nerd Font"', ftxt)
                self.assertIn('gtk = "Oxanium"', ftxt)
                self.assertNotIn("clock = 600", ftxt)
            else:
                self.assertIn('heading = "JetBrainsMono Nerd Font"', ftxt)
                self.assertIn('body = "JetBrainsMono Nerd Font"', ftxt)
                self.assertIn('terminal = "JetBrainsMono Nerd Font"', ftxt)
                self.assertIn('gtk = "JetBrainsMono Nerd Font"', ftxt)
            self.assertFalse(
                os.path.exists(os.path.join(tdir, "shell.overrides.toml")),
                f"Legacy shell.overrides.toml must be removed from {t}",
            )

        # iron-man enables visual effects via clean defaults.toml; other themes default off
        iron_def = os.path.join(repo_themes_dir, "iron-man", "defaults.toml")
        self.assertTrue(os.path.isfile(iron_def), "iron-man must define defaults.toml for special effects")
        with open(iron_def, "r", encoding="utf-8") as f:
            itxt = f.read()
        self.assertIn("enabled = true", itxt)
        self.assertIn('bar-glitch = "combo"', itxt)
        self.assertNotIn("bar-cpu-style", itxt)
        self.assertNotIn("bar-ram-style", itxt)

        # CPU ArcReactorGauge & RAM SiliconDieMatrix are mandatory defaults (not user-configurable settings)
        with open(os.path.join(REPO, "templates/defaults.toml"), "r", encoding="utf-8") as f:
            defaults_toml = f.read()
        self.assertNotIn("bar-cpu-style", defaults_toml)
        self.assertNotIn("bar-ram-style", defaults_toml)
        with open(os.path.join(REPO, "dotfiles/quickshell/.config/quickshell/Backend/Models/SettingsModel.js"), "r", encoding="utf-8") as f:
            settings_model_js = f.read()
        self.assertNotIn("bar-cpu-style", settings_model_js)
        self.assertNotIn("bar-ram-style", settings_model_js)

        # Static foot.ini must NOT hardcode font= after include=
        with open(os.path.join(REPO, "dotfiles/foot/.config/foot/foot.ini"), "r", encoding="utf-8") as f:
            foot_dot = f.read()
        inc_pos = foot_dot.find("include=")
        self.assertNotEqual(inc_pos, -1)
        self.assertNotIn("font=", foot_dot[inc_pos:], "foot.ini must not override included font after include=")

        # Static hyprlock.conf must use $theme_font_heading / $theme_font_body variables
        with open(os.path.join(REPO, "dotfiles/hypr/.config/hypr/hyprlock.conf"), "r", encoding="utf-8") as f:
            lock_dot = f.read()
        self.assertIn("$theme_font_heading", lock_dot)
        self.assertIn("$theme_font_body", lock_dot)

        # 2. Verify sandboxed hyprvibe-theme set merges defaults + per-theme overrides + fonts cleanly
        with tempfile.TemporaryDirectory() as tmp:
            sb = make_theme_sandbox(
                tmp,
                themes_dir=repo_themes_dir,
                extra_env={
                    "DBUS_SESSION_BUS_ADDRESS": "unix:path=/tmp/fake",
                    "REPO_SDDM_DIR": os.path.join(tmp, "no_repo_sddm"),
                },
            )
            sbin, home, state_dir, ov_dir, sddm_dir, env = sb.sbin, sb.home, sb.state_dir, sb.ov_dir, sb.sddm_dir, sb.env

            gs_log = os.path.join(tmp, "gsettings.log")
            make_exec(
                os.path.join(sbin, "gsettings"),
                f"#!/usr/bin/env bash\nprintf '%s\\n' \"$*\" >> {gs_log!r}\n",
            )

            # Seed per-theme font + appearance overrides ONLY for gruvbox
            gruv_ov = os.path.join(ov_dir, "gruvbox")
            os.makedirs(gruv_ov)
            with open(os.path.join(gruv_ov, "fonts.toml"), "w", encoding="utf-8") as f:
                f.write(textwrap.dedent("""
                    [roles]
                    heading = "Adwaita Sans"
                    body = "Hack"

                    [apps]
                    terminal = "0xProto Nerd Font"
                    gtk = "Cantarell"
                """).lstrip())
            with open(os.path.join(gruv_ov, "theme.toml"), "w", encoding="utf-8") as f:
                f.write(textwrap.dedent("""
                    [effects]
                    enabled = true

                    [hyprland]
                    gaps_in = 8
                    rounding = 10
                    blur_enabled = false
                """).lstrip())

            res = subprocess.run([THEME_BIN, "set", "gruvbox"], env=env, capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, f"set gruvbox failed:\n{res.stderr}\n{res.stdout}")

            with open(os.path.join(state_dir, "shell.toml"), "r", encoding="utf-8") as f:
                st_shell = f.read()
            self.assertIn('heading-family = "Adwaita Sans"', st_shell)
            self.assertIn('body-family = "Hack"', st_shell)
            self.assertNotIn("base-size =", st_shell)
            self.assertIn("heading-size = 18", st_shell)
            self.assertIn("body-size = 15", st_shell)
            self.assertIn('enabled = true', st_shell)
            # Ensure structured merge produced zero duplicate [font] sections
            self.assertEqual(st_shell.count("[font]"), 1, f"Duplicate [font] sections in rendered shell.toml:\n{st_shell}")

            with open(os.path.join(state_dir, "foot.ini"), "r", encoding="utf-8") as f:
                st_foot = f.read()
            self.assertIn("font=0xProto Nerd Font:", st_foot)

            with open(os.path.join(state_dir, "hyprlock.conf"), "r", encoding="utf-8") as f:
                st_lock = f.read()
            self.assertIn("$theme_font_heading = Adwaita Sans", st_lock)
            self.assertIn("$theme_font_body = Hack", st_lock)

            with open(os.path.join(state_dir, "hypr-theme.lua"), "r", encoding="utf-8") as f:
                st_hypr = f.read()
            self.assertNotIn("gaps_in", st_hypr)
            self.assertNotIn("rounding", st_hypr)
            self.assertIn("enabled = false", st_hypr)

            with open(gs_log, "r", encoding="utf-8") as f:
                gs_out = f.read()
            self.assertIn("set org.gnome.desktop.interface font-name Cantarell 12", gs_out)

            with open(os.path.join(sddm_dir, "theme.conf"), "r", encoding="utf-8") as f:
                sddm_out = f.read()
            self.assertIn("fontFamily=Oxanium", sddm_out)
            self.assertIn("headingFontFamily=Orbitron", sddm_out)
            self.assertIn("clockFontFamily=Departure Mono", sddm_out)
            self.assertIn("fontSize=15", sddm_out)
            self.assertIn("headingFontSize=14", sddm_out)
            self.assertIn("clockFontSize=55", sddm_out)

            # Switch to iron-man (zero user overrides -> defaults.toml ON, iron-man custom fonts)
            res_im = subprocess.run([THEME_BIN, "set", "iron-man"], env=env, capture_output=True, text=True)
            self.assertEqual(res_im.returncode, 0, res_im.stderr)
            with open(os.path.join(state_dir, "shell.toml"), "r", encoding="utf-8") as f:
                im_shell = f.read()
            self.assertIn('heading-family = "Orbitron"', im_shell)
            self.assertIn('body-family = "Oxanium"', im_shell)
            self.assertIn('mono-family = "0xProto Nerd Font"', im_shell)
            self.assertIn('clock-family = "Audiowide"', im_shell)
            self.assertNotIn('clock-weight =', im_shell)
            self.assertIn('bar-glitch = "combo"', im_shell)
            self.assertIn("enabled = true", im_shell)

            # Disable effects per-theme for iron-man
            im_ov = os.path.join(ov_dir, "iron-man")
            os.makedirs(im_ov)
            with open(os.path.join(im_ov, "theme.toml"), "w", encoding="utf-8") as f:
                f.write("[effects]\nenabled = false\n")
            res_im_off = subprocess.run([THEME_BIN, "set", "iron-man"], env=env, capture_output=True, text=True)
            self.assertEqual(res_im_off.returncode, 0, res_im_off.stderr)
            with open(os.path.join(state_dir, "shell.toml"), "r", encoding="utf-8") as f:
                im_shell_off = f.read()
            self.assertIn("enabled = false", im_shell_off)
            self.assertNotIn("enabled = true", im_shell_off)

            # Verify clean built-in [sizes] defaults emit consistently to both fonts.toml and shell.toml
            # (no competing global font.base-size slider)
            with open(os.path.join(state_dir, "fonts.toml"), "r", encoding="utf-8") as f:
                im_fonts_eff = f.read()
            self.assertIn("[sizes]", im_fonts_eff)
            self.assertIn("heading = 18", im_fonts_eff)
            self.assertIn("body = 15", im_fonts_eff)
            self.assertIn("mono = 15", im_fonts_eff)
            self.assertIn("clock = 16", im_fonts_eff)
            self.assertIn("terminal = 13", im_fonts_eff)
            self.assertIn("gtk = 12", im_fonts_eff)
            self.assertNotIn("base-size =", im_shell_off)
            self.assertIn("heading-size = 18", im_shell_off)
            self.assertIn("body-size = 15", im_shell_off)
            self.assertIn("mono-size = 15", im_shell_off)
            self.assertIn("clock-size = 16", im_shell_off)

            # Verify leading-zero integers (08/09) parse in base-10 without Bash octal errors
            with open(os.path.join(im_ov, "fonts.toml"), "w", encoding="utf-8") as f:
                f.write(textwrap.dedent("""
                    [sizes]
                    clock = 09
                    gtk = 08
                """).lstrip())
            open(gs_log, "w", encoding="utf-8").close()
            res_oct = subprocess.run([THEME_BIN, "set", "iron-man"], env=env, capture_output=True, text=True)
            self.assertEqual(res_oct.returncode, 0, res_oct.stderr + res_oct.stdout)
            with open(os.path.join(state_dir, "shell.toml"), "r", encoding="utf-8") as f:
                oct_shell = f.read()
            self.assertIn("clock-size = 9", oct_shell)
            self.assertIn("heading-size = 18", oct_shell)
            with open(gs_log, "r", encoding="utf-8") as f:
                self.assertIn("font-name Oxanium 8", f.read())

            # Verify explicit per-theme [sizes] + [weights] overrides propagate to shell, foot, hyprlock, GTK, Dunst, and SDDM
            with open(os.path.join(im_ov, "fonts.toml"), "w", encoding="utf-8") as f:
                f.write(textwrap.dedent("""
                    [sizes]
                    heading = 22
                    body = 15
                    mono = 13
                    clock = 18
                    terminal = 14
                    gtk = 10

                    [weights]
                    heading = 600
                    body = 500
                    mono = 700
                    clock = 600
                    terminal = 500
                    gtk = 600
                """).lstrip())
            open(gs_log, "w", encoding="utf-8").close()
            res_sz = subprocess.run([THEME_BIN, "set", "iron-man"], env=env, capture_output=True, text=True)
            self.assertEqual(res_sz.returncode, 0, res_sz.stderr)

            with open(os.path.join(state_dir, "shell.toml"), "r", encoding="utf-8") as f:
                sz_shell = f.read()
            self.assertIn("heading-size = 22", sz_shell)
            self.assertIn("body-size = 15", sz_shell)
            self.assertIn("mono-size = 13", sz_shell)
            self.assertIn("clock-size = 18", sz_shell)
            self.assertIn("heading-weight = 600", sz_shell)
            self.assertIn("body-weight = 500", sz_shell)
            self.assertIn("mono-weight = 700", sz_shell)
            self.assertIn("clock-weight = 600", sz_shell)

            with open(os.path.join(state_dir, "foot.ini"), "r", encoding="utf-8") as f:
                sz_foot = f.read()
            self.assertIn("size=14", sz_foot)
            self.assertIn(":weight=medium:size=14", sz_foot)

            with open(os.path.join(state_dir, "hyprlock.conf"), "r", encoding="utf-8") as f:
                sz_lock = f.read()
            # 96 * 18 / 14 = 123.4 -> 123; 31 * 22 / 19 = 35.9 -> 36; 26 * 15 / 14 = 27.8 -> 28
            self.assertIn("$theme_font_clock_size = 123", sz_lock)
            self.assertIn("$theme_font_heading_size = 36", sz_lock)
            self.assertIn("$theme_font_body_size = 28", sz_lock)

            with open(os.path.join(state_dir, "gtk-appearance.css"), "r", encoding="utf-8") as f:
                sz_gtk = f.read()
            self.assertIn("font-size: 10pt;", sz_gtk)
            self.assertIn("font-weight: 600;", sz_gtk)

            with open(gs_log, "r", encoding="utf-8") as f:
                sz_gs = f.read()
            self.assertIn("font-name Oxanium SemiBold 10", sz_gs)

            dunst_ov = os.path.join(home, ".config/dunst/dunstrc.d/99-hyprvibe-settings.conf")
            with open(dunst_ov, "r", encoding="utf-8") as f:
                sz_dunst = f.read()
            # body = 15 px -> (15*3+2)//4 = 11 pt, body weight = 500 -> Medium
            self.assertIn("font = Oxanium Medium 11", sz_dunst)

            with open(os.path.join(sddm_dir, "theme.conf"), "r", encoding="utf-8") as f:
                sz_sddm = f.read()
            # SDDM fonts and sizes stay statically fixed regardless of desktop font overrides
            self.assertIn("fontSize=15", sz_sddm)
            self.assertIn("headingFontSize=14", sz_sddm)
            self.assertIn("clockFontSize=55", sz_sddm)

    def test_global_vs_per_theme_scope_engine(self):
        repo_themes_dir = os.path.join(REPO, "themes")
        with tempfile.TemporaryDirectory() as tmp:
            sb = make_theme_sandbox(
                tmp,
                themes_dir=repo_themes_dir,
                extra_env={
                    "DBUS_SESSION_BUS_ADDRESS": "unix:path=/tmp/fake",
                    "REPO_SDDM_DIR": os.path.join(tmp, "no_repo_sddm"),
                },
            )
            sbin, state_dir, user_themes, scope_file, gov_dir, sddm_dir, env = (
                sb.sbin, sb.state_dir, sb.user_themes, sb.scope_file, sb.gov_dir, sb.sddm_dir, sb.env
            )

            gs_log = os.path.join(tmp, "gsettings.log")
            make_exec(
                os.path.join(sbin, "gsettings"),
                f"#!/usr/bin/env bash\nprintf '%s\\n' \"$*\" >> {gs_log!r}\n",
            )

            # 1. Fresh-install / absent theme-scope.toml defaults: polkit=0.85, sizes=18/15/15/16/13/12, cursor=26
            res0 = subprocess.run([THEME_BIN, "set", "monochrome"], env=env, capture_output=True, text=True)
            self.assertEqual(res0.returncode, 0, res0.stderr + res0.stdout)
            with open(os.path.join(state_dir, "shell.toml"), "r", encoding="utf-8") as f:
                m_shell = f.read()
            self.assertIn("background-alpha = 0.85", m_shell)
            self.assertIn("heading-size = 18", m_shell)
            self.assertIn("body-size = 15", m_shell)
            self.assertIn("clock-size = 16", m_shell)
            with open(os.path.join(state_dir, "hypr-cursor.lua"), "r", encoding="utf-8") as f:
                self.assertIn('"26"', f.read())

            # 2. fonts = "global" with EMPTY global-overrides/fonts.toml on iron-man -> zero bleed-through
            with open(scope_file, "w", encoding="utf-8") as f:
                f.write('[scope]\nfonts = "global"\nsurfaces = "per-theme"\nhyprland = "per-theme"\n')
            open(gs_log, "w", encoding="utf-8").close()
            res_im = subprocess.run([THEME_BIN, "set", "iron-man"], env=env, capture_output=True, text=True)
            self.assertEqual(res_im.returncode, 0, res_im.stderr + res_im.stdout)

            with open(os.path.join(state_dir, "shell.toml"), "r", encoding="utf-8") as f:
                im_shell = f.read()
            self.assertIn('heading-family = "JetBrainsMono Nerd Font"', im_shell)
            self.assertIn('body-family = "JetBrainsMono Nerd Font"', im_shell)
            self.assertIn('mono-family = "JetBrainsMono Nerd Font"', im_shell)
            self.assertIn('clock-family = "JetBrainsMono Nerd Font"', im_shell)
            self.assertNotIn("Orbitron", im_shell)
            self.assertNotIn("clock-weight =", im_shell)
            # hyprland is still per-theme, so iron-man effects stay ON
            self.assertIn('bar-glitch = "combo"', im_shell)

            with open(os.path.join(state_dir, "fonts.toml"), "r", encoding="utf-8") as f:
                im_fonts = f.read()
            self.assertNotIn("Oxanium", im_fonts)
            self.assertIn("terminal = 13", im_fonts)
            self.assertIn("gtk = 12", im_fonts)

            with open(os.path.join(state_dir, "foot.ini"), "r", encoding="utf-8") as f:
                self.assertIn("font=JetBrainsMono Nerd Font:size=13", f.read())
            with open(os.path.join(state_dir, "hyprlock.conf"), "r", encoding="utf-8") as f:
                self.assertIn("$theme_font_heading = JetBrainsMono Nerd Font", f.read())
            with open(gs_log, "r", encoding="utf-8") as f:
                self.assertIn("font-name JetBrainsMono Nerd Font 12", f.read())
            with open(os.path.join(sddm_dir, "theme.conf"), "r", encoding="utf-8") as f:
                self.assertIn("fontFamily=Oxanium", f.read())

            res_get = subprocess.run([THEME_BIN, "get", "font_heading"], env=env, capture_output=True, text=True)
            self.assertEqual(res_get.returncode, 0, res_get.stderr)
            self.assertEqual(res_get.stdout.strip(), "JetBrainsMono Nerd Font")

            # 3. fonts = "global" with custom global-overrides/fonts.toml (omit apps.gtk) -> new theme inherits cleanly
            with open(os.path.join(gov_dir, "fonts.toml"), "w", encoding="utf-8") as f:
                f.write('[roles]\nbody = "Hack"\n[sizes]\nterminal = 14\n')
            new_theme = os.path.join(user_themes, "brand-new")
            os.makedirs(new_theme)
            with open(os.path.join(new_theme, "colors.toml"), "w", encoding="utf-8") as f:
                f.write('background = "#101010"\nforeground = "#eeeeee"\naccent = "#888888"\n')
            with open(os.path.join(new_theme, "fonts.toml"), "w", encoding="utf-8") as f:
                f.write('[roles]\nbody = "Orbitron"\n')
            open(gs_log, "w", encoding="utf-8").close()
            res_new = subprocess.run([THEME_BIN, "set", "brand-new"], env=env, capture_output=True, text=True)
            self.assertEqual(res_new.returncode, 0, res_new.stderr + res_new.stdout)
            with open(os.path.join(state_dir, "shell.toml"), "r", encoding="utf-8") as f:
                self.assertIn('body-family = "Hack"', f.read())
            with open(os.path.join(state_dir, "foot.ini"), "r", encoding="utf-8") as f:
                self.assertIn("size=14", f.read())
            # Omitted apps.gtk in global mode must NOT leak roles.body ("Hack")
            with open(gs_log, "r", encoding="utf-8") as f:
                self.assertIn("font-name JetBrainsMono Nerd Font 12", f.read())

            # 4. surfaces = "global" + hyprland = "global" with empty hyprland.toml -> zero iron-man effects bleed
            with open(scope_file, "w", encoding="utf-8") as f:
                f.write('[scope]\nfonts = "global"\nsurfaces = "global"\nhyprland = "global"\n')
            with open(os.path.join(gov_dir, "surfaces.toml"), "w", encoding="utf-8") as f:
                f.write('[bar]\ntransparent = true\n')
            res_all = subprocess.run([THEME_BIN, "set", "iron-man"], env=env, capture_output=True, text=True)
            self.assertEqual(res_all.returncode, 0, res_all.stderr + res_all.stdout)
            with open(os.path.join(state_dir, "shell.toml"), "r", encoding="utf-8") as f:
                all_shell = f.read()
            self.assertIn("transparent = true", all_shell)
            self.assertNotIn("bar-glitch", all_shell)
            with open(os.path.join(state_dir, "hypr-theme.lua"), "r", encoding="utf-8") as f:
                self.assertIn("No per-theme Hyprland appearance overrides", f.read())

    def test_semantic_color_roles_defined_and_auto_derived(self):
        import re
        import tomllib

        hex_re = re.compile(r"^#[0-9a-fA-F]{6}$")

        def lum(h):
            vals = [int(h[i:i + 2], 16) / 255.0 for i in (1, 3, 5)]
            lin = [c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4 for c in vals]
            return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]

        def cr(a, b):
            la, lb = sorted([lum(a), lum(b)], reverse=True)
            return (la + 0.05) / (lb + 0.05)

        required_semantic = {
            "accent_alt", "surface", "surface_sunken", "surface_raised",
            "title", "text_subtle", "text_disabled",
            "border", "border_focused", "divider",
            "on_selection", "success", "warning", "error", "info",
        }
        themes_root = os.path.join(REPO, "themes")
        theme_lib = os.path.join(REPO, "bin/lib/theme-engine.sh")
        for tname in sorted(os.listdir(themes_root)):
            cpath = os.path.join(themes_root, tname, "colors.toml")
            if not os.path.isfile(cpath):
                continue
            with open(cpath, "rb") as f:
                data = tomllib.load(f)
            missing = required_semantic - set(data.keys())
            self.assertEqual(missing, set(), f"{tname}/colors.toml missing semantic roles: {missing}")
            for k in required_semantic:
                self.assertRegex(data[k], hex_re, f"{tname}/colors.toml {k} not valid hex: {data[k]!r}")
            self.assertNotEqual(
                data["border"].lower(),
                data["surface_raised"].lower(),
                f"{tname}/colors.toml border collides with surface_raised",
            )
            surf = data["surface"]
            hierarchy = [cr(data[k], surf) for k in ("title", "foreground", "text_subtle", "text_disabled")]
            self.assertEqual(hierarchy, sorted(hierarchy, reverse=True), f"{tname} text contrast hierarchy broken: {hierarchy}")
            self.assertGreaterEqual(cr(data["on_selection"], data["selection"]), 4.5, f"{tname} on_selection < 4.5:1")

        # Verify auto-derivation math, mode switching, bright_foreground preservation, and badge ink tokens
        def blend(fg_hex, bg_hex, pct=34):
            f = [int(fg_hex[i:i + 2], 16) for i in (1, 3, 5)]
            b = [int(bg_hex[i:i + 2], 16) for i in (1, 3, 5)]
            return "#{:02x}{:02x}{:02x}".format(*[(fc * pct + bc * (100 - pct) + 50) // 100 for fc, bc in zip(f, b)])

        for mode, expect_blend, bg, dark_bg, darker_bg, fg, expect_sunken, muted, expect_on_err, expect_bright_fg in (
            ("dark", "black", "#101010", "#111111", "#222222", "#eeeeee", "#222222", "#a1a1a1", "#222222", "#f0f0f0"),
            ("light", "white", "#cccccc", "#bcbcbc", "#b0b0b0", "#1f1f1f", "#bcbcbc", "#6e6e6e", "#cccccc", "#050505"),
        ):
            expect_divider = blend(muted, bg, 34)
            with tempfile.TemporaryDirectory() as tmp:
                cpath = os.path.join(tmp, "colors.toml")
                with open(cpath, "w", encoding="utf-8") as f:
                    if mode == "light":
                        f.write(
                            f'mode = "light"\nbackground = "{bg}"\ndark_background = "{dark_bg}"\n'
                            f'darker_background = "{darker_bg}"\nforeground = "{fg}"\n'
                            f'bright_foreground = "{expect_bright_fg}"\ntitle = "#000000"\n'
                            f'muted = "{muted}"\naccent = "#1f1f1f"\nerror = "#a60000"\n'
                        )
                    else:
                        f.write(
                            f'mode = "dark"\nbackground = "{bg}"\ndark_background = "{dark_bg}"\n'
                            f'darker_background = "{darker_bg}"\nforeground = "{fg}"\n'
                            f'bright_foreground = "{expect_bright_fg}"\ntitle = "#ffffff"\n'
                            f'muted = "{muted}"\naccent = "#55aaee"\nerror = "#fb4934"\n'
                        )
                script = (
                    f"set -euo pipefail; source {theme_lib!r}; load_colors_file {cpath!r}; "
                    "for k in surface surface_sunken surface_raised title bright_foreground text_subtle text_disabled "
                    "border border_focused divider accent_alt on_accent on_selection on_success on_warning on_error "
                    "success warning error info foot_dim_blend; do "
                    'printf "%s=%s\\n" "$k" "${THEME_COLORS[$k]:-}"; done'
                )
                res = subprocess.run(["bash", "-c", script], capture_output=True, text=True)
                self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
                parsed = dict(line.split("=", 1) for line in res.stdout.splitlines() if "=" in line)
                for k, v in parsed.items():
                    if k == "foot_dim_blend":
                        continue
                    self.assertRegex(v, hex_re, f"Derived semantic role {k}={v!r} invalid for mode={mode}")
                self.assertEqual(parsed["foot_dim_blend"], expect_blend)
                self.assertEqual(parsed["surface_sunken"], expect_sunken)
                self.assertEqual(parsed["divider"], expect_divider)
                self.assertEqual(parsed["bright_foreground"], expect_bright_fg)
                self.assertEqual(parsed["on_error"], expect_on_err)
                self.assertGreaterEqual(cr(parsed["on_error"], parsed["error"]), 4.5)

        # Every repo theme must also satisfy >= 4.5:1 on auto-derived badge inks (single batched pass)
        theme_names = [
            tname for tname in sorted(os.listdir(themes_root))
            if os.path.isfile(os.path.join(themes_root, tname, "colors.toml"))
        ]
        batch_script = textwrap.dedent(f"""
            set -euo pipefail
            source {THEME_LIB!r}
            for t in "$@"; do
                load_colors_file {themes_root!r}/"$t"/colors.toml
                printf '%s|' "$t"
                for k in success on_success warning on_warning error on_error; do
                    printf '%s=%s ' "$k" "${{THEME_COLORS[$k]:-}}"
                done
                printf '\\n'
            done
        """)
        res = subprocess.run(["bash", "-c", batch_script, "_", *theme_names], capture_output=True, text=True)
        self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
        for line in res.stdout.splitlines():
            if "|" not in line:
                continue
            tname, kv_part = line.split("|", 1)
            parsed = dict(item.split("=", 1) for item in kv_part.split() if "=" in item)
            for pair in (("on_success", "success"), ("on_warning", "warning"), ("on_error", "error")):
                self.assertGreaterEqual(cr(parsed[pair[0]], parsed[pair[1]]), 4.5, f"{tname} {pair} < 4.5:1")

    def test_wallpaper_palettes_and_helper(self):
        import re
        import struct
        import zlib

        hex_re = re.compile(r"^#[0-9a-fA-F]{6}$")
        themes_root = os.path.join(REPO, "themes")
        helper = os.path.join(REPO, "bin/helpers/wallpaper-theming.sh")
        tm_bin = os.path.join(REPO, "bin/helpers/theme-manager.sh")

        # 1. Every repo theme has a valid, duplicate-free wallpaper.palette (>= 12 stops);
        #    monochrome and monochrome-light contain only pure neutral grayscale stops (R == G == B).
        for tname in sorted(os.listdir(themes_root)):
            tdir = os.path.join(themes_root, tname)
            if not os.path.isfile(os.path.join(tdir, "colors.toml")):
                continue
            ppath = os.path.join(tdir, "wallpaper.palette")
            self.assertTrue(os.path.isfile(ppath), f"{tname} missing wallpaper.palette")
            stops = []
            with open(ppath, "r", encoding="utf-8") as f:
                for line in f:
                    s = line.strip()
                    if not s or s.startswith("#") and not hex_re.match(s):
                        continue
                    self.assertRegex(s, hex_re, f"{tname}/wallpaper.palette invalid line: {s!r}")
                    stops.append(s.lower())
            self.assertGreaterEqual(len(stops), 12, f"{tname}/wallpaper.palette has fewer than 12 stops")
            self.assertEqual(len(stops), len(set(stops)), f"{tname}/wallpaper.palette has duplicate stops")
            if tname in ("monochrome", "monochrome-light"):
                for h in stops:
                    self.assertEqual(h[1:3], h[3:5], f"{tname} stop not grayscale: {h}")
                    self.assertEqual(h[3:5], h[5:7], f"{tname} stop not grayscale: {h}")

        # 2. theme-manager.sh --create copies monochrome wallpaper.palette, and
        #    wallpaper-theming.sh --headless invokes lutgen with full-precision -l=16 CLUT (never -p),
        #    renders .jpg input -> lossless .png, and fails loudly when wallpaper.palette is missing.
        with tempfile.TemporaryDirectory() as tmp:
            user_themes = os.path.join(tmp, "user_themes")
            wall_root = os.path.join(tmp, "walls")
            out_dir = os.path.join(tmp, "out")
            sbin = os.path.join(tmp, "sbin")
            lutgen_log = os.path.join(tmp, "lutgen.log")
            os.makedirs(user_themes)
            os.makedirs(wall_root)
            os.makedirs(out_dir)
            os.makedirs(sbin)

            real_lutgen = shutil.which("lutgen")
            self.assertIsNotNone(real_lutgen, "lutgen binary is required")
            make_exec(
                os.path.join(sbin, "lutgen"),
                f"""
                #!/usr/bin/env bash
                printf '%s\\n' "$*" >> {lutgen_log!r}
                exec {real_lutgen!r} "$@"
                """,
            )

            env = {
                **os.environ,
                "PATH": f"{sbin}:{os.environ['PATH']}",
                "THEMES_DIR": themes_root,
                "USER_THEMES_DIR": user_themes,
                "WALL_ROOT": wall_root,
                "STATE_DIR": os.path.join(tmp, "state"),
            }
            res_c = subprocess.run([tm_bin, "--create", "custom-test"], env=env, capture_output=True, text=True)
            self.assertEqual(res_c.returncode, 0, res_c.stderr + res_c.stdout)
            dst_pal = os.path.join(user_themes, "custom-test", "wallpaper.palette")
            self.assertTrue(os.path.isfile(dst_pal))
            with open(os.path.join(themes_root, "monochrome", "wallpaper.palette"), "rb") as f1, open(dst_pal, "rb") as f2:
                self.assertEqual(f1.read(), f2.read())

            # Minimal valid 4x4 RGB PNG + JPEG (verify .jpg input outputs lossless .png)
            in_png = os.path.join(tmp, "in.png")
            in_jpg = os.path.join(tmp, "photo.jpg")
            raw = b"".join(b"\x00" + b"".join(bytes([60 * x, 60 * y, 128]) for x in range(4)) for y in range(4))
            def chunk(t, d):
                c = t + d
                return struct.pack(">I", len(d)) + c + struct.pack(">I", zlib.crc32(c) & 0xFFFFFFFF)
            ihdr = struct.pack(">IIBBBBB", 4, 4, 8, 2, 0, 0, 0)
            with open(in_png, "wb") as f:
                f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))
            from PIL import Image
            Image.new("RGB", (4, 4), (60, 120, 180)).save(in_jpg, "JPEG")

            res_ok = subprocess.run(
                [helper, "--headless", "--palette", "custom-test", "--files", in_png, in_jpg, "--out-dir", out_dir],
                env=env, capture_output=True, text=True,
            )
            self.assertEqual(res_ok.returncode, 0, res_ok.stderr + res_ok.stdout)
            with open(lutgen_log, "r", encoding="utf-8") as f:
                lutgen_calls = f.read()
            self.assertIn("-l=16", lutgen_calls)
            self.assertIn("--hald-clut", lutgen_calls)
            self.assertNotIn("apply -p", lutgen_calls)
            out_png = os.path.join(out_dir, "in_custom-test.png")
            out_from_jpg = os.path.join(out_dir, "photo_custom-test.png")
            self.assertTrue(os.path.isfile(out_png))
            self.assertTrue(os.path.isfile(out_from_jpg))
            with open(out_from_jpg, "rb") as f:
                self.assertEqual(f.read(8), b"\x89PNG\r\n\x1a\n")

            # Missing wallpaper.palette must fail loudly instead of falling back to preset/colors.toml
            os.remove(dst_pal)
            res_fail = subprocess.run(
                [helper, "--headless", "--palette", "custom-test", "--files", in_png, "--out-dir", out_dir],
                env=env, capture_output=True, text=True,
            )
            self.assertNotEqual(res_fail.returncode, 0)
            self.assertIn("wallpaper.palette", res_fail.stderr + res_fail.stdout)

    def test_theme_manager_promote_user_theme(self):
        tm_bin = os.path.join(REPO, "bin/helpers/theme-manager.sh")
        with tempfile.TemporaryDirectory() as tmp:
            builtin_dir = os.path.join(tmp, "themes")
            user_dir = os.path.join(tmp, "user_themes")
            wall_root = os.path.join(tmp, "walls")
            ov_dir = os.path.join(tmp, "overrides")
            mono_dir = os.path.join(builtin_dir, "monochrome")
            os.makedirs(os.path.join(mono_dir, "backgrounds"))
            os.makedirs(user_dir)
            os.makedirs(wall_root)
            os.makedirs(ov_dir)
            for fname, body in (
                ("colors.toml", 'mode = "dark"\nbackground = "#000000"\nforeground = "#ffffff"\naccent = "#b2b2b2"\n'),
                ("fonts.toml", '[roles]\nbody = "JetBrainsMono Nerd Font"\n'),
                ("wallpaper.palette", "#000000\n#ffffff\n"),
            ):
                with open(os.path.join(mono_dir, fname), "w", encoding="utf-8") as f:
                    f.write(body)

            env = {
                **os.environ,
                "THEMES_DIR": builtin_dir,
                "USER_THEMES_DIR": user_dir,
                "WALL_ROOT": wall_root,
                "HYPRVIBE_THEME_OVERRIDES_DIR": ov_dir,
                "STATE_DIR": os.path.join(tmp, "state"),
            }

            # Create user theme and remove wallpaper.palette to verify seeding on promote
            res_c = subprocess.run([tm_bin, "--create", "solar-ink"], env=env, capture_output=True, text=True)
            self.assertEqual(res_c.returncode, 0, res_c.stderr + res_c.stdout)
            os.remove(os.path.join(user_dir, "solar-ink", "wallpaper.palette"))
            with open(os.path.join(user_dir, "solar-ink", "defaults.toml"), "w", encoding="utf-8") as f:
                f.write("[hyprland]\nborder-width = 2\n")

            # Activate user theme before promoting it so we verify state/theme symlink repointing
            state_dir = env["STATE_DIR"]
            os.makedirs(state_dir, exist_ok=True)
            with open(os.path.join(state_dir, "theme.name"), "w", encoding="utf-8") as f:
                f.write("solar-ink\n")
            os.symlink(os.path.join(user_dir, "solar-ink"), os.path.join(state_dir, "theme"))

            # Refuses promoting a built-in theme
            res_bi = subprocess.run([tm_bin, "--promote", "monochrome"], env=env, capture_output=True, text=True)
            self.assertNotEqual(res_bi.returncode, 0)

            # Promote creates empty backgrounds/, removes user copy, and repoints active theme symlink
            res_p = subprocess.run([tm_bin, "--promote", "solar-ink"], env=env, capture_output=True, text=True)
            self.assertEqual(res_p.returncode, 0, res_p.stderr + res_p.stdout)

            promoted = os.path.join(builtin_dir, "solar-ink")
            self.assertFalse(os.path.exists(os.path.join(user_dir, "solar-ink")))
            self.assertTrue(os.path.islink(os.path.join(state_dir, "theme")))
            self.assertEqual(os.path.realpath(os.path.join(state_dir, "theme")), os.path.realpath(promoted))
            for req in ("colors.toml", "fonts.toml", "wallpaper.palette", "defaults.toml"):
                self.assertTrue(os.path.isfile(os.path.join(promoted, req)), f"missing {req}")
            self.assertEqual(os.listdir(os.path.join(promoted, "backgrounds")), [])

    def test_gtk_marked_slider_css_and_parsing(self):
        gtk4_css = os.path.join(REPO, "dotfiles/gtk-4.0/.config/gtk-4.0/gtk.css")
        gtk4_dark = os.path.join(REPO, "dotfiles/gtk-4.0/.config/gtk-4.0/gtk-dark.css")
        gtk3_css = os.path.join(REPO, "dotfiles/gtk-3.0/.config/gtk-3.0/gtk.css")
        gtk_tpl = os.path.join(REPO, "templates/themed/gtk.css.tpl")

        with open(gtk4_css, "r", encoding="utf-8") as f:
            gtk4_txt = f.read()
        self.assertIn("scale.marks-after:not(.marks-before) > trough > slider", gtk4_txt)
        self.assertIn("transform: none;", gtk4_txt)

        # gtk-dark.css delegates cleanly to GTK4 gtk.css (no duplicated body, keeps GTK4-only boundary)
        with open(gtk4_dark, "r", encoding="utf-8") as f:
            gtk4_dark_txt = f.read().strip()
        self.assertEqual(gtk4_dark_txt, '@import "gtk.css";')

        for path in (gtk3_css, gtk_tpl):
            with open(path, "r", encoding="utf-8") as f:
                txt = f.read()
            self.assertNotIn("transform:", txt, f"GTK3 rejects CSS transform: {path}")

        with tempfile.TemporaryDirectory() as tmp:
            sb = make_theme_sandbox(tmp)
            home, state_dir, env = sb.home, sb.state_dir, sb.env
            env["REPO_SDDM_DIR"] = sb.sddm_dir
            hypr_dir = os.path.join(home, ".config/hyprvibe")
            os.makedirs(hypr_dir, exist_ok=True)

            for rounding, expected_small_r in ((0, 0), (10, 4)):
                with open(os.path.join(hypr_dir, "hypr-global.lua"), "w", encoding="utf-8") as f:
                    f.write(f'-- hyprvibe-settings: {{"rounding": {rounding}}}\n')
                res = subprocess.run([THEME_BIN, "set", "everforest"], env=env, capture_output=True, text=True)
                self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
                with open(os.path.join(state_dir, "gtk-appearance.css"), "r", encoding="utf-8") as f:
                    app_css = f.read()
                self.assertIn("scale.horizontal.marks-after > trough > slider", app_css)
                self.assertIn(f"border-radius: {expected_small_r}px;", app_css)

            # Parse full GTK3 and GTK4 stylesheets (including gtk-dark.css) with zero errors when gi is installed
            for ver, entry_files in (("3.0", (gtk3_css,)), ("4.0", (gtk4_css, gtk4_dark))):
                paths = (os.path.join(state_dir, "gtk.css"), os.path.join(state_dir, "gtk-appearance.css"), *entry_files)
                code = f"""
import sys
try:
    import gi
    gi.require_version("Gtk", "{ver}")
    from gi.repository import Gtk
except Exception:
    sys.exit(0)
errs = []
for path in {paths!r}:
    with open(path, "r", encoding="utf-8") as f:
        data = f.read()
    # Skip @import of relative live paths already validated individually
    cleaned = "\\n".join(ln for ln in data.splitlines() if not ln.strip().startswith("@import "))
    p = Gtk.CssProvider()
    p.connect("parsing-error", lambda _p, _s, err, pth=path: errs.append(f"{{pth}}: {{err}}"))
    try:
        p.load_from_data(cleaned.encode("utf-8"))
    except Exception as exc:
        errs.append(f"{{path}}: {{exc}}")
if errs:
    print("\\n".join(errs))
    sys.exit(1)
"""
                chk = subprocess.run(["python3", "-B", "-c", code], capture_output=True, text=True)
                self.assertEqual(chk.returncode, 0, f"GTK {ver} CSS parse errors: {chk.stdout}{chk.stderr}")

    def test_theme_set_rejects_path_traversal(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = os.path.join(tmp, "home")
            user_themes = os.path.join(home, ".config/hyprvibe/themes")
            evil_dir = os.path.join(tmp, "evil")
            state_dir = os.path.join(home, ".local/state/hyprvibe/current")
            os.makedirs(user_themes)
            os.makedirs(evil_dir)
            os.makedirs(state_dir)
            with open(os.path.join(evil_dir, "colors.toml"), "w", encoding="utf-8") as f:
                f.write('mode = "dark"\nbackground = "#123456"\nforeground = "#ffffff"\naccent = "#abcdef"\n')

            env = {
                **os.environ,
                "HOME": home,
                "USER_HOME": home,
                "THEMES_DIR": os.path.join(tmp, "builtin"),
                "USER_THEMES_DIR": user_themes,
                "STATE_DIR": state_dir,
            }
            for bad_query in ("../../../../evil", "sub/theme", ".", "..", ""):
                res = subprocess.run([THEME_BIN, "set", bad_query], env=env, capture_output=True, text=True)
                self.assertNotEqual(res.returncode, 0, f"expected failure for {bad_query!r}: {res.stdout}{res.stderr}")
            self.assertFalse(os.path.exists(os.path.join(state_dir, "theme.name")))


class TestStageBContracts(unittest.TestCase):
    """Behavioral verification of the Stage B theme compiler, LibreWolf CSS, SDDM, and packaging contracts."""

    def test_theme_compile_golden_idempotent_and_wcag(self):
        compiler = os.path.join(REPO, "bin/lib/theme_compile.py")
        themes_root = os.path.join(REPO, "themes")

        def lum(h):
            vals = [int(h[i:i + 2], 16) / 255.0 for i in (1, 3, 5)]
            lin = [c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4 for c in vals]
            return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]

        def cr(a, b):
            la, lb = sorted([lum(a), lum(b)], reverse=True)
            return (la + 0.05) / (lb + 0.05)

        golden = {
            "catppuccin": {
                "mode": "dark",
                "accent": "#a1a0fa",
                "on_accent": "#181825",
                "background": "#1e1e2e",
                "accent_rgb": "161,160,250",
            },
            "flexoki-light": {
                "mode": "light",
                "accent": "#1c6c66",
                "on_accent": "#fffcf0",
                "background": "#fffcf0",
                "accent_rgb": "28,108,102",
            },
            "monochrome-light": {
                "mode": "light",
                "accent": "#141414",
                "on_accent": "#f2f2f2",
                "background": "#f2f2f2",
                "accent_rgb": "20,20,20",
            },
        }
        with tempfile.TemporaryDirectory() as tmp:
            for theme, expect in golden.items():
                sb = make_theme_sandbox(tmp, themes_dir=themes_root, extra_env={"REPO_SDDM_DIR": os.path.join(tmp, f"repo_sddm_{theme}")})
                r1 = subprocess.run(
                    ["python3", "-S", "-B", compiler, "compile", theme, "--hypr-rounding", "10"],
                    env=sb.env, capture_output=True, text=True,
                )
                self.assertEqual(r1.returncode, 0, r1.stderr)
                meta = dict(line.split("\t", 1) for line in r1.stdout.splitlines() if "\t" in line)
                self.assertEqual(meta["theme_name"], theme)
                self.assertEqual(meta["background"], expect["background"])

                raw = subprocess.run(
                    ["python3", "-S", "-B", compiler, "dump-colors", os.path.join(sb.state_dir, "colors.toml")],
                    env=sb.env, capture_output=True, check=True,
                ).stdout.decode("utf-8")
                parts = raw.split("\0")
                toks = {parts[i]: parts[i + 1] for i in range(0, len(parts) - 1, 2)}
                for k, v in expect.items():
                    self.assertEqual(toks[k], v, f"{theme}: {k}={toks.get(k)!r} != {v!r}")
                self.assertGreaterEqual(cr(toks["on_accent"], toks["accent"]), 4.5)
                self.assertGreaterEqual(cr(toks["foreground"], toks["background"]), 4.5)

                # Unchanged sync-appearance must skip rewriting rendered targets (idempotent atomic_write)
                sddm_conf = os.path.join(sb.sddm_dir, "theme.conf")
                shell_toml = os.path.join(sb.state_dir, "shell.toml")
                gtk_css = os.path.join(sb.state_dir, "gtk-appearance.css")
                before = {p: os.stat(p).st_ino for p in (sddm_conf, shell_toml, gtk_css)}
                r2 = subprocess.run(
                    ["python3", "-S", "-B", compiler, "sync-appearance", "--hypr-rounding", "10"],
                    env=sb.env, capture_output=True, text=True,
                )
                self.assertEqual(r2.returncode, 0, r2.stderr)
                after = {p: os.stat(p).st_ino for p in (sddm_conf, shell_toml, gtk_css)}
                self.assertEqual(before, after, f"{theme}: unchanged sync-appearance rewrote target file(s)")

            # Every non-ANSI role in monochrome-light/colors.toml must remain strictly grayscale (R == G == B)
            import tomllib
            ansi_keys = {
                "red", "yellow", "orange", "green", "cyan", "blue", "magenta", "brown",
                "bright_red", "bright_yellow", "bright_green", "bright_cyan", "bright_blue", "bright_magenta",
            }
            with open(os.path.join(themes_root, "monochrome-light/colors.toml"), "rb") as mf:
                ml_colors = tomllib.load(mf)
            for k, v in ml_colors.items():
                if k in ansi_keys or not (isinstance(v, str) and re.fullmatch(r"#[0-9a-fA-F]{6}", v)):
                    continue
                self.assertEqual(v[1:3].lower(), v[3:5].lower(), f"monochrome-light {k}={v} not grayscale")
                self.assertEqual(v[3:5].lower(), v[5:7].lower(), f"monochrome-light {k}={v} not grayscale")

    def test_cli_list_current_get_and_override_merge(self):
        with tempfile.TemporaryDirectory() as tmp:
            themes_root = os.path.join(REPO, "themes")
            sb = make_theme_sandbox(tmp, themes_dir=themes_root, extra_env={"REPO_SDDM_DIR": os.path.join(tmp, "no_repo_sddm")})

            # Default current before any `set` is monochrome
            cur0 = subprocess.run([THEME_BIN, "current"], env=sb.env, capture_output=True, text=True)
            self.assertEqual((cur0.returncode, cur0.stdout.strip()), (0, "monochrome"))

            # Duplicate name in user_themes must be deduplicated; unique user theme must appear
            for uname in ("catppuccin", "user-extra"):
                ud = os.path.join(sb.user_themes, uname)
                os.makedirs(ud, exist_ok=True)
                with open(os.path.join(ud, "colors.toml"), "w", encoding="utf-8") as f:
                    f.write('background = "#101010"\nforeground = "#eeeeee"\naccent = "#55aaee"\n')

            lst = subprocess.run([THEME_BIN, "list"], env=sb.env, capture_output=True, text=True)
            self.assertEqual(lst.returncode, 0, lst.stderr)
            names = [ln.strip() for ln in lst.stdout.splitlines() if ln.strip()]
            self.assertIn("catppuccin", names)
            self.assertIn("user-extra", names)
            self.assertEqual(names.count("catppuccin"), 1)

            # Partial theme-overrides/<theme>/fonts.toml merges cleanly without clobbering sibling roles
            ov = os.path.join(sb.ov_dir, "everforest")
            os.makedirs(ov, exist_ok=True)
            with open(os.path.join(ov, "fonts.toml"), "w", encoding="utf-8") as f:
                f.write('[roles]\nheading = "Inter"\n[sizes]\nheading = 21\n')

            res = subprocess.run([THEME_BIN, "set", "everforest"], env=sb.env, capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertEqual(subprocess.run([THEME_BIN, "current"], env=sb.env, capture_output=True, text=True).stdout.strip(), "everforest")
            self.assertEqual(subprocess.run([THEME_BIN, "get", "accent"], env=sb.env, capture_output=True, text=True).stdout.strip(), "#a7c080")
            self.assertEqual(subprocess.run([THEME_BIN, "get", "font_heading"], env=sb.env, capture_output=True, text=True).stdout.strip(), "Inter")
            self.assertEqual(subprocess.run([THEME_BIN, "get", "font_body"], env=sb.env, capture_output=True, text=True).stdout.strip(), "JetBrainsMono Nerd Font")
            self.assertNotEqual(subprocess.run([THEME_BIN, "get", "does_not_exist"], env=sb.env, capture_output=True, text=True).returncode, 0)

            with open(os.path.join(sb.state_dir, "shell.toml"), "r", encoding="utf-8") as f:
                st = f.read()
            self.assertIn('heading-family = "Inter"', st)
            self.assertIn("heading-size = 21", st)
            self.assertIn('body-family = "JetBrainsMono Nerd Font"', st)

    def test_required_packages_contains_python(self):
        with open(os.path.join(REPO, "packages/required.txt"), "r", encoding="utf-8") as f:
            pkgs = {ln.strip() for ln in f if ln.strip() and not ln.strip().startswith("#")}
        self.assertIn("python", pkgs)

    def test_librewolf_var_definitions_and_include_expansion(self):
        lw_dir = os.path.join(REPO, "templates/librewolf")
        with open(os.path.join(lw_dir, "librewolf-tokens.css.tpl"), "r", encoding="utf-8") as f:
            tok_tpl = f.read()
        with open(os.path.join(lw_dir, "nova-tokens.css"), "r", encoding="utf-8") as f:
            nova_css = f.read()
        with open(os.path.join(lw_dir, "userChrome.css"), "r", encoding="utf-8") as f:
            chrome_css = f.read()
        with open(os.path.join(lw_dir, "userContent.css"), "r", encoding="utf-8") as f:
            content_css = f.read()

        hv_defs = set(re.findall(r"(--hv-[a-zA-Z0-9-]+)\s*:", tok_tpl))
        all_hv_refs = set(re.findall(r"var\(\s*(--hv-[a-zA-Z0-9-]+)", nova_css + "\n" + chrome_css + "\n" + content_css))
        self.assertEqual(sorted(all_hv_refs - hv_defs), [], "Undefined --hv-* var reference in LibreWolf CSS")
        self.assertEqual(sorted(hv_defs - all_hv_refs), [], "Unused --hv-* token in librewolf-tokens.css.tpl")

        local_defs = hv_defs | set(re.findall(r"(--[a-zA-Z0-9-]+)\s*:", nova_css + "\n" + chrome_css + "\n" + content_css))
        all_refs = set(re.findall(r"var\(\s*(--[a-zA-Z0-9-]+)", nova_css + "\n" + chrome_css + "\n" + content_css))
        self.assertEqual(sorted(all_refs - local_defs), [], "Undefined var(--*) reference in LibreWolf CSS")

        for lineno, line in enumerate(content_css.splitlines(), 1):
            self.assertIsNone(re.search(r"^\s*\*\s*[,{]", line), f"Universal * rule at userContent.css:{lineno}")

        with tempfile.TemporaryDirectory() as tmp:
            sb = make_theme_sandbox(tmp, themes_dir=os.path.join(REPO, "themes"))
            prof = os.path.join(sb.home, ".config/librewolf/librewolf/test.default")
            os.makedirs(prof, exist_ok=True)
            with open(os.path.join(sb.home, ".config/librewolf/librewolf/profiles.ini"), "w", encoding="utf-8") as f:
                f.write("[Profile0]\nName=default\nIsRelative=1\nPath=test.default\nDefault=1\n")
            res = subprocess.run([THEME_BIN, "set", "catppuccin"], env=sb.env, capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, res.stderr)
            for fname in ("userChrome.css", "userContent.css"):
                out_path = os.path.join(prof, "chrome", fname)
                self.assertTrue(os.path.isfile(out_path))
                with open(out_path, "r", encoding="utf-8") as f:
                    body = f.read()
                self.assertNotIn("@include", body)
                self.assertNotIn("hyprvibe-tokens.css", body)
                self.assertIn("--hv-bg: #1e1e2e;", body)
                self.assertIn("--color-accent-primary: var(--hv-accent) !important;", body)

    def test_sddm_ledger_select_offscreen_behavior(self):
        qml6 = shutil.which("qml6")
        if not qml6:
            self.skipTest("qml6 not available")
        sddm_dir = os.path.join(REPO, "dotfiles/sddm/themes/hyprvibe")
        with tempfile.TemporaryDirectory() as tmp:
            driver = os.path.join(tmp, "test_ledger.qml")
            with open(driver, "w", encoding="utf-8") as f:
                f.write(textwrap.dedent("""
                    import QtQuick
                    import "components"
                    Item {
                        width: 400; height: 400
                        QtObject {
                            id: mockSessions
                            property int lastIndex: -1
                            property var rows: [
                                { name: "Weston", exec: "weston" },
                                { name: "Hyprland", exec: "hyprland" },
                                { name: "Hyprland (UWSM)", exec: "uwsm-hyprland" }
                            ]
                            function rowCount() { return rows.length }
                            function index(r, c) { return r }
                            function data(i, role) {
                                if (i < 0 || i >= rows.length) return ""
                                return role === 1 ? rows[i].name : rows[i].exec
                            }
                        }
                        QtObject {
                            id: mockUsers
                            property int lastIndex: -1
                            property var rows: [
                                { real: "", login: "alice" },
                                { real: "Bob Smith", login: "bob" }
                            ]
                            function rowCount() { return rows.length }
                            function index(r, c) { return r }
                            function data(i, role) {
                                if (i < 0 || i >= rows.length) return ""
                                return role === 1 ? rows[i].real : rows[i].login
                            }
                        }
                        LedgerSelect {
                            id: sessSel
                            model: mockSessions
                            primaryRole: 1
                            fallbackRole: 2
                            emptyFallback: "None"
                            preferredTokens: [["uwsm", "hyprland"], ["hyprland"]]
                        }
                        LedgerSelect {
                            id: userSel
                            model: mockUsers
                            primaryRole: 1
                            fallbackRole: 2
                            emptyFallback: "Unknown"
                            preferredExact: "Bob Smith"
                        }
                        Component.onCompleted: {
                            function assertEq(actual, expected, msg) {
                                if (actual !== expected) {
                                    console.error("FAIL:", msg, "actual=", actual, "expected=", expected)
                                    Qt.exit(1)
                                }
                            }
                            assertEq(sessSel.currentIndex, 2, "preferredTokens should pick uwsm+hyprland")
                            assertEq(sessSel.currentValue, "Hyprland (UWSM)", "session display value")
                            assertEq(userSel.currentIndex, 1, "preferredExact should pick Bob Smith")
                            assertEq(userSel.itemText(0), "alice", "fallbackRole when primaryRole empty")
                            assertEq(userSel.itemText(99), "Unknown", "emptyFallback on out-of-range index")
                            mockSessions.lastIndex = 1
                            assertEq(sessSel.resolveDefaultIndex(), 1, "lastIndex wins over preferredTokens")
                            sessSel.open()
                            assertEq(sessSel.isOpen, true, "open()")
                            sessSel.toggle()
                            assertEq(sessSel.isOpen, false, "toggle()")
                            sessSel.selectedIndex = 0
                            assertEq(sessSel.currentValue, "Weston", "explicit selectedIndex")
                            sessSel.close()
                            assertEq(sessSel.isOpen, false, "close()")
                            console.log("LEDGER_SELECT_OK")
                            Qt.quit()
                        }
                    }
                """).lstrip())
            comp_link = os.path.join(tmp, "components")
            os.symlink(os.path.join(sddm_dir, "components"), comp_link)
            env = {**os.environ, "QT_QPA_PLATFORM": "offscreen"}
            res = subprocess.run([qml6, driver], env=env, capture_output=True, text=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
            self.assertIn("LEDGER_SELECT_OK", res.stdout + res.stderr)

    def test_qmltypes_declares_systemcore_and_launchermodel(self):
        qmltypes = os.path.join(
            REPO, "dotfiles/quickshell/.config/quickshell/Launcher/HyprVibeLauncher/hyprvibelauncher.qmltypes"
        )
        self.assertTrue(os.path.isfile(qmltypes))
        with open(qmltypes, "r", encoding="utf-8") as f:
            txt = f.read()
        for sym in ('name: "SystemCore"', 'name: "LauncherModel"', 'exports: ["HyprVibeLauncher/SystemCore 1.0"]', 'exports: ["HyprVibeLauncher/LauncherModel 1.0"]'):
            self.assertIn(sym, txt)


if __name__ == "__main__":
    unittest.main(verbosity=2)
