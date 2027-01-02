#!/usr/bin/env python3
"""Regression tests locking every bug fixed in the HyprVibe audit & refactor."""

import configparser
import hashlib
import os
import shutil
import subprocess
import tempfile
import textwrap
import time
import unittest

from harness import MISC_SH, QS_DIR, REPO, TEMPLATES_DIR, THEME_BIN, THEME_LIB, make_exec, sandbox_env

SYS_SH = os.path.join(REPO, "bin/lib/sys.sh")


class TestAuditRegressions(unittest.TestCase):
    def test_theme_engine_blocks_newline_and_bad_keys(self):
        with tempfile.TemporaryDirectory() as tmp:
            tpl_dir = os.path.join(tmp, "tpls")
            out_dir = os.path.join(tmp, "out")
            os.makedirs(tpl_dir)
            colors = os.path.join(tmp, "colors.toml")
            with open(colors, "w", encoding="utf-8") as f:
                f.write('background = "#101010"\n')
                f.write('foreground = "#eeeeee"\n')
                f.write('accent = "#55aaee"\n')
                f.write('bad|key = "ignored"\n')
            with open(os.path.join(tpl_dir, "t.conf.tpl"), "w", encoding="utf-8") as f:
                f.write("o={{ orange }} br={{ bright_red }} rgb={{ accent_rgb }}\n")

            theme_lib = os.path.join(REPO, "bin/lib/theme-engine.sh")
            res = subprocess.run(
                ["bash", "-c", f"set -euo pipefail; source {theme_lib!r}; load_colors_file {colors!r}; render_all_templates {tpl_dir!r} {out_dir!r}"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            with open(os.path.join(out_dir, "t.conf"), "r", encoding="utf-8") as f:
                out = f.read()
            self.assertNotIn("{{", out)
            self.assertIn("rgb=85,170,238", out)

    def test_install_packages_empty_gpu_vendors_keeps_drivers(self):
        script = textwrap.dedent(f"""
            set -euo pipefail
            source {os.path.join(REPO, "bin/install-packages.sh")!r}
            PACKAGE_PROFILE="arch"
            set_package_files
            detect_cpu_vendor() {{ printf 'amd\\n'; }}
            detect_gpu_vendors_list() {{ :; }}
            is_laptop_chassis() {{ return 0; }}
            detect_bootloader_kind() {{ printf 'systemd-boot\\n'; }}
            PACMAN_PKGS=(mesa vulkan-radeon vulkan-intel nvidia-utils)
            YAY_PKGS=()
            filter_packages_for_hardware
            printf 'PAC=%s\\n' "${{PACMAN_PKGS[*]}}"
        """)
        res = subprocess.run(["bash", "-c", script], capture_output=True, text=True)
        self.assertEqual(res.returncode, 0, res.stderr)
        pac_line = next(ln for ln in res.stdout.splitlines() if ln.startswith("PAC="))
        for drv in ("mesa", "vulkan-radeon", "vulkan-intel", "nvidia-utils"):
            self.assertIn(drv, pac_line)

    def test_install_packages_flat_drops_lib32_vulkan_intel_on_non_intel(self):
        script = textwrap.dedent(f"""
            set -euo pipefail
            source {os.path.join(REPO, "bin/install-packages.sh")!r}
            PACKAGE_PROFILE="arch"
            set_package_files
            echo "PACMAN_LIST=$PACMAN_LIST"
            echo "YAY_LIST=$YAY_LIST"
            detect_cpu_vendor() {{ printf 'amd\\n'; }}
            detect_gpu_vendors_list() {{ printf 'amd\\n'; }}
            is_laptop_chassis() {{ return 0; }}
            detect_bootloader_kind() {{ printf 'systemd-boot\\n'; }}
            PACMAN_PKGS=(mesa vulkan-radeon vulkan-intel lib32-vulkan-intel lib32-vulkan-radeon)
            YAY_PKGS=()
            filter_packages_for_hardware
            printf 'PKGS:%s\\n' "${{PACMAN_PKGS[*]}}"
        """)
        res = subprocess.run(["bash", "-c", script], capture_output=True, text=True)
        self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
        self.assertTrue(res.stdout.find("packages/pacman.txt") != -1, res.stdout)
        self.assertTrue(res.stdout.find("packages/yay.txt") != -1, res.stdout)
        pkgs_line = next(ln for ln in res.stdout.splitlines() if ln.startswith("PKGS:"))
        pkgs = set(pkgs_line.split(":", 1)[1].split())
        self.assertNotIn("lib32-vulkan-intel", pkgs)
        self.assertNotIn("vulkan-intel", pkgs)
        self.assertIn("lib32-vulkan-radeon", pkgs)
        self.assertIn("lib32-mesa", pkgs)

    def test_miscellaneous_enables_services_before_comix_cursors(self):
        with tempfile.TemporaryDirectory() as tmp:
            order_log = os.path.join(tmp, "order.log")
            script = textwrap.dedent(f"""
                set -euo pipefail
                export USER_HOME={tmp!r}
                source {MISC_SH!r}
                sudo() {{ return 0; }}
                install_uosc_stack() {{ :; }}
                setup_plymouth_glitch() {{ :; }}
                setup_grub_theme() {{ :; }}
                configure_flatpak_themes() {{ echo "flatpak" >> {order_log!r}; }}
                configure_gsettings() {{ :; }}
                ensure_yazi_plugins() {{ :; }}
                enable_services() {{ echo "services" >> {order_log!r}; }}
                install_comix_cursors() {{ echo "cursors" >> {order_log!r}; return 1; }}
                main
            """)
            res = subprocess.run(["bash", "-c", script], capture_output=True, text=True)
            self.assertNotEqual(res.returncode, 0)
            with open(order_log, "r", encoding="utf-8") as f:
                steps = [ln.strip() for ln in f if ln.strip()]
            self.assertIn("flatpak", steps)
            self.assertEqual(steps[-2:], ["services", "cursors"])

    def test_miscellaneous_all_completes_services_when_uosc_fails(self):
        with tempfile.TemporaryDirectory() as tmp:
            order_log = os.path.join(tmp, "order.log")
            script = textwrap.dedent(f"""
                set -euo pipefail
                export USER_HOME={tmp!r}
                source {MISC_SH!r}
                sudo() {{ return 0; }}
                setup_plymouth_glitch() {{ echo "plymouth" >> {order_log!r}; }}
                setup_grub_theme() {{ echo "grub" >> {order_log!r}; }}
                configure_flatpak_themes() {{ echo "flatpak" >> {order_log!r}; }}
                configure_gsettings() {{ echo "gsettings" >> {order_log!r}; }}
                enable_services() {{ echo "services" >> {order_log!r}; }}
                install_uosc_stack() {{ echo "uosc" >> {order_log!r}; return 1; }}
                ensure_yazi_plugins() {{ echo "yazi" >> {order_log!r}; }}
                install_comix_cursors() {{ echo "cursors" >> {order_log!r}; }}
                if declare -F ensure_tmux_tpm >/dev/null 2>&1; then
                    echo "UNEXPECTED_TPM_FN" >&2
                    exit 99
                fi
                main --all
            """)
            res = subprocess.run(["bash", "-c", script], capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            self.assertIn("uosc stack failed or rate-limited; continuing with remaining tasks", res.stdout + res.stderr)
            with open(order_log, "r", encoding="utf-8") as f:
                steps = [ln.strip() for ln in f if ln.strip()]
            self.assertEqual(
                steps,
                ["plymouth", "grub", "flatpak", "gsettings", "services", "uosc", "yazi", "cursors"],
            )

            # Standalone --uosc must still return non-zero on failure
            res_uosc = subprocess.run(
                ["bash", "-c", script.replace("main --all", "main --uosc")],
                capture_output=True,
                text=True,
            )
            self.assertNotEqual(res_uosc.returncode, 0)

    def test_hardware_detect_edid_does_not_require_nonzero_file_size(self):
        hw_lib = os.path.join(REPO, "bin", "lib", "hardware-detect.sh")
        with open(hw_lib, "r", encoding="utf-8") as f:
            src = f.read()
        self.assertNotIn('-s "${dir}/edid"', src)
        self.assertIn('[[ -r "${dir}/edid"', src)
        self.assertIn('od -An -N1 -tx1 "${dir}/edid"', src)

        with tempfile.TemporaryDirectory() as tmp:
            drm = os.path.join(tmp, "drm")
            conn_ok = os.path.join(drm, "card1-eDP-1")
            conn_empty = os.path.join(drm, "card1-DP-1")
            os.makedirs(conn_ok)
            os.makedirs(conn_empty)

            with open(os.path.join(conn_ok, "status"), "w", encoding="utf-8") as f:
                f.write("connected\n")
            with open(os.path.join(conn_ok, "modes"), "w", encoding="utf-8") as f:
                f.write("2880x1800\n")
            edid = bytearray(128)
            edid[0:8] = b"\x00\xff\xff\xff\xff\xff\xff\x00"
            edid[18] = 1
            edid[19] = 4  # EDID 1.4
            edid[20] = 0xB0  # digital (bit 7) + 10 bpc (bpc_code = 3)
            edid[21] = 30  # width cm (~243 dpi at 2880px -> scale 1.8)
            edid[22] = 19  # height cm
            with open(os.path.join(conn_ok, "edid"), "wb") as f:
                f.write(edid)

            with open(os.path.join(conn_empty, "status"), "w", encoding="utf-8") as f:
                f.write("connected\n")
            with open(os.path.join(conn_empty, "modes"), "w", encoding="utf-8") as f:
                f.write("1920x1080\n")
            with open(os.path.join(conn_empty, "edid"), "wb") as f:
                pass  # 0-byte empty EDID

            mock_bin = os.path.join(tmp, "bin")
            os.makedirs(mock_bin)
            # Disable hyprctl and edid-decode so sysfs + pure od parser path runs
            make_exec(os.path.join(mock_bin, "pgrep"), "#!/usr/bin/env bash\nexit 1\n")

            env = sandbox_env(tmp, extra_path=mock_bin)
            script = textwrap.dedent(f"""
                set -euo pipefail
                export DRM_SYSFS_DIR={drm!r}
                source {hw_lib!r}
                command() {{
                    if [[ "$1" == "-v" && ( "$2" == "hyprctl" || "$2" == "edid-decode" ) ]]; then
                        return 1
                    fi
                    builtin command "$@"
                }}
                detect_all_monitors_info
            """)
            res = subprocess.run(["bash", "-c", script], env=env, capture_output=True, text=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            lines = {ln.split()[0]: ln for ln in res.stdout.splitlines() if ln.strip()}
            self.assertEqual(lines.get("eDP-1"), "eDP-1 2880 1800 60 1.8 10")
            self.assertEqual(lines.get("DP-1"), "DP-1 1920 1080 60 1.0 8")

            # Live kernel sysfs EDID check (where st_size == 0) if present on host
            import glob
            live_edids = [p for p in glob.glob("/sys/class/drm/card*-*/edid") if os.access(p, os.R_OK)]
            if live_edids:
                live_res = subprocess.run(
                    [
                        "bash",
                        "-c",
                        f'set -euo pipefail; f={live_edids[0]!r}; '
                        '[[ -r "$f" && -n "$(od -An -N1 -tx1 "$f" 2>/dev/null | tr -d \'[:space:]\')" ]] && echo READ_OK || echo READ_EMPTY',
                    ],
                    capture_output=True,
                    text=True,
                    timeout=5,
                )
                self.assertEqual(live_res.returncode, 0, live_res.stderr)

    def test_github_auth_bootstraps_openssh_when_ssh_keygen_missing(self):
        gh_auth = os.path.join(REPO, "bin", "github-auth.sh")
        with tempfile.TemporaryDirectory() as tmp:
            sbin = os.path.join(tmp, "bin")
            os.makedirs(sbin)
            sudo_log = os.path.join(tmp, "sudo.log")
            # Symlink only non-ssh utilities needed by setup_ssh_auth and common.sh
            import shutil
            for tool in ("dirname", "basename", "cat", "awk", "mkdir", "chmod", "touch", "grep", "mktemp", "mv", "rm"):
                real = shutil.which(tool)
                if real:
                    os.symlink(real, os.path.join(sbin, tool))

            # 1) Missing ssh-keygen triggers `sudo pacman -S --needed --noconfirm openssh`,
            #    and once installed proceeds past require_command ssh-keygen.
            script_ok = textwrap.dedent(f"""
                set -euo pipefail
                export HOME={tmp!r}
                export PATH={sbin!r}
                source {gh_auth!r}
                sudo() {{
                    printf '%s\\n' "$*" >> {sudo_log!r}
                    if [[ "$1" == "pacman" && "$*" == *"openssh"* ]]; then
                        cat > {os.path.join(sbin, "ssh-keygen")!r} <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
                        chmod +x {os.path.join(sbin, "ssh-keygen")!r}
                        return 0
                    fi
                    return 0
                }}
                ensure_ssh_dir() {{ :; }}
                generate_key_if_missing() {{ :; }}
                write_ssh_config() {{ :; }}
                check_ssh_agent_status() {{ :; }}
                show_public_keys_if_requested() {{ return 10; }}
                setup_ssh_auth
            """)
            res = subprocess.run(["bash", "-c", script_ok], capture_output=True, text=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            with open(sudo_log, "r", encoding="utf-8") as f:
                calls = f.read()
            self.assertIn("pacman -S --needed --noconfirm openssh", calls)

            # 2) When ssh-keygen is already present, pacman is NOT invoked.
            os.remove(sudo_log)
            res_present = subprocess.run(["bash", "-c", script_ok], capture_output=True, text=True, timeout=10)
            self.assertEqual(res_present.returncode, 0, res_present.stderr + res_present.stdout)
            self.assertFalse(os.path.exists(sudo_log), "sudo pacman must not run when ssh-keygen is already present")

            # 3) Missing ssh-keygen with failing pacman returns non-zero cleanly.
            os.remove(os.path.join(sbin, "ssh-keygen"))
            script_fail = textwrap.dedent(f"""
                set -euo pipefail
                export HOME={tmp!r}
                export PATH={sbin!r}
                source {gh_auth!r}
                sudo() {{
                    printf '%s\\n' "$*" >> {sudo_log!r}
                    return 1
                }}
                ensure_ssh_dir() {{ :; }}
                generate_key_if_missing() {{ :; }}
                write_ssh_config() {{ :; }}
                check_ssh_agent_status() {{ :; }}
                show_public_keys_if_requested() {{ return 10; }}
                setup_ssh_auth
            """)
            res_fail = subprocess.run(["bash", "-c", script_fail], capture_output=True, text=True, timeout=10)
            self.assertNotEqual(res_fail.returncode, 0)
            with open(sudo_log, "r", encoding="utf-8") as f:
                self.assertIn("pacman -S --needed --noconfirm openssh", f.read())

    def test_calculate_replaygain_dry_run_never_executes_rsgain(self):
        with tempfile.TemporaryDirectory() as tmp:
            sbin = os.path.join(tmp, "bin")
            music = os.path.join(tmp, "music")
            os.makedirs(music)
            ran_flag = os.path.join(tmp, "rsgain_ran")
            make_exec(os.path.join(sbin, "rsgain"), f"#!/usr/bin/env bash\ntouch {ran_flag!r}\n")
            env = sandbox_env(tmp, extra_path=sbin)
            res = subprocess.run(
                ["bash", os.path.join(REPO, "bin/helpers/calculate-replaygain.sh"), "--dry-run", f"--dir={music}"],
                env=env,
                capture_output=True,
                text=True,
                timeout=5,
            )
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            self.assertIn("rsgain easy", res.stdout)
            self.assertFalse(os.path.exists(ran_flag), "--dry-run must NEVER invoke real rsgain!")

    def test_curated_package_list_excludes_conflicts_and_includes_required(self):
        with open(os.path.join(REPO, "packages/pacman.txt"), "r", encoding="utf-8") as f:
            pac = {ln.strip() for ln in f if ln.strip() and not ln.strip().startswith("#")}
        with open(os.path.join(REPO, "packages/exclude.txt"), "r", encoding="utf-8") as f:
            excl = {ln.split("#", 1)[0].strip() for ln in f if ln.split("#", 1)[0].strip()}
        with open(os.path.join(REPO, "packages/required.txt"), "r", encoding="utf-8") as f:
            req = {ln.split("#", 1)[0].strip() for ln in f if ln.split("#", 1)[0].strip()}
        self.assertEqual(pac & excl, set(), f"Excluded packages leaked into pacman.txt: {sorted(pac & excl)}")
        self.assertEqual(req - pac, set(), f"Required packages missing from pacman.txt: {sorted(req - pac)}")

    def test_runtime_config_wrapper_and_hypr_lua_contracts(self):
        # 1. Dead legacy shell scripts, polling battery daemon & unused QML components stay removed
        qs_bin_dir = os.path.join(REPO, "dotfiles/quickshell/.local/bin")
        self.assertEqual(os.listdir(qs_bin_dir), ["quickshell"])
        self.assertFalse(os.path.exists(os.path.join(REPO, "dotfiles/hypr/.config/hypr/scripts/battery.sh")))
        for removed_qml in (
            "Frontend/Styles/ControlsStyle.qml",
            "Frontend/Ui/PanelSearchBar.qml",
            "Frontend/Ui/LeadingIconCell.qml",
            "Frontend/Ui/PanelActionButton.qml",
        ):
            self.assertFalse(os.path.exists(os.path.join(QS_DIR, removed_qml)), f"Removed QML still exists: {removed_qml}")

        # Execute the quickshell wrapper logic against a stub target to verify exported Vulkan/jemalloc/QML env
        with tempfile.TemporaryDirectory() as tmp:
            fake_home = os.path.join(tmp, "home")
            os.makedirs(os.path.join(fake_home, ".config/quickshell/Launcher"))
            with open(os.path.join(qs_bin_dir, "quickshell"), "r", encoding="utf-8") as f:
                wrap_src = f.read()
            probe_wrap = make_exec(
                os.path.join(tmp, "qs_wrap_probe.sh"),
                wrap_src.replace('exec /usr/bin/quickshell "$@"', 'env'),
            )
            env = sandbox_env(tmp, home=fake_home)
            for k in ("QSG_RHI_BACKEND", "MALLOC_CONF", "QML_IMPORT_PATH"):
                env.pop(k, None)
            wres = subprocess.run(["bash", probe_wrap], env=env, capture_output=True, text=True, timeout=5)
            self.assertEqual(wres.returncode, 0, wres.stderr)
            exported = dict(ln.split("=", 1) for ln in wres.stdout.splitlines() if "=" in ln)
            self.assertEqual(exported.get("QSG_RHI_BACKEND"), "vulkan")
            self.assertIn("narenas:", exported.get("MALLOC_CONF", ""))
            self.assertIn(os.path.join(fake_home, ".config/quickshell/Launcher"), exported.get("QML_IMPORT_PATH", ""))

        # 2. Execute Hyprland autostart.lua, theme.lua, and rules.lua via Lua mocks
        lua_bin = shutil.which("luajit") or shutil.which("lua")
        if lua_bin:
            hypr_cfg = os.path.join(REPO, "dotfiles/hypr/.config/hypr/config")
            with tempfile.TemporaryDirectory() as tmp:
                probe = os.path.join(tmp, "probe_hypr_cfg.lua")
                with open(probe, "w", encoding="utf-8") as f:
                    f.write(
                        textwrap.dedent(f"""
                            local cmds = {{}}
                            local cfgs = {{}}
                            local layer_rules = {{}}
                            _G.hl = {{
                                on = function(ev, fn) if ev == "hyprland.start" then fn() end end,
                                exec_cmd = function(c) table.insert(cmds, c) end,
                                config = function(t) table.insert(cfgs, t) end,
                                curve = function() end,
                                animation = function() end,
                                layer_rule = function(r) table.insert(layer_rules, r) end,
                                window_rule = function() end,
                            }}
                            dofile({os.path.join(hypr_cfg, "autostart.lua")!r})
                            dofile({os.path.join(hypr_cfg, "theme.lua")!r})
                            dofile({os.path.join(hypr_cfg, "rules.lua")!r})

                            for _, c in ipairs(cmds) do print("CMD=" .. c) end
                            assert(cfgs[1] and cfgs[1].render and cfgs[1].render.direct_scanout == 2, "expected direct_scanout = 2")
                            print("DIRECT_SCANOUT=2")
                            for _, r in ipairs(layer_rules) do
                                local ns = r.match and r.match.namespace or ""
                                print(string.format("LAYER=%s|blur=%s|ignore_alpha=%s", ns, tostring(r.blur), tostring(r.ignore_alpha)))
                            end
                        """).lstrip("\n")
                    )
                env = sandbox_env(tmp)
                lres = subprocess.run([lua_bin, probe], env=env, capture_output=True, text=True, timeout=10)
                self.assertEqual(lres.returncode, 0, lres.stderr + lres.stdout)
                lines = lres.stdout.splitlines()
                cmds = [ln[4:] for ln in lines if ln.startswith("CMD=")]
                self.assertFalse(any("battery.sh" in c for c in cmds), f"battery.sh must not autostart: {cmds}")
                self.assertIn("quickshell &", cmds)
                self.assertFalse(any("QSG_RHI_BACKEND" in c or "MALLOC_CONF" in c for c in cmds), f"autostart.lua must not duplicate QS env: {cmds}")
                self.assertIn("DIRECT_SCANOUT=2", lines)

                layers = {}
                for ln in lines:
                    if ln.startswith("LAYER="):
                        parts = ln[6:].split("|")
                        layers[parts[0]] = dict(p.split("=", 1) for p in parts[1:])
                self.assertNotIn("hyprvibe-settings", layers)
                for blurred_ns in ("hyprvibe-keyboard-panel", "hyprvibe-polkit"):
                    self.assertEqual(layers[blurred_ns]["blur"], "true", blurred_ns)
                    self.assertEqual(layers[blurred_ns]["ignore_alpha"], "0.5", blurred_ns)
                for unblurred_ns in ("hyprvibe-screensaver", "hyprvibe-keyboard-panel-dismiss"):
                    self.assertNotEqual(layers[unblurred_ns]["blur"], "true", unblurred_ns)

        # 3. Structured config contracts: Dunst fullscreen delay, XFCE foot helper, GTK on_accent rendering
        cp = configparser.ConfigParser(interpolation=None)
        cp.read(os.path.join(REPO, "dotfiles/dunst/.config/dunst/dunstrc"), encoding="utf-8")
        self.assertEqual(cp.get("fullscreen_delay_everything", "fullscreen"), "delay")

        fcp = configparser.ConfigParser(interpolation=None)
        fcp.read(os.path.join(REPO, "dotfiles/xfce4/.local/share/xfce4/helpers/foot.desktop"), encoding="utf-8")
        self.assertEqual(fcp.get("Desktop Entry", "X-XFCE-CommandsWithParameter"), "foot -- %s")

        with tempfile.TemporaryDirectory() as tmp:
            colors = os.path.join(tmp, "colors.toml")
            out_css = os.path.join(tmp, "gtk.css")
            with open(colors, "w", encoding="utf-8") as f:
                f.write('background = "#101010"\nforeground = "#eeeeee"\naccent = "#eeeeee"\non_accent = "#111111"\n')
            r_gtk = subprocess.run(
                ["bash", "-c", f"set -euo pipefail; source {THEME_LIB!r}; load_colors_file {colors!r}; render_template {os.path.join(TEMPLATES_DIR, 'gtk.css.tpl')!r} {out_css!r}"],
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertEqual(r_gtk.returncode, 0, r_gtk.stderr)
            with open(out_css, "r", encoding="utf-8") as f:
                gtk_rendered = f.read()
            self.assertIn("#111111", gtk_rendered)
            self.assertNotIn("{{ on_accent }}", gtk_rendered)

    def test_hyprvibe_theme_no_double_wallpaper_transition(self):
        targets_lib = os.path.join(REPO, "bin/lib/theme-targets.sh")
        with tempfile.TemporaryDirectory() as tmp:
            sbin = os.path.join(tmp, "bin")
            usr1_log = os.path.join(tmp, "usr1.log")
            awww_log = os.path.join(tmp, "awww.log")
            pid_file = os.path.join(tmp, "wp.pid")

            make_exec(os.path.join(sbin, "awww"), f"#!/usr/bin/env bash\nprintf '%s\\n' \"$*\" >> {awww_log!r}\n")
            make_exec(os.path.join(sbin, "awww-daemon"), "#!/usr/bin/env bash\nexit 0\n")
            make_exec(
                os.path.join(sbin, "pgrep"),
                "#!/usr/bin/env bash\n[[ \"$*\" == *Hyprland* || \"$*\" == *awww-daemon* ]] && exit 0\nexit 1\n",
            )
            make_exec(os.path.join(sbin, "hyprctl"), "#!/usr/bin/env bash\nprintf '[{\"focused\":true,\"refreshRate\":60}]\\n'\n")

            daemon = subprocess.Popen(
                ["bash", "-c", f'trap "echo GOT_USR1 >> {usr1_log!r}" USR1; while true; do sleep 0.05; done'],
            )
            try:
                with open(pid_file, "w", encoding="utf-8") as f:
                    f.write(f"{daemon.pid}\n")
                env = sandbox_env(tmp, extra_path=sbin, extra={"WALLPAPER_PID_FILE": pid_file})
                script = textwrap.dedent(f"""
                    set -euo pipefail
                    source {THEME_LIB!r}
                    source {targets_lib!r}
                    reload_wallpaper_and_apps "/tmp/fake.png"
                """)
                res = subprocess.run(["bash", "-c", script], env=env, capture_output=True, text=True, timeout=10)
                self.assertEqual(res.returncode, 0, res.stderr + res.stdout)

                deadline = time.monotonic() + 1.5
                while time.monotonic() < deadline and not os.path.exists(usr1_log):
                    time.sleep(0.03)
                self.assertTrue(os.path.exists(usr1_log), "Running wallpaper-changer daemon must receive SIGUSR1")
                self.assertFalse(os.path.exists(awww_log), "awww must NOT fire a second transition when daemon was signaled")
            finally:
                daemon.kill()
                daemon.wait()

            # When no daemon is running and no changer script exists, fallback invokes awww img once
            os.remove(pid_file)
            env_fb = sandbox_env(tmp, extra_path=sbin, extra={"WALLPAPER_PID_FILE": pid_file})
            res_fb = subprocess.run(["bash", "-c", script], env=env_fb, capture_output=True, text=True, timeout=10)
            self.assertEqual(res_fb.returncode, 0, res_fb.stderr + res_fb.stdout)
            deadline = time.monotonic() + 1.5
            while time.monotonic() < deadline and not os.path.exists(awww_log):
                time.sleep(0.03)
            self.assertTrue(os.path.exists(awww_log), "Fallback awww img must run when no daemon is active")
            with open(awww_log, "r", encoding="utf-8") as f:
                self.assertIn("img /tmp/fake.png", f.read())

    def test_sys_sh_headless_primitives(self):
        with tempfile.TemporaryDirectory() as tmp:
            # 1. Headless contract: sys.sh must not pull in TUI/gum helpers
            headless_chk = subprocess.run(
                ["bash", "-c", f"set -euo pipefail; source {SYS_SH!r}; ! declare -F ui_gum_confirm >/dev/null 2>&1"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(headless_chk.returncode, 0, "sys.sh must remain headless without TUI helpers")

            # 2. detect_distro_id across cachyos, arch, id_like=arch, unsupported ubuntu, and missing file
            for name, body, expect_rc, expect_id in (
                ("cachy", 'ID=cachyos\nPRETTY_NAME="CachyOS"\n', 0, "cachyos"),
                ("arch", 'ID=arch\nPRETTY_NAME="Arch Linux"\n', 0, "arch"),
                ("like", 'ID=endeavouros\nID_LIKE=arch\nPRETTY_NAME="EndeavourOS"\n', 0, "arch"),
                ("ubuntu", 'ID=ubuntu\nPRETTY_NAME="Ubuntu"\n', 1, ""),
            ):
                p = os.path.join(tmp, f"os-{name}")
                with open(p, "w", encoding="utf-8") as f:
                    f.write(body)
                r = subprocess.run(
                    ["bash", "-c", f"source {SYS_SH!r}; OS_RELEASE_FILE={p!r} detect_distro_id; rc=$?; printf 'RC=%d ID=%s\\n' \"$rc\" \"$DETECTED_DISTRO_ID\""],
                    capture_output=True,
                    text=True,
                )
                self.assertIn(f"RC={expect_rc} ID={expect_id}", r.stdout)

            r_miss = subprocess.run(
                ["bash", "-c", f"source {SYS_SH!r}; OS_RELEASE_FILE={os.path.join(tmp, 'missing')!r} detect_distro_id"],
                capture_output=True,
                text=True,
            )
            self.assertNotEqual(r_miss.returncode, 0)

            # 3. verify_sha256: lowercase match, uppercase match, mismatch, and invalid format
            payload = os.path.join(tmp, "payload.bin")
            with open(payload, "wb") as f:
                f.write(b"hyprvibe-sys-test-payload\n")
            digest = hashlib.sha256(b"hyprvibe-sys-test-payload\n").hexdigest()
            for candidate, expect_ok in (
                (digest, True),
                (digest.upper(), True),
                ("0" * 64, False),
                ("not-a-sha256", False),
            ):
                r = subprocess.run(
                    ["bash", "-c", f"source {SYS_SH!r}; verify_sha256 {payload!r} {candidate!r}"],
                    capture_output=True,
                    text=True,
                )
                self.assertEqual(r.returncode == 0, expect_ok, f"verify_sha256({candidate!r}): {r.stderr}")

            # 4. resolve_user_home honors USER_HOME and falls back cleanly when unset
            fake_home = os.path.join(tmp, "custom_home")
            r_uh = subprocess.run(
                ["bash", "-c", f"source {SYS_SH!r}; USER_HOME={fake_home!r} resolve_user_home"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(r_uh.returncode, 0)
            self.assertEqual(r_uh.stdout.strip(), fake_home)

            r_fb = subprocess.run(
                ["bash", "-c", f"unset USER_HOME; source {SYS_SH!r}; resolve_user_home"],
                capture_output=True,
                text=True,
            )
            self.assertEqual(r_fb.returncode, 0)
            self.assertTrue(os.path.isabs(r_fb.stdout.strip()))

            # 5. is_allowed_hyprvibe_dir accepts only canonical roots and rejects traversal/root
            for cand, hdir, expect_ok in (
                (os.path.join(fake_home, "hyprvibe"), fake_home, True),
                (os.path.join(fake_home, ".local/share/hyprvibe"), fake_home, True),
                (os.path.join(fake_home, "Downloads/hyprvibe"), fake_home, False),
                (os.path.join(fake_home, "hyprvibe/../evil"), fake_home, False),
                ("/hyprvibe", "/", False),
            ):
                r = subprocess.run(
                    ["bash", "-c", f"source {SYS_SH!r}; is_allowed_hyprvibe_dir {cand!r} {hdir!r}"],
                    capture_output=True,
                    text=True,
                )
                self.assertEqual(r.returncode == 0, expect_ok, f"is_allowed_hyprvibe_dir({cand!r}, {hdir!r})")

    def test_install_uosc_stack_replaces_cleanly_preserves_configs_and_strips_binaries(self):
        import hashlib
        import zipfile

        with tempfile.TemporaryDirectory() as tmp:
            fake_home = os.path.join(tmp, "home")
            repo_link_target = os.path.join(tmp, "repo_target.lua")
            with open(repo_link_target, "w", encoding="utf-8") as f:
                f.write("-- old symlink target\n")

            mpv_dir = os.path.join(fake_home, ".config/mpv")
            os.makedirs(os.path.join(mpv_dir, "scripts/uosc"), exist_ok=True)
            os.makedirs(os.path.join(mpv_dir, "script-opts"), exist_ok=True)
            stale_file = os.path.join(mpv_dir, "scripts/uosc/stale.lua")
            with open(stale_file, "w", encoding="utf-8") as f:
                f.write("-- stale\n")
            os.symlink(repo_link_target, os.path.join(mpv_dir, "scripts/thumbfast.lua"))
            with open(os.path.join(mpv_dir, "script-opts/uosc.conf"), "w", encoding="utf-8") as f:
                f.write("custom=uosc\n")
            with open(os.path.join(mpv_dir, "script-opts/thumbfast.conf"), "w", encoding="utf-8") as f:
                f.write("custom=tf\n")

            fixtures = os.path.join(tmp, "fixtures")
            os.makedirs(fixtures)
            zpath = os.path.join(fixtures, "uosc.zip")
            with zipfile.ZipFile(zpath, "w") as zf:
                zf.writestr("scripts/uosc/main.lua", "open_subtitles_api_key = 'stock',\n")
                info = zipfile.ZipInfo("scripts/uosc/bin/ziggy-linux")
                info.external_attr = 0o755 << 16
                zf.writestr(info, b"linux-bin")
                zf.writestr("scripts/uosc/bin/ziggy-darwin", b"darwin-bin")
                zf.writestr("scripts/uosc/bin/ziggy-windows.exe", b"win-bin")
                zf.writestr("fonts/uosc_icons.otf", b"font-bytes")
            tf_path = os.path.join(fixtures, "thumbfast.lua")
            with open(tf_path, "w", encoding="utf-8") as f:
                f.write("-- new thumbfast\n")

            def sha256(p):
                with open(p, "rb") as fh:
                    return hashlib.sha256(fh.read()).hexdigest()

            zsha = sha256(zpath)
            tsha = sha256(tf_path)
            rel_json = os.path.join(fixtures, "uosc_release.json")
            import json
            with open(rel_json, "w", encoding="utf-8") as f:
                json.dump({
                    "tag_name": "9.9.9",
                    "assets": [
                        {
                            "name": "uosc.zip",
                            "browser_download_url": "https://github.com/tomasklaen/uosc/releases/download/9.9.9/uosc.zip",
                            "digest": f"sha256:{zsha}",
                        },
                        {
                            "name": "uosc.conf",
                            "browser_download_url": "https://github.com/tomasklaen/uosc/releases/download/9.9.9/uosc.conf",
                            "digest": f"sha256:{zsha}",
                        },
                    ],
                }, f)
            script = textwrap.dedent(f"""
                set -euo pipefail
                USER_HOME={fake_home!r} source {MISC_SH!r}
                THUMBFAST_LUA_SHA256={tsha!r}
                download_file() {{
                    local url="$1" dest="$2"
                    case "$url" in
                        *releases/latest) cp {rel_json!r} "$dest" ;;
                        *uosc.zip) cp {zpath!r} "$dest" ;;
                        *thumbfast.lua) cp {tf_path!r} "$dest" ;;
                        *) echo "UNEXPECTED_DOWNLOAD=$url" >&2; return 1 ;;
                    esac
                }}
                install_uosc_stack
            """)
            res = subprocess.run(["bash", "-c", script], capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            self.assertFalse(os.path.exists(stale_file), "stale file inside scripts/uosc/ must be removed")
            self.assertTrue(os.path.isfile(os.path.join(mpv_dir, "scripts/uosc/bin/ziggy-linux")))
            self.assertFalse(os.path.exists(os.path.join(mpv_dir, "scripts/uosc/bin/ziggy-darwin")))
            self.assertFalse(os.path.exists(os.path.join(mpv_dir, "scripts/uosc/bin/ziggy-windows.exe")))
            tf_dest = os.path.join(mpv_dir, "scripts/thumbfast.lua")
            self.assertFalse(os.path.islink(tf_dest), "symlinked thumbfast.lua must be replaced with a real file")
            with open(repo_link_target, "r", encoding="utf-8") as f:
                self.assertEqual(f.read(), "-- old symlink target\n")
            with open(os.path.join(mpv_dir, "script-opts/uosc.conf"), "r", encoding="utf-8") as f:
                self.assertEqual(f.read(), "custom=uosc\n")
            with open(os.path.join(mpv_dir, "script-opts/thumbfast.conf"), "r", encoding="utf-8") as f:
                self.assertEqual(f.read(), "custom=tf\n")

            bad_key = subprocess.run(
                ["bash", "-c", script.replace("install_uosc_stack", "OPEN_SUBTITLES_KEY='bad|key' install_uosc_stack")],
                capture_output=True,
                text=True,
            )
            self.assertNotEqual(bad_key.returncode, 0)
            self.assertIn("Invalid characters in OPEN_SUBTITLES_KEY", bad_key.stdout + bad_key.stderr)

            # Untrusted download URL must fail closed
            bad_url_json = os.path.join(fixtures, "uosc_bad_url.json")
            with open(bad_url_json, "w", encoding="utf-8") as f:
                json.dump({
                    "tag_name": "9.9.9",
                    "assets": [{
                        "name": "uosc.zip",
                        "browser_download_url": "https://evil.invalid/uosc.zip",
                        "digest": f"sha256:{zsha}",
                    }],
                }, f)
            bad_url = subprocess.run(
                ["bash", "-c", script.replace(repr(rel_json), repr(bad_url_json))],
                capture_output=True,
                text=True,
            )
            self.assertNotEqual(bad_url.returncode, 0)
            self.assertIn("Untrusted uosc.zip download URL", bad_url.stdout + bad_url.stderr)

            # Missing SHA-256 digest must fail closed
            no_sha_json = os.path.join(fixtures, "uosc_no_sha.json")
            with open(no_sha_json, "w", encoding="utf-8") as f:
                json.dump({
                    "tag_name": "9.9.9",
                    "assets": [{
                        "name": "uosc.zip",
                        "browser_download_url": "https://github.com/tomasklaen/uosc/releases/download/9.9.9/uosc.zip",
                    }],
                }, f)
            no_sha = subprocess.run(
                ["bash", "-c", script.replace(repr(rel_json), repr(no_sha_json))],
                capture_output=True,
                text=True,
            )
            self.assertNotEqual(no_sha.returncode, 0)
            self.assertIn("Missing or invalid SHA-256 digest for uosc.zip", no_sha.stdout + no_sha.stderr)

    def test_wave3_boot_setup_zsh_modular_and_nvim_colorscheme_override(self):
        import shutil

        # 1. boot-setup.sh extracted, executable, sourced by miscellaneous.sh
        boot_lib = os.path.join(REPO, "bin/lib/boot-setup.sh")
        self.assertTrue(os.path.isfile(boot_lib))
        self.assertTrue(os.access(boot_lib, os.X_OK), "boot-setup.sh must be executable")
        with open(MISC_SH, "r", encoding="utf-8") as f:
            misc_src = f.read()
        self.assertIn('BOOT_SETUP_LIB="${SCRIPT_DIR}/lib/boot-setup.sh"', misc_src)
        self.assertIn('source "$BOOT_SETUP_LIB"', misc_src)
        boot_check = subprocess.run(
            [
                "bash",
                "-c",
                f"set -euo pipefail; source {MISC_SH!r}; "
                "for fn in detect_gpu_drivers configure_mkinitcpio_plymouth_and_kms setup_grub_theme setup_plymouth_glitch; do "
                'declare -F "$fn" >/dev/null || exit 1; done',
            ],
            capture_output=True,
            text=True,
        )
        self.assertEqual(boot_check.returncode, 0, boot_check.stderr + boot_check.stdout)

        # 2. .zshrc exits 0 with missing cmake-helpers.zsh/.zshrc.local, and loads helpers when present
        if shutil.which("zsh"):
            zshrc_path = os.path.join(REPO, "dotfiles/shell-config/.zshrc")
            cmake_src = os.path.join(REPO, "dotfiles/shell-config/.config/zsh/cmake-helpers.zsh")
            with tempfile.TemporaryDirectory() as tmp:
                home = os.path.join(tmp, "home")
                os.makedirs(os.path.join(home, ".local/share/zinit/zinit.git/.git"), exist_ok=True)
                os.symlink(zshrc_path, os.path.join(home, ".zshrc"))
                env = os.environ.copy()
                env.update({"HOME": home, "ZDOTDIR": home, "TERM": "xterm-256color"})
                res_absent = subprocess.run(["zsh", "-c", 'source "$HOME/.zshrc"'], env=env, capture_output=True, text=True, timeout=15)
                self.assertEqual(res_absent.returncode, 0, res_absent.stderr + res_absent.stdout)
                self.assertNotIn("cpg", res_absent.stdout)

                zsh_cfg = os.path.join(home, ".config/zsh")
                os.makedirs(zsh_cfg, exist_ok=True)
                os.symlink(cmake_src, os.path.join(zsh_cfg, "cmake-helpers.zsh"))
                res_present = subprocess.run(
                    [
                        "zsh",
                        "-c",
                        'source "$HOME/.zshrc"; for fn in cnew cbuild crebuild crun cclean; do typeset -f "$fn" >/dev/null || exit 1; done',
                    ],
                    env=env,
                    capture_output=True,
                    text=True,
                    timeout=15,
                )
                self.assertEqual(res_present.returncode, 0, res_present.stderr + res_present.stdout)

        # 3. nvim config/theme.lua reads optional nvim_colorscheme only for active disk theme
        if shutil.which("nvim"):
            lua_dir = os.path.join(REPO, "dotfiles/nvim/.config/nvim/lua")
            with tempfile.TemporaryDirectory() as tmp:
                colors_path = os.path.join(tmp, "colors.toml")
                theme_path = os.path.join(tmp, "theme.name")
                with open(colors_path, "w", encoding="utf-8") as f:
                    f.write('background = "#111111"\nnvim_colorscheme = "desert"\nnvim_plugin = "my-plugin"\n')
                with open(theme_path, "w", encoding="utf-8") as f:
                    f.write("custom-theme\n")
                lua_probe = (
                    f"package.path = {lua_dir!r} .. '/?.lua;' .. package.path; "
                    "local t = require('config.theme'); "
                    f"t.colors_file = {colors_path!r}; t.theme_file = {theme_path!r}; "
                    "local ov = t.read_colors_overrides(); "
                    "assert(ov.colorscheme == 'desert', 'bad cs'); "
                    "assert(ov.plugin == 'my-plugin', 'bad plugin'); "
                    "t.apply_theme(); "
                    "local cs_active = vim.g.colors_name or ''; "
                    "t.apply_theme('gruvbox'); "
                    "local cs_explicit = vim.g.colors_name or ''; "
                    "print('PROBE=' .. cs_active .. '|' .. cs_explicit)"
                )
                res_nvim = subprocess.run(
                    ["nvim", "--headless", "-u", "NONE", "-c", f"lua {lua_probe}", "-c", "qa!"],
                    capture_output=True,
                    text=True,
                    timeout=15,
                )
                self.assertEqual(res_nvim.returncode, 0, res_nvim.stderr + res_nvim.stdout)
                combined = res_nvim.stdout + res_nvim.stderr
                self.assertIn("PROBE=desert|", combined)
                self.assertNotIn("PROBE=desert|desert", combined)

    def test_stow_package_needs_stow_large_output_no_sigpipe(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake_bin = os.path.join(tmp, "bin")
            dot_dir = os.path.join(tmp, "dotfiles")
            home_dir = os.path.join(tmp, "home")
            os.makedirs(fake_bin)
            os.makedirs(os.path.join(dot_dir, "pkg"))
            os.makedirs(home_dir)
            make_exec(
                os.path.join(fake_bin, "stow"),
                """
                #!/usr/bin/env bash
                printf 'LINK: .config/foo => bar\\n'
                python3 -B -c 'print("WARNING: pad line " * 4000)'
                """,
            )
            stow_script = os.path.join(REPO, "bin/stow-dotfiles.sh")
            env = {**os.environ, "PATH": f"{fake_bin}:{os.environ['PATH']}"}
            res = subprocess.run(
                [
                    "bash",
                    "-c",
                    f'set -euE -o pipefail; source {stow_script!r}; DOTFILES_DIR={dot_dir!r}; USER_HOME={home_dir!r}; package_needs_stow pkg',
                ],
                env=env,
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertEqual(res.returncode, 0, f"expected needs-stow=0 without SIGPIPE: rc={res.returncode} {res.stderr}")

    def test_wallpaper_theming_headless_same_stem_collision(self):
        helper = os.path.join(REPO, "bin/helpers/wallpaper-theming.sh")
        with tempfile.TemporaryDirectory() as tmp:
            fake_bin = os.path.join(tmp, "bin")
            themes_dir = os.path.join(tmp, "themes")
            mono_dir = os.path.join(themes_dir, "demo")
            out_dir = os.path.join(tmp, "out")
            os.makedirs(fake_bin)
            os.makedirs(mono_dir)
            os.makedirs(out_dir)
            with open(os.path.join(mono_dir, "colors.toml"), "w", encoding="utf-8") as f:
                f.write('background = "#000000"\nforeground = "#ffffff"\naccent = "#888888"\n')
            with open(os.path.join(mono_dir, "wallpaper.palette"), "w", encoding="utf-8") as f:
                f.write("#000000\n#ffffff\n")
            bg_jpg = os.path.join(tmp, "bg.jpg")
            bg_png = os.path.join(tmp, "bg.png")
            for p in (bg_jpg, bg_png):
                with open(p, "wb") as f:
                    f.write(b"fake-image")
            make_exec(
                os.path.join(fake_bin, "lutgen"),
                """
                #!/usr/bin/env bash
                out=''
                while [[ $# -gt 0 ]]; do
                  if [[ "$1" == '-o' ]]; then out="$2"; shift 2; else shift; fi
                done
                printf 'ok' > "$out"
                """,
            )
            env = {
                **os.environ,
                "PATH": f"{fake_bin}:{os.environ['PATH']}",
                "THEMES_DIR": themes_dir,
                "USER_THEMES_DIR": os.path.join(tmp, "user_themes"),
                "STATE_DIR": os.path.join(tmp, "state"),
            }
            res = subprocess.run(
                [helper, "--headless", "--palette", "demo", "--files", bg_jpg, bg_png, "--out-dir", out_dir],
                env=env,
                capture_output=True,
                text=True,
                timeout=15,
            )
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            self.assertEqual(sorted(os.listdir(out_dir)), ["bg_demo (copy).png", "bg_demo.png"])

    def test_runtime_dir_fallback_avoids_tmp(self):
        aria2d = os.path.join(REPO, "dotfiles/aria2/.local/bin/hyprvibe-aria2d")
        theme_bin = os.path.join(REPO, "bin/hyprvibe-theme")
        theme_targets = os.path.join(REPO, "bin/lib/theme-targets.sh")
        dmenu_cpp = os.path.join(REPO, "dotfiles/quickshell/.config/quickshell/Launcher/engine/hyprvibe-dmenu.cpp")
        uid = os.getuid()
        for path in (aria2d, theme_bin, theme_targets, dmenu_cpp):
            with open(path, "r", encoding="utf-8") as f:
                src = f.read()
            self.assertNotIn("/tmp/hyprvibe-aria2-${UID}", src)
            self.assertNotIn("/tmp/hyprvibe-${UID}", src)
            self.assertNotIn("/tmp/hyprvibe-", src)
            self.assertNotIn(f"/tmp/hyprvibe-{uid}", src)

        with tempfile.TemporaryDirectory() as tmp:
            fake_bin = os.path.join(tmp, "bin")
            home = os.path.join(tmp, "home")
            state_home = os.path.join(tmp, "state_home")
            os.makedirs(fake_bin)
            os.makedirs(os.path.join(home, ".config/aria2"))
            os.makedirs(state_home)
            with open(os.path.join(home, ".config/aria2/aria2.conf"), "w", encoding="utf-8") as f:
                f.write("enable-rpc=true\n")
            make_exec(
                os.path.join(fake_bin, "aria2c"),
                """
                #!/usr/bin/env bash
                printf '%s\\n' "$@"
                """,
            )
            env = {k: v for k, v in os.environ.items() if k != "XDG_RUNTIME_DIR"}
            env.update({
                "PATH": f"{fake_bin}:{os.environ['PATH']}",
                "HOME": home,
                "USER_HOME": home,
                "XDG_CONFIG_HOME": os.path.join(home, ".config"),
                "XDG_STATE_HOME": state_home,
                "STATE_DIR": os.path.join(state_home, "hyprvibe/current"),
            })
            res_a = subprocess.run([aria2d], env=env, capture_output=True, text=True)
            self.assertEqual(res_a.returncode, 0, res_a.stderr + res_a.stdout)
            expected_rt = os.path.join(state_home, "hyprvibe/run")
            self.assertIn(f"--conf-path={expected_rt}/aria2-runtime.conf", res_a.stdout)
            self.assertEqual(os.stat(expected_rt).st_mode & 0o777, 0o700)

            res_t = subprocess.run([theme_bin, "sync-appearance"], env=env, capture_output=True, text=True)
            self.assertEqual(res_t.returncode, 0, res_t.stderr + res_t.stdout)
            self.assertTrue(os.path.exists(os.path.join(expected_rt, "hyprvibe-theme.lock")))

    def test_theme_compile_sanitizes_font_newlines_and_escapes_toml(self):
        import sys
        import tomllib
        with tempfile.TemporaryDirectory() as tmp:
            home = os.path.join(tmp, "home")
            state = os.path.join(home, ".local/state/hyprvibe/current")
            ov = os.path.join(home, ".config/hyprvibe/theme-overrides/monochrome")
            os.makedirs(ov, exist_ok=True)
            os.makedirs(os.path.join(home, ".config/dunst/dunstrc.d"), exist_ok=True)
            with open(os.path.join(ov, "fonts.toml"), "w", encoding="utf-8") as f:
                f.write('[roles]\nbody = "Evil\\n[global]\\nbackground = #ff0000"\nheading = "Quote\\"Font\\tX"\n')
            env = {
                **os.environ,
                "HOME": home,
                "USER_HOME": home,
                "XDG_CONFIG_HOME": os.path.join(home, ".config"),
                "XDG_DATA_HOME": os.path.join(home, ".local/share"),
                "STATE_DIR": state,
                "HYPRVIBE_NO_DAEMONS": "1",
                "SDDM_THEME_DIR": "",
                "REPO_SDDM_DIR": "",
            }
            res = subprocess.run(
                [sys.executable, "-S", "-B", os.path.join(REPO, "bin/lib/theme_compile.py"), "compile", "monochrome"],
                env=env,
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            dunst_cfg = os.path.join(home, ".config/dunst/dunstrc.d/99-hyprvibe-settings.conf")
            with open(dunst_cfg, "r", encoding="utf-8") as f:
                dunst_txt = f.read()
            dunst_lines = [ln.strip() for ln in dunst_txt.splitlines()]
            self.assertFalse(any(ln.startswith("background") for ln in dunst_lines), dunst_txt)
            self.assertEqual(dunst_lines.count("[global]"), 1, dunst_txt)
            for fname in ("fonts.toml", "shell.toml"):
                with open(os.path.join(state, fname), "rb") as f:
                    tomllib.load(f)

    def test_boot_setup_nvidia_kms_mkinitcpio_and_grub(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake_bin = os.path.join(tmp, "bin")
            mk_conf = os.path.join(tmp, "mkinitcpio.conf")
            grub_single = os.path.join(tmp, "grub-single")
            grub_double = os.path.join(tmp, "grub-double")
            tmp_dir = os.path.join(tmp, "tmp")
            os.makedirs(fake_bin)
            os.makedirs(tmp_dir)
            with open(mk_conf, "w", encoding="utf-8") as f:
                f.write("MODULES=()\nHOOKS=(base udev autodetect block filesystems)\n")
            with open(grub_single, "w", encoding="utf-8") as f:
                f.write("GRUB_CMDLINE_LINUX_DEFAULT='loglevel=3'\n")
            with open(grub_double, "w", encoding="utf-8") as f:
                f.write('GRUB_CMDLINE_LINUX_DEFAULT="loglevel=3 quiet"\n')

            boot_lib = os.path.join(REPO, "bin/lib/boot-setup.sh")

            # Case A: active nvidia driver
            make_exec(
                os.path.join(fake_bin, "lspci"),
                "#!/usr/bin/env bash\nprintf '01:00.0 VGA compatible controller: NVIDIA AD107\\n\\tKernel driver in use: nvidia\\n'\n",
            )
            make_exec(os.path.join(fake_bin, "pacman"), "#!/usr/bin/env bash\nexit 0\n")
            script_a = f"""
                set -euo pipefail
                export PATH="{fake_bin}:$PATH"
                export TMP_DIR="{tmp_dir}" MKINITCPIO_CONF="{mk_conf}"
                source "{boot_lib}"
                detect_gpu_drivers
                configure_mkinitcpio_plymouth_and_kms
                _inject_quiet_splash_file "{grub_single}"
                _inject_quiet_splash_file "{grub_double}"
            """
            res_a = subprocess.run(["bash", "-c", script_a], capture_output=True, text=True)
            self.assertEqual(res_a.returncode, 0, res_a.stderr + res_a.stdout)
            self.assertEqual(
                res_a.stdout.strip().splitlines(),
                ["nvidia", "nvidia_modeset", "nvidia_uvm", "nvidia_drm"],
            )
            with open(mk_conf, "r", encoding="utf-8") as f:
                mk_txt = f.read()
            self.assertIn("MODULES=(nvidia nvidia_modeset nvidia_uvm nvidia_drm)", mk_txt)
            self.assertIn("HOOKS=(base udev plymouth autodetect block filesystems)", mk_txt)
            with open(grub_single, "r", encoding="utf-8") as f:
                self.assertEqual(f.read().strip(), "GRUB_CMDLINE_LINUX_DEFAULT='loglevel=3 quiet splash'")
            with open(grub_double, "r", encoding="utf-8") as f:
                self.assertEqual(f.read().strip(), 'GRUB_CMDLINE_LINUX_DEFAULT="loglevel=3 quiet splash"')

            # Case B: fresh install still on nouveau, nvidia-open-dkms already installed
            make_exec(
                os.path.join(fake_bin, "lspci"),
                "#!/usr/bin/env bash\nprintf '01:00.0 VGA compatible controller: NVIDIA AD107\\n\\tKernel driver in use: nouveau\\n'\n",
            )
            make_exec(
                os.path.join(fake_bin, "pacman"),
                "#!/usr/bin/env bash\nprintf 'nvidia-open-dkms\\nmesa\\n'\n",
            )
            res_b = subprocess.run(
                ["bash", "-c", f'set -euo pipefail; export PATH="{fake_bin}:$PATH"; source "{boot_lib}"; detect_gpu_drivers'],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res_b.returncode, 0, res_b.stderr + res_b.stdout)
            self.assertEqual(
                res_b.stdout.strip().splitlines(),
                ["nvidia", "nvidia_modeset", "nvidia_uvm", "nvidia_drm"],
            )

            # Case C: AMD amdgpu host
            make_exec(
                os.path.join(fake_bin, "lspci"),
                "#!/usr/bin/env bash\nprintf '03:00.0 VGA compatible controller: AMD Radeon\\n\\tKernel driver in use: amdgpu\\n'\n",
            )
            res_c = subprocess.run(
                ["bash", "-c", f'set -euo pipefail; export PATH="{fake_bin}:$PATH"; source "{boot_lib}"; detect_gpu_drivers'],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res_c.returncode, 0, res_c.stderr + res_c.stdout)
            self.assertEqual(res_c.stdout.strip().splitlines(), ["amdgpu"])

    def test_gparted_wrapper_scale_xhost_and_pidof_guard(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake_bin = os.path.join(tmp, "bin")
            log_file = os.path.join(tmp, "calls.log")
            os.makedirs(fake_bin)
            wrapper = os.path.join(REPO, "dotfiles/gparted/.local/bin/gparted")
            make_exec(
                os.path.join(fake_bin, "hyprctl"),
                '#!/usr/bin/env bash\nprintf \'[{"focused":true,"scale":1.5}]\\n\'\n',
            )
            make_exec(
                os.path.join(fake_bin, "gsettings"),
                "#!/usr/bin/env bash\nprintf \"'Adwaita'\\n\"\n",
            )
            make_exec(
                os.path.join(fake_bin, "xhost"),
                f'#!/usr/bin/env bash\nif (( $# == 0 )); then printf "access control enabled\\n"; else printf "XHOST:%s\\n" "$*" >> "{log_file}"; fi\n',
            )
            make_exec(
                os.path.join(fake_bin, "pkexec"),
                f'#!/usr/bin/env bash\nprintf "PKEXEC:%s\\n" "$*" >> "{log_file}"\n',
            )
            make_exec(os.path.join(fake_bin, "pidof"), "#!/usr/bin/env bash\nexit 1\n")

            env = {**os.environ, "PATH": f"{fake_bin}:{os.environ['PATH']}", "DISPLAY": ":0"}
            res = subprocess.run([wrapper, "/dev/null"], env=env, capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            with open(log_file, "r", encoding="utf-8") as f:
                calls = f.read()
            self.assertIn("XHOST:+SI:localuser:root", calls)
            self.assertIn("PKEXEC:--disable-internal-agent /usr/bin/env DISPLAY=:0 GDK_SCALE=2 GDK_DPI_SCALE=0.75", calls)
            self.assertIn("/usr/bin/gparted /dev/null", calls)
            self.assertIn("XHOST:-SI:localuser:root", calls)

            # When gpartedbin is already running, wrapper exits immediately without xhost/pkexec
            os.unlink(log_file)
            make_exec(os.path.join(fake_bin, "pidof"), "#!/usr/bin/env bash\nprintf '1234\\n'\n")
            res2 = subprocess.run([wrapper], env=env, capture_output=True, text=True)
            self.assertEqual(res2.returncode, 0, res2.stderr + res2.stdout)
            self.assertFalse(os.path.exists(log_file))

    def test_theme_assets_installer_seed_sync_and_font(self):
        with tempfile.TemporaryDirectory() as tmp:
            src_theme = os.path.join(tmp, "src")
            dst_theme = os.path.join(tmp, "dst")
            fonts_dir = os.path.join(tmp, "sddm-fonts")
            user_home = os.path.join(tmp, "home")
            user_font = os.path.join(user_home, ".local/share/fonts/hyprvibe-extra/DepartureMono-Regular.otf")
            os.makedirs(os.path.join(src_theme, "components"))
            os.makedirs(os.path.join(dst_theme, "assets"))
            os.makedirs(os.path.dirname(user_font))
            with open(os.path.join(src_theme, "Main.qml"), "w", encoding="utf-8") as f:
                f.write("// new main\n")
            with open(os.path.join(dst_theme, "stale.qml"), "w", encoding="utf-8") as f:
                f.write("// stale\n")
            with open(os.path.join(dst_theme, "theme.conf"), "w", encoding="utf-8") as f:
                f.write("live=1\n")
            with open(os.path.join(dst_theme, "assets/default-bg.png"), "wb") as f:
                f.write(b"IMG")
            with open(user_font, "wb") as f:
                f.write(b"OTFDATA")

            installer = os.path.join(REPO, "bin/theme-assets-installer.sh")
            seed_conf = os.path.join(tmp, "seed.conf")
            script = f"""
                set -euo pipefail
                export USER_HOME="{user_home}" SDDM_SYS_FONTS_DIR="{fonts_dir}"
                source "{installer}"
                resolve_target_user() {{ printf '__hyprvibe_sandbox__\\n'; }}
                run_root() {{
                    local -a _args=()
                    local _a
                    for _a in "$@"; do
                        [[ "$_a" == --chown=* ]] && continue
                        _args+=("$_a")
                    done
                    if [[ "${{_args[0]:-}}" == "install" ]]; then
                        local -a _inst=()
                        while (( ${{#_args[@]}} > 0 )); do
                            if [[ "${{_args[0]}}" == "-o" || "${{_args[0]}}" == "-g" ]]; then
                                _args=("${{_args[@]:2}}")
                                continue
                            fi
                            _inst+=("${{_args[0]}}")
                            _args=("${{_args[@]:1}}")
                        done
                        "${{_inst[@]}}"
                        return
                    fi
                    "${{_args[@]}}"
                }}
                seed_sddm_theme_conf "{seed_conf}"
                sync_sddm_theme_code "{src_theme}" "{dst_theme}"
                sync_sddm_clock_font
            """
            res = subprocess.run(["bash", "-c", script], capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            with open(seed_conf, "r", encoding="utf-8") as f:
                self.assertIn("fontFamily=Oxanium", f.read())
            self.assertTrue(os.path.isfile(os.path.join(dst_theme, "Main.qml")))
            self.assertFalse(os.path.exists(os.path.join(dst_theme, "stale.qml")))
            with open(os.path.join(dst_theme, "theme.conf"), "r", encoding="utf-8") as f:
                self.assertEqual(f.read(), "live=1\n")
            with open(os.path.join(dst_theme, "assets/default-bg.png"), "rb") as f:
                self.assertEqual(f.read(), b"IMG")
            with open(os.path.join(fonts_dir, "DepartureMono-Regular.otf"), "rb") as f:
                self.assertEqual(f.read(), b"OTFDATA")


if __name__ == "__main__":
    unittest.main(verbosity=2)
