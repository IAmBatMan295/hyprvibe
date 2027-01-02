#!/usr/bin/env python3
import os
import re
import shutil
import subprocess
import tempfile
import textwrap
import time
import tomllib
import unittest

from harness import MISC_SH, REPO, THEME_LIB, make_exec, sandbox_env

MPV_CONF = os.path.join(REPO, "dotfiles/mpv/.config/mpv/mpv.conf")
SCREEN_RECORD = os.path.join(REPO, "dotfiles/hypr/.config/hypr/scripts/screen-record.sh")
ZSHRC_PATH = os.path.join(REPO, "dotfiles/shell-config/.zshrc")
CMAKE_HELPERS_ZSH = os.path.join(REPO, "dotfiles/shell-config/.config/zsh/cmake-helpers.zsh")
TMUX_CONF = os.path.join(REPO, "dotfiles/tmux/.config/tmux/tmux.conf")
BINDS_LUA = os.path.join(REPO, "dotfiles/hypr/.config/hypr/config/binds.lua")
RMPC_CONF = os.path.join(REPO, "dotfiles/rmpc/.config/rmpc/config.ron")
PACMAN_TXT = os.path.join(REPO, "packages/pacman.txt")
YAY_TXT = os.path.join(REPO, "packages/yay.txt")


class TestSystemUpgrades(unittest.TestCase):
    def test_mpv_config_uses_vulkan_gpu_next_and_hwdec(self):
        if not shutil.which("mpv"):
            self.skipTest("mpv binary not installed")

        with tempfile.TemporaryDirectory() as tmp:
            probe_out = os.path.join(tmp, "props.txt")
            lua_probe = os.path.join(tmp, "probe.lua")
            with open(lua_probe, "w", encoding="utf-8") as f:
                f.write(
                    f"""
mp.register_event("file-loaded", function()
    local fh = assert(io.open({probe_out!r}, "w"))
    fh:write("vo=" .. tostring(mp.get_property("vo")) .. "\\n")
    fh:write("gpu-api=" .. tostring(mp.get_property("gpu-api")) .. "\\n")
    fh:write("hwdec=" .. tostring(mp.get_property("hwdec")) .. "\\n")
    fh:close()
    mp.command("quit")
end)
"""
                )

            # Run without overriding --vo so mpv.conf's own vo/gpu-api/hwdec are measured.
            res = subprocess.run(
                [
                    "mpv",
                    "--no-config",
                    f"--include={MPV_CONF}",
                    f"--script={lua_probe}",
                    "--frames=1",
                    "--msg-level=all=warn",
                    "av://lavfi:color=c=black:s=64x64:d=0.2",
                ],
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            with open(probe_out, "r", encoding="utf-8") as f:
                props = dict(line.strip().split("=", 1) for line in f if "=" in line)

            self.assertEqual(props.get("vo"), "gpu-next")
            self.assertEqual(props.get("gpu-api"), "vulkan")
            self.assertEqual(props.get("hwdec"), "auto-safe")

    def test_screen_record_uses_gpu_screen_recorder_and_clean_stop(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = os.path.join(tmp, "home")
            rt = os.path.join(tmp, "runtime")
            mock_bin = os.path.join(tmp, "bin")
            os.makedirs(home, exist_ok=True)
            os.makedirs(rt, exist_ok=True)
            os.makedirs(mock_bin, exist_ok=True)

            args_log = os.path.join(tmp, "gsr_args.log")
            sig_log = os.path.join(tmp, "gsr_sig.log")
            notify_log = os.path.join(tmp, "notify.log")
            choice_file = os.path.join(tmp, "menu_choice.txt")

            make_exec(
                os.path.join(mock_bin, "hyprctl"),
                """#!/usr/bin/env bash
printf '[{"name":"DP-1","width":2880,"height":1800,"focused":true}]\n'
""",
            )
            make_exec(
                os.path.join(mock_bin, "hyprvibe-dmenu"),
                f"""#!/usr/bin/env bash
cat "{choice_file}"
""",
            )
            make_exec(
                os.path.join(mock_bin, "notify-send"),
                f"""#!/usr/bin/env bash
printf '%s\\n' "$*" >> "{notify_log}"
""",
            )
            make_exec(
                os.path.join(mock_bin, "gpu-screen-recorder"),
                f"""#!/usr/bin/env bash
printf '%s\\n' "$*" > "{args_log}"
trap 'echo SIGINT > "{sig_log}"; exit 0' INT TERM
while true; do sleep 0.1; done
""",
            )

            env = sandbox_env(tmp, home=home, runtime_dir=rt, extra={"PATH": f"{mock_bin}:/usr/bin:/bin"})

            # 1) Start 1080p recording
            with open(choice_file, "w", encoding="utf-8") as f:
                f.write("1080p • Lossless\n")
            r1 = subprocess.run([SCREEN_RECORD], env=env, capture_output=True, text=True, timeout=10)
            self.assertEqual(r1.returncode, 0, r1.stderr + r1.stdout)

            for _ in range(30):
                if os.path.isfile(args_log):
                    break
                time.sleep(0.05)
            with open(args_log, "r", encoding="utf-8") as f:
                gsr_args = f.read().strip()

            self.assertIn("-w DP-1", gsr_args)
            self.assertIn("-s 1728x1080", gsr_args)
            self.assertIn("-f 60", gsr_args)
            self.assertIn("-c mkv", gsr_args)
            self.assertIn("-a default_output", gsr_args)
            self.assertIn("-tune performance", gsr_args)
            self.assertIn("-fm vfr", gsr_args)
            self.assertIn("-fallback-cpu-encoding yes", gsr_args)
            self.assertIn(os.path.join(home, "Pictures/Recordings/recording-"), gsr_args)

            # 2) Toggle script again -> must send SIGINT cleanly and remove pidfile
            r2 = subprocess.run([SCREEN_RECORD], env=env, capture_output=True, text=True, timeout=10)
            self.assertEqual(r2.returncode, 0, r2.stderr + r2.stdout)
            with open(sig_log, "r", encoding="utf-8") as f:
                self.assertEqual(f.read().strip(), "SIGINT")
            self.assertFalse(any(name.endswith(".pid") for name in os.listdir(rt)))

            # 3) Native profile preserves unscaled resolution
            os.remove(args_log)
            os.remove(sig_log)
            with open(choice_file, "w", encoding="utf-8") as f:
                f.write("Native • Lossless\n")
            r3 = subprocess.run([SCREEN_RECORD], env=env, capture_output=True, text=True, timeout=10)
            self.assertEqual(r3.returncode, 0, r3.stderr + r3.stdout)
            for _ in range(30):
                if os.path.isfile(args_log):
                    break
                time.sleep(0.05)
            with open(args_log, "r", encoding="utf-8") as f:
                native_args = f.read().strip()
            self.assertIn("-w DP-1", native_args)
            self.assertNotIn("-s 1728x1080", native_args)
            # Clean stop
            subprocess.run([SCREEN_RECORD], env=env, capture_output=True, text=True, timeout=10)

            # 4) Missing both gpu-screen-recorder & wf-recorder exits non-zero cleanly
            os.remove(os.path.join(mock_bin, "gpu-screen-recorder"))
            env_empty = env.copy()
            env_empty["PATH"] = mock_bin
            r4 = subprocess.run([SCREEN_RECORD], env=env_empty, capture_output=True, text=True, timeout=10)
            self.assertNotEqual(r4.returncode, 0)

    def test_packages_and_services_drop_preload_and_track_ytdlp_gsr(self):
        with open(YAY_TXT, "r", encoding="utf-8") as f:
            yay_pkgs = {line.strip() for line in f if line.strip() and not line.strip().startswith("#")}
        with open(PACMAN_TXT, "r", encoding="utf-8") as f:
            pacman_pkgs = {line.strip() for line in f if line.strip() and not line.strip().startswith("#")}

        self.assertNotIn("preload", yay_pkgs)
        self.assertIn("yt-dlp", pacman_pkgs)
        self.assertIn("gpu-screen-recorder", pacman_pkgs)
        self.assertNotIn("wf-recorder", pacman_pkgs)

        with tempfile.TemporaryDirectory() as tmp:
            enabled_log = os.path.join(tmp, "enabled.log")
            script = f"""
set -euo pipefail
export USER_HOME={tmp!r}
source {MISC_SH!r}
sudo() {{
    if [[ "$1" == "systemctl" && "$2" == "enable" ]]; then
        printf 'system:%s\\n' "$3" >> {enabled_log!r}
    elif [[ "$1" == "tee" ]]; then
        cat >/dev/null
    fi
    return 0
}}
systemctl() {{
    if [[ "$1" == "list-unit-files" ]]; then
        return 0
    elif [[ "$1" == "--user" && "$2" == "list-unit-files" ]]; then
        return 0
    elif [[ "$1" == "--user" && "$2" == "enable" ]]; then
        printf 'user:%s\\n' "$3" >> {enabled_log!r}
    fi
    return 0
}}
ufw() {{ return 0; }}
enable_services
"""
            res = subprocess.run(["bash", "-c", script], capture_output=True, text=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            with open(enabled_log, "r", encoding="utf-8") as f:
                svcs = {line.strip() for line in f if line.strip()}

            self.assertNotIn("system:preload.service", svcs)
            self.assertIn("system:NetworkManager.service", svcs)
            self.assertIn("system:sddm.service", svcs)
            self.assertIn("system:bluetooth.service", svcs)
            self.assertIn("user:aria2.service", svcs)
            self.assertIn("user:mpd.service", svcs)

    def test_enable_services_writes_iwd_backend_without_stopping_wpa_supplicant(self):
        with tempfile.TemporaryDirectory() as tmp:
            mock_bin = os.path.join(tmp, "bin")
            os.makedirs(mock_bin, exist_ok=True)
            make_exec(os.path.join(mock_bin, "iwctl"), "#!/usr/bin/env bash\nexit 0\n")

            sudo_log = os.path.join(tmp, "sudo.log")
            iwd_conf = os.path.join(tmp, "99-wifi-backend-iwd.conf")
            script = f"""
set -euo pipefail
export USER_HOME={tmp!r}
export PATH={mock_bin!r}:"$PATH"
source {MISC_SH!r}
sudo() {{
    printf '%s\\n' "$*" >> {sudo_log!r}
    if [[ "$1" == "tee" && "$2" == "/etc/NetworkManager/conf.d/99-wifi-backend-iwd.conf" ]]; then
        cat > {iwd_conf!r}
    elif [[ "$1" == "tee" ]]; then
        cat >/dev/null
    fi
    return 0
}}
systemctl() {{
    return 0
}}
ufw() {{ return 0; }}
enable_services
"""
            res = subprocess.run(["bash", "-c", script], capture_output=True, text=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            with open(sudo_log, "r", encoding="utf-8") as f:
                calls = f.read()
            self.assertIn("systemctl disable iwd.service", calls)
            self.assertNotIn("stop wpa_supplicant.service", calls)
            self.assertTrue(os.path.isfile(iwd_conf), "99-wifi-backend-iwd.conf was not written")
            with open(iwd_conf, "r", encoding="utf-8") as f:
                self.assertEqual(f.read(), "[device]\nwifi.backend=iwd\n")

    def test_zsh_zoxide_eza_bat_and_fzf_tab_previews(self):
        for tool in ("zsh", "zoxide", "eza", "bat"):
            if not shutil.which(tool):
                self.skipTest(f"{tool} binary not installed")

        with tempfile.TemporaryDirectory() as tmp:
            home = os.path.join(tmp, "home")
            zinit_git = os.path.join(home, ".local/share/zinit/zinit.git/.git")
            sample_dir = os.path.join(tmp, "sample_dir")
            os.makedirs(zinit_git, exist_ok=True)
            os.makedirs(sample_dir, exist_ok=True)
            sample_file = os.path.join(sample_dir, "hello.txt")
            with open(sample_file, "w", encoding="utf-8") as f:
                f.write("hello_from_bat_preview_line\n")

            os.symlink(ZSHRC_PATH, os.path.join(home, ".zshrc"))

            env = os.environ.copy()
            env.update({"HOME": home, "ZDOTDIR": home, "TERM": "xterm-256color"})
            probe_cmd = rf"""
source "$HOME/.zshrc"
echo "HAS_ZOXIDE=$(typeset -f z >/dev/null && echo yes || echo no)"
echo "BAT_THEME=$BAT_THEME"
echo "LS_ALIAS=$(alias ls || true)"
zstyle -L ':fzf-tab:complete:*:*' fzf-preview
"""
            res = subprocess.run(["zsh", "-c", probe_cmd], env=env, capture_output=True, text=True, timeout=15)
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            out = res.stdout

            self.assertIn("HAS_ZOXIDE=yes", out)
            self.assertIn("BAT_THEME=ansi", out)
            self.assertIn("eza", [ln for ln in out.splitlines() if ln.startswith("LS_ALIAS=")][0])

            # Execute actual configured fzf-preview expression against BOTH a directory and a file.
            zstyle_line = [ln for ln in out.splitlines() if "fzf-preview" in ln][-1]
            # zstyle -L format: zstyle ':fzf-tab:complete:*:*' fzf-preview '<cmd>'
            preview_expr = zstyle_line.split("fzf-preview ", 1)[1].strip()
            if (preview_expr.startswith("'") and preview_expr.endswith("'")) or (
                preview_expr.startswith('"') and preview_expr.endswith('"')
            ):
                preview_expr = preview_expr[1:-1]
            preview_expr = preview_expr.replace("'\"'\"'", "'")

            dir_prev = subprocess.run(
                ["zsh", "-c", f'realpath={sample_dir!r}; {preview_expr}'],
                env=env,
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertEqual(dir_prev.returncode, 0, dir_prev.stderr + dir_prev.stdout)
            self.assertIn("hello.txt", dir_prev.stdout)

            file_prev = subprocess.run(
                ["zsh", "-c", f'realpath={sample_file!r}; {preview_expr}'],
                env=env,
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertEqual(file_prev.returncode, 0, file_prev.stderr + file_prev.stdout)
            self.assertIn("hello_from_bat_preview_line", file_prev.stdout)

    def test_gaming_package_separated_and_git_delta_removed(self):
        # dotfiles/git (git-delta) and local-llm helper must be removed from the repo
        self.assertFalse(os.path.exists(os.path.join(REPO, "dotfiles/git")))
        self.assertFalse(os.path.exists(os.path.join(REPO, "bin/helpers/local-llm.sh")))
        # dotfiles/gaming must hold gamemode.ini + optional Hyprland gaming.lua rule
        self.assertTrue(os.path.isfile(os.path.join(REPO, "dotfiles/gaming/.config/gamemode.ini")))
        self.assertTrue(os.path.isfile(os.path.join(REPO, "dotfiles/gaming/.config/hypr/config/gaming.lua")))
        self.assertTrue(os.path.isfile(os.path.join(REPO, "dotfiles/extras/.config/hypr/config/extras.lua")))

        with tempfile.TemporaryDirectory() as tmp:
            home = os.path.join(tmp, "home")
            os.makedirs(home, exist_ok=True)
            env = os.environ.copy()
            env.update({"HOME": home, "USER_HOME": home, "HYPRVIBE_SKIP_LAUNCHER_BUILD": "1"})

            # Flat stow (no profile flag) MUST stow gaming, extras, and aria2 cleanly
            res_stow = subprocess.run(
                ["bash", os.path.join(REPO, "bin/stow-dotfiles.sh")],
                env=env,
                capture_output=True,
                text=True,
                timeout=15,
            )
            self.assertEqual(res_stow.returncode, 0, res_stow.stderr + res_stow.stdout)
            self.assertTrue(os.path.islink(os.path.join(home, ".config/gamemode.ini")))
            self.assertTrue(os.path.islink(os.path.join(home, ".config/hypr/config/gaming.lua")))
            self.assertTrue(os.path.islink(os.path.join(home, ".config/hypr/config/extras.lua")))
            self.assertTrue(os.path.exists(os.path.join(home, ".config/aria2")))

            # Legacy --profile flag must be rejected once profiles are removed
            res_legacy = subprocess.run(
                ["bash", os.path.join(REPO, "bin/stow-dotfiles.sh"), "--profile", "minimal"],
                env=env,
                capture_output=True,
                text=True,
                timeout=15,
            )
            self.assertNotEqual(res_legacy.returncode, 0)

    def test_tmux_supports_foot_truecolor(self):
        if not shutil.which("tmux"):
            self.skipTest("tmux binary not installed")

        sock = f"hyprvibe_test_{os.getpid()}"
        try:
            start = subprocess.run(
                ["tmux", "-f", TMUX_CONF, "-L", sock, "new-session", "-d", "sleep 2"],
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertEqual(start.returncode, 0, start.stderr + start.stdout)
            opts = subprocess.run(
                ["tmux", "-L", sock, "show-options", "-gv", "terminal-features"],
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertEqual(opts.returncode, 0, opts.stderr + opts.stdout)
            self.assertIn("foot*:RGB", opts.stdout)
        finally:
            subprocess.run(["tmux", "-L", sock, "kill-server"], capture_output=True, timeout=5)

    def test_screenshot_bind_satty_and_pacman_tracking(self):
        lua_bin = shutil.which("luajit") or shutil.which("lua")
        if not lua_bin:
            self.skipTest("lua/luajit not installed")

        with open(PACMAN_TXT, "r", encoding="utf-8") as f:
            pacman_pkgs = {line.strip() for line in f if line.strip() and not line.strip().startswith("#")}
        for pkg in ("bat", "eza", "fd", "satty"):
            self.assertIn(pkg, pacman_pkgs)
        self.assertNotIn("git-delta", pacman_pkgs)
        self.assertNotIn("llama-cpp", pacman_pkgs)

        with tempfile.TemporaryDirectory() as tmp:
            harness = os.path.join(tmp, "eval_binds.lua")
            with open(harness, "w", encoding="utf-8") as f:
                f.write(
                    f"""
local binds = {{}}
local dsp_mt = {{
    __index = function(_, k)
        if k == "exec_cmd" then
            return function(cmd) return cmd end
        end
        return setmetatable({{}}, {{
            __index = function() return function() return "" end end,
            __call = function() return "" end,
        }})
    end,
}}
_G.hl = {{
    dsp = setmetatable({{}}, dsp_mt),
    bind = function(combo, action) binds[combo] = tostring(action) end,
    define_submap = function(_, fn) if fn then fn() end end,
    on = function() end,
    get_current_submap = function() return "" end,
    get_layers = function() return {{}} end,
    dispatch = function() end,
    timer = function() end,
    exec_cmd = function() end,
}}
dofile({BINDS_LUA!r})
print("F12=" .. tostring(binds["F12"]))
print("SUPER+F12=" .. tostring(binds["SUPER + F12"]))
"""
                )
            res = subprocess.run([lua_bin, harness], capture_output=True, text=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            out = dict(line.split("=", 1) for line in res.stdout.splitlines() if "=" in line)
            self.assertIn("grim", out.get("F12", ""))
            self.assertNotIn("satty", out.get("F12", ""))
            self.assertIn("satty", out.get("SUPER+F12", ""))
            self.assertIn("--save-after-copy", out.get("SUPER+F12", ""))
            self.assertIn("--disable-notifications", out.get("SUPER+F12", ""))
            self.assertIn('notify-send "Screenshot"', out.get("SUPER+F12", ""))
            self.assertIn("-t 1000", out.get("SUPER+F12", ""))
            self.assertIn("wl-copy", out.get("SUPER+F12", ""))

    def test_bbr_fq_sysctl_and_module_configuration(self):
        with tempfile.TemporaryDirectory() as tmp:
            sysctl_file = os.path.join(tmp, "etc/sysctl.d/99-hyprvibe-network.conf")
            mod_file = os.path.join(tmp, "etc/modules-load.d/tcp_bbr.conf")
            calls_log = os.path.join(tmp, "calls.log")
            script = f"""
set -euo pipefail
export USER_HOME={tmp!r}
export NETWORK_SYSCTL_FILE={sysctl_file!r}
export BBR_MODULES_LOAD_FILE={mod_file!r}
source {MISC_SH!r}
sudo() {{
    if [[ "$1" == "mkdir" ]]; then
        shift; mkdir "$@"
    elif [[ "$1" == "tee" ]]; then
        shift; tee "$@"
    else
        printf 'sudo:%s\\n' "$*" >> {calls_log!r}
    fi
}}
configure_network_bbr
"""
            res = subprocess.run(["bash", "-c", script], capture_output=True, text=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            self.assertTrue(os.path.isfile(mod_file), "tcp_bbr modules-load config missing")
            self.assertTrue(os.path.isfile(sysctl_file), "99-hyprvibe-network.conf missing")

            with open(mod_file, "r", encoding="utf-8") as f:
                self.assertEqual(f.read().strip(), "tcp_bbr")
            with open(sysctl_file, "r", encoding="utf-8") as f:
                sc_lines = {line.strip() for line in f if line.strip() and not line.strip().startswith("#")}
            self.assertIn("net.core.default_qdisc = fq", sc_lines)
            self.assertIn("net.ipv4.tcp_congestion_control = bbr", sc_lines)

            with open(calls_log, "r", encoding="utf-8") as f:
                calls = f.read()
            self.assertIn("sudo:modprobe tcp_bbr", calls)
            self.assertIn(f"sudo:sysctl -p {sysctl_file}", calls)

    def test_yazi_config_terminal_theme_stow_and_plugin_automation(self):
        yazi_dir = os.path.join(REPO, "dotfiles/yazi/.config/yazi")
        yazi_tpl = os.path.join(REPO, "templates/themed/yazi-theme.toml.tpl")
        theme_lib = os.path.join(REPO, "bin/lib/theme-engine.sh")
        for fname in ("yazi.toml", "keymap.toml", "package.toml", "init.lua"):
            self.assertTrue(os.path.isfile(os.path.join(yazi_dir, fname)), f"Missing {fname}")
        self.assertFalse(os.path.exists(os.path.join(yazi_dir, "theme.toml")), "Static theme.toml must not shadow dynamic template")
        self.assertTrue(os.path.isfile(yazi_tpl), "Missing templates/themed/yazi-theme.toml.tpl")

        with open(PACMAN_TXT, "r", encoding="utf-8") as f:
            pacman_pkgs = {line.strip() for line in f if line.strip() and not line.strip().startswith("#")}
        self.assertIn("yazi", pacman_pkgs)

        with open(os.path.join(REPO, "bin/stow-dotfiles.sh"), "r", encoding="utf-8") as f:
            stow_src = f.read()
        self.assertIn('for _d in "${DOTFILES_DIR}"/*', stow_src)
        self.assertNotIn("yazi", stow_src.split("NON_STOW_DIRS=(")[1].split(")")[0])

        with open(os.path.join(yazi_dir, "yazi.toml"), "rb") as f:
            yazi_cfg = tomllib.load(f)
        with open(os.path.join(yazi_dir, "keymap.toml"), "rb") as f:
            keymap = tomllib.load(f)
        with open(os.path.join(yazi_dir, "package.toml"), "rb") as f:
            pkg = tomllib.load(f)

        # Render yazi-theme.toml.tpl across every theme and validate TOML + contrast + zero unreplaced tokens
        def _lum(hx):
            hx = hx.lstrip("#")
            r, g, b = int(hx[0:2], 16) / 255.0, int(hx[2:4], 16) / 255.0, int(hx[4:6], 16) / 255.0
            c = [v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4 for v in (r, g, b)]
            return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]

        def _cr(h1, h2):
            l1, l2 = _lum(h1), _lum(h2)
            return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)

        themes_root = os.path.join(REPO, "themes")
        theme_names = [
            tname for tname in sorted(os.listdir(themes_root))
            if os.path.isfile(os.path.join(themes_root, tname, "colors.toml"))
        ]
        with tempfile.TemporaryDirectory() as rtmp:
            batch_script = textwrap.dedent(f"""
                set -euo pipefail
                source {THEME_LIB!r}
                for t in "$@"; do
                    load_colors_file {themes_root!r}/"$t"/colors.toml
                    render_template {yazi_tpl!r} {rtmp!r}/"$t".toml
                done
            """)
            res = subprocess.run(["bash", "-c", batch_script, "_", *theme_names], capture_output=True, text=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr)
            for tname in theme_names:
                cpath = os.path.join(themes_root, tname, "colors.toml")
                out_toml = os.path.join(rtmp, f"{tname}.toml")
                with open(out_toml, "r", encoding="utf-8") as f:
                    raw_toml = f.read()
                self.assertNotIn("{{", raw_toml, f"Unreplaced template placeholder in {tname}")
                rendered = tomllib.loads(raw_toml)
                with open(cpath, "rb") as f:
                    colors = tomllib.load(f)

                self.assertGreaterEqual(_cr(rendered["tabs"]["active"]["fg"], rendered["tabs"]["active"]["bg"]), 4.5, tname)
                cur = rendered["indicator"]["current"]
                if "reversed" in cur:
                    self.assertTrue(cur["reversed"], tname)
                else:
                    self.assertGreaterEqual(_cr(cur["fg"], cur["bg"]), 4.5, tname)
                self.assertGreaterEqual(_cr(rendered["mgr"]["cwd"]["fg"], colors["background"]), 4.5, tname)
                self.assertEqual(rendered["app"]["overall"], {})

        # Openers route GUI/fallback to GIO (matching Thunar) and text/code to blocking editor using Yazi 26 %s placeholder
        self.assertEqual(yazi_cfg["opener"]["open"][0]["run"], "gio open %s")
        self.assertIn("%s", yazi_cfg["opener"]["edit"][0]["run"])
        self.assertTrue(yazi_cfg["opener"]["edit"][0]["block"])
        self.assertEqual(yazi_cfg["plugin"]["prepend_preloaders"][0]["run"], "noop")

        # Requested plugins only (no git, no ouch)
        deps = [d["use"] for d in pkg.get("plugin", {}).get("deps", [])]
        self.assertEqual(deps, ["yazi-rs/plugins:full-border", "yazi-rs/plugins:mount", "boydaihungst/gvfs"])
        mgr_keys = [k["run"] for k in keymap["mgr"]["prepend_keymap"]]
        self.assertTrue(any(r == "plugin mount" for r in mgr_keys))
        self.assertTrue(any(r.startswith("plugin gvfs -- ") for r in mgr_keys))

        # init.lua must survive safely when plugins have not been downloaded yet
        lua_bin = shutil.which("luac") or shutil.which("lua")
        if lua_bin and os.path.basename(lua_bin) == "lua":
            res = subprocess.run([lua_bin, os.path.join(yazi_dir, "init.lua")], capture_output=True, text=True, timeout=5)
            self.assertEqual(res.returncode, 0, res.stderr)

        if shutil.which("stow") and shutil.which("zsh"):
            with tempfile.TemporaryDirectory() as tmp:
                home = os.path.join(tmp, "home")
                mock_bin = os.path.join(tmp, "bin")
                ya_log = os.path.join(tmp, "ya.log")
                os.makedirs(home, exist_ok=True)
                os.makedirs(mock_bin, exist_ok=True)
                os.makedirs(os.path.join(home, ".local/share/zinit/zinit.git/.git"), exist_ok=True)

                s_res = subprocess.run(
                    ["bash", os.path.join(REPO, "bin/stow-dotfiles.sh"), "yazi"],
                    env={**os.environ, "HOME": home, "USER_HOME": home},
                    capture_output=True,
                    text=True,
                    timeout=10,
                )
                self.assertEqual(s_res.returncode, 0, s_res.stderr + s_res.stdout)
                self.assertTrue(os.path.islink(os.path.join(home, ".config/yazi/package.toml")))
                self.assertEqual(
                    os.readlink(os.path.join(home, ".config/yazi/theme.toml")),
                    os.path.join(home, ".local/state/hyprvibe/current/yazi-theme.toml"),
                )

                make_exec(
                    os.path.join(mock_bin, "ya"),
                    f"""#!/usr/bin/env bash
printf '%s\\n' "$*" >> {ya_log!r}
mkdir -p "${{YAZI_CONFIG_HOME:-$HOME/.config/yazi}}/plugins/full-border.yazi"
mkdir -p "${{YAZI_CONFIG_HOME:-$HOME/.config/yazi}}/plugins/mount.yazi"
mkdir -p "${{YAZI_CONFIG_HOME:-$HOME/.config/yazi}}/plugins/gvfs.yazi"
""",
                )

                yazi_cfg_home = os.path.join(home, ".config/yazi")
                # Test 1: _yazi_plugins_ready() MUST detect missing colon-less boydaihungst/gvfs
                os.makedirs(os.path.join(yazi_cfg_home, "plugins/full-border.yazi"), exist_ok=True)
                os.makedirs(os.path.join(yazi_cfg_home, "plugins/mount.yazi"), exist_ok=True)
                ready_missing = subprocess.run(
                    ["bash", "-c", f"set -euo pipefail; source {MISC_SH!r}; _yazi_plugins_ready {yazi_cfg_home!r}"],
                    capture_output=True,
                    text=True,
                    timeout=10,
                )
                self.assertNotEqual(ready_missing.returncode, 0, "_yazi_plugins_ready must fail when colon-less gvfs.yazi is absent")

                # Test 2: ensure_yazi_plugins installs missing gvfs.yazi, then _yazi_plugins_ready passes & skips re-install
                m_res = subprocess.run(
                    [
                        "bash",
                        "-c",
                        f"set -euo pipefail; export USER_HOME={home!r}; export PATH={mock_bin!r}:$PATH; source {MISC_SH!r}; ensure_yazi_plugins",
                    ],
                    capture_output=True,
                    text=True,
                    timeout=10,
                )
                self.assertEqual(m_res.returncode, 0, m_res.stderr + m_res.stdout)
                self.assertTrue(os.path.isdir(os.path.join(yazi_cfg_home, "plugins/gvfs.yazi")))
                with open(ya_log, "r", encoding="utf-8") as f:
                    self.assertIn("pkg install", f.read())

                ready_ok = subprocess.run(
                    ["bash", "-c", f"set -euo pipefail; source {MISC_SH!r}; _yazi_plugins_ready {yazi_cfg_home!r}"],
                    capture_output=True,
                    text=True,
                    timeout=10,
                )
                self.assertEqual(ready_ok.returncode, 0, "_yazi_plugins_ready must succeed once all plugins incl. gvfs.yazi exist")

                os.remove(ya_log)
                m_res2 = subprocess.run(
                    [
                        "bash",
                        "-c",
                        f"set -euo pipefail; export USER_HOME={home!r}; export PATH={mock_bin!r}:$PATH; source {MISC_SH!r}; ensure_yazi_plugins",
                    ],
                    capture_output=True,
                    text=True,
                    timeout=10,
                )
                self.assertEqual(m_res2.returncode, 0, m_res2.stderr + m_res2.stdout)
                self.assertFalse(os.path.exists(ya_log), "ensure_yazi_plugins must skip ya pkg install when ready")

                # Test 3: .zshrc no longer runs Yazi plugin installation on shell startup
                shutil.rmtree(os.path.join(yazi_cfg_home, "plugins"))
                os.symlink(ZSHRC_PATH, os.path.join(home, ".zshrc"))
                z_env = sandbox_env(tmp, home=home, runtime_dir=tmp, extra_path=mock_bin, extra={"TERM": "xterm-256color"})
                z_res = subprocess.run(["zsh", "-c", 'source "$HOME/.zshrc"'], env=z_env, capture_output=True, text=True, timeout=15)
                self.assertEqual(z_res.returncode, 0, z_res.stderr + z_res.stdout)
                self.assertFalse(os.path.exists(ya_log), ".zshrc must not bootstrap Yazi plugins (owned by miscellaneous.sh)")

    def test_zshrc_zinit_wait_ordering_and_syntax(self):
        if not shutil.which("zsh"):
            self.skipTest("zsh not installed")

        for zfile in (ZSHRC_PATH, CMAKE_HELPERS_ZSH):
            chk = subprocess.run(["zsh", "-n", zfile], capture_output=True, text=True, timeout=5)
            self.assertEqual(chk.returncode, 0, f"zsh -n failed for {zfile}:\n{chk.stderr}")

        # Execute .zshrc in interactive mode with a stub zinit recording exact ice/load order
        with tempfile.TemporaryDirectory() as tmp:
            home = os.path.join(tmp, "home")
            zinit_dir = os.path.join(home, ".local/share/zinit/zinit.git")
            os.makedirs(os.path.join(zinit_dir, ".git"), exist_ok=True)
            zinit_log = os.path.join(tmp, "zinit.log")
            with open(os.path.join(zinit_dir, "zinit.zsh"), "w", encoding="utf-8") as f:
                f.write(
                    f"""
                    zinit() {{
                      print -r -- "$*" >> {zinit_log!r}
                    }}
                    """
                )
            os.symlink(ZSHRC_PATH, os.path.join(home, ".zshrc"))
            env = sandbox_env(tmp, home=home, extra={"TERM": "xterm-256color"})
            res = subprocess.run(
                ["zsh", "-ic", "exit"],
                env=env,
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                timeout=15,
            )
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            with open(zinit_log, "r", encoding="utf-8") as f:
                lines = [ln.strip() for ln in f if ln.strip()]

            # Pair each `ice ...` with its following `light`/`snippet` call
            waits = {}
            pending_wait = None
            for ln in lines:
                if ln.startswith("ice "):
                    m = re.search(r'wait([^\s]+)', ln)
                    pending_wait = m.group(1) if m else ""
                else:
                    parts = ln.split()
                    if len(parts) >= 2 and parts[0] in ("light", "snippet"):
                        waits[parts[1]] = pending_wait
                    pending_wait = None

            self.assertIsNone(waits.get("zsh-users/zsh-completions"), "completions must load synchronously before compinit")
            for p0a in ("OMZP::git", "OMZP::archlinux", "OMZP::sudo", "Aloxaf/fzf-tab"):
                self.assertEqual(waits.get(p0a), "0a", f"expected wait 0a for {p0a}, got {waits}")
            self.assertEqual(waits.get("zsh-users/zsh-autosuggestions"), "0b", f"expected wait 0b, got {waits}")
            self.assertEqual(waits.get("zsh-users/zsh-syntax-highlighting"), "0c", f"expected wait 0c, got {waits}")
            self.assertLess(waits["Aloxaf/fzf-tab"], waits["zsh-users/zsh-autosuggestions"])
            self.assertLess(waits["zsh-users/zsh-autosuggestions"], waits["zsh-users/zsh-syntax-highlighting"])

    def test_rmpc_config_polling_and_fps_tuning(self):
        with open(RMPC_CONF, "r", encoding="utf-8") as f:
            raw = f.read()
        m_interval = re.search(r"status_update_interval_ms:\s*(\d+)", raw)
        m_fps = re.search(r"max_fps:\s*(\d+)", raw)
        self.assertIsNotNone(m_interval, "rmpc/config.ron must define status_update_interval_ms")
        self.assertIsNotNone(m_fps, "rmpc/config.ron must define max_fps")
        self.assertEqual(int(m_interval.group(1)), 500)
        self.assertEqual(int(m_fps.group(1)), 60)

    def test_hyprland_lua_missing_monitors_fallback_and_scale_override(self):
        lua_bin = shutil.which("luajit") or shutil.which("lua")
        if not lua_bin:
            self.skipTest("lua/luajit not installed")

        with tempfile.TemporaryDirectory() as tmp:
            fake_home = os.path.join(tmp, "home")
            hypr_copy = os.path.join(tmp, "hypr")
            os.makedirs(fake_home)
            shutil.copytree(
                os.path.join(REPO, "dotfiles/hypr/.config/hypr"),
                hypr_copy,
                ignore=shutil.ignore_patterns("monitors.lua"),
            )
            self.assertFalse(os.path.exists(os.path.join(hypr_copy, "config/monitors.lua")))

            harness = os.path.join(tmp, "eval_hyprland.lua")
            with open(harness, "w", encoding="utf-8") as f:
                f.write(
                    textwrap.dedent(f"""
                        package.path = {hypr_copy!r} .. "/?.lua;" .. package.path
                        local monitors = {{}}
                        local dsp_mt = {{
                            __index = function()
                                return setmetatable({{}}, {{
                                    __index = function() return function() return "" end end,
                                    __call = function() return "" end,
                                }})
                            end,
                        }}
                        _G.hl = setmetatable({{
                            monitor = function(opts) table.insert(monitors, opts) end,
                            define_submap = function(_, fn) if fn then fn() end end,
                            get_current_submap = function() return "" end,
                            get_layers = function() return {{}} end,
                            dsp = setmetatable({{}}, dsp_mt),
                        }}, {{
                            __index = function() return function() end end,
                        }})
                        dofile({os.path.join(hypr_copy, "hyprland.lua")!r})
                        assert(#monitors == 1, "expected 1 fallback monitor call, got " .. tostring(#monitors))
                        local m1 = monitors[1]
                        print(string.format("BOOT=%s|%s|%s|%.2f", tostring(m1.output), tostring(m1.mode), tostring(m1.position), tonumber(m1.scale)))
                        _G.hyprvibe_apply_monitor_scale(1.5)
                        assert(#monitors == 2, "expected 2nd monitor call after scale override")
                        local m2 = monitors[2]
                        print(string.format("OVERRIDE=%s|%.2f", tostring(m2.mode), tonumber(m2.scale)))
                    """).lstrip("\n")
                )
            env = sandbox_env(tmp, home=fake_home)
            res = subprocess.run([lua_bin, harness], env=env, capture_output=True, text=True, timeout=10)
            self.assertEqual(res.returncode, 0, f"hyprland.lua failed without monitors.lua:\n{res.stderr}\n{res.stdout}")
            self.assertIn("BOOT=|preferred|auto|1.00", res.stdout)
            self.assertIn("OVERRIDE=preferred|1.50", res.stdout)

    def test_nvim_flexoki_light_headless_boot_and_static_dashboard(self):
        if not shutil.which("nvim"):
            self.skipTest("nvim not installed")

        nvim_root = os.path.join(REPO, "dotfiles/nvim/.config/nvim")
        # Stowed starter docs and unused colorscheme remain removed; consolidated specs exist
        for removed in ("LICENSE", "README.md", "guide.md", "lua/plugins/tokyonight.lua"):
            self.assertFalse(os.path.exists(os.path.join(nvim_root, removed)), f"Removed file still present: {removed}")
        for added in ("lua/plugins/colorschemes.lua", "lua/plugins/lsp.lua"):
            self.assertTrue(os.path.isfile(os.path.join(nvim_root, added)), f"Missing consolidated spec: {added}")

        # 1. Headless boot of real Neovim config exits 0 with 0 stderr errors
        boot_env = os.environ.copy()
        boot_env["XDG_CONFIG_HOME"] = os.path.join(REPO, "dotfiles/nvim/.config")
        res_boot = subprocess.run(
            ["nvim", "--headless", "+q"],
            env=boot_env,
            capture_output=True,
            text=True,
            timeout=20,
        )
        self.assertEqual(res_boot.returncode, 0, f"nvim --headless +q failed:\n{res_boot.stderr}\n{res_boot.stdout}")
        self.assertEqual(res_boot.stderr.strip(), "", f"Unexpected nvim stderr:\n{res_boot.stderr}")

        # 2. Isolated theme.lua probe (no host state, no colorscheme stub) & static dashboard (zero uv timers)
        lua_dir = os.path.join(nvim_root, "lua")
        with tempfile.TemporaryDirectory() as tmp:
            tmp_theme = os.path.join(tmp, "theme.name")
            tmp_colors = os.path.join(tmp, "colors.toml")
            with open(tmp_theme, "w", encoding="utf-8") as f:
                f.write("custom-test\n")
            with open(tmp_colors, "w", encoding="utf-8") as f:
                f.write('nvim_colorscheme = "default"\nnvim_background = "light"\n')
            probe = (
                f"package.path = {lua_dir!r} .. '/?.lua;' .. package.path; "
                "local uv = vim.uv or vim.loop; "
                "local orig_new_timer = uv.new_timer; "
                "local timers_created = 0; "
                "uv.new_timer = function(...) timers_created = timers_created + 1; return orig_new_timer(...) end; "
                "local t = require('config.theme'); "
                f"t.theme_file = {tmp_theme!r}; t.colors_file = {tmp_colors!r}; "
                "assert(t.theme_map['flexoki-light'] == 'flexoki-light', 'flexoki-light must map to flexoki-light'); "
                "assert(t.plugin_map['flexoki-light'] == 'flexoki', 'flexoki-light must map to flexoki plugin'); "
                "assert(t.theme_map['monochrome-light'] == 'immortal', 'monochrome-light must map to immortal'); "
                "t.apply_theme(); "
                "assert(vim.o.background == 'light', 'expected nvim_background override to set light bg'); "
                "vim.o.background = 'light'; "
                "t.apply_theme('nonexistent-theme-xyz'); "
                "assert(vim.o.background == 'dark', 'fallback must reset background to dark'); "
                "local dash = require('plugins.dashboard'); "
                "assert(type(dash) == 'table' and dash[1] and dash[1][1] == 'folke/snacks.nvim', 'invalid dashboard spec'); "
                "assert(type(dash[1].opts.dashboard.sections[1]) == 'function', 'missing poster_section'); "
                "assert(type(dash[1].init) == 'function', 'missing dashboard hidden-cursor init'); "
                "local orig_gc = vim.o.guicursor; "
                "dash[1].init(); "
                "local dash_buf = vim.api.nvim_get_current_buf(); "
                "vim.api.nvim_set_option_value('filetype', 'snacks_dashboard', { buf = dash_buf }); "
                "assert(timers_created == 0, 'dashboard created timer before wait: ' .. tostring(timers_created)); "
                "vim.api.nvim_exec_autocmds('User', { pattern = 'SnacksDashboardOpened' }); "
                "vim.wait(100, function() return vim.o.guicursor:find('HyprVibeDashHiddenCursor', 1, true) ~= nil end); "
                "timers_created = 0; "
                "assert(vim.o.guicursor:find('HyprVibeDashHiddenCursor', 1, true), 'cursor not hidden on SnacksDashboardOpened'); "
                "assert(vim.api.nvim_get_hl(0, { name = 'HyprVibeDashHiddenCursor' }).blend == 100, 'missing blend=100 hl'); "
                "vim.api.nvim_exec_autocmds('ColorScheme', {}); "
                "local _, count = vim.o.guicursor:gsub('HyprVibeDashHiddenCursor', ''); "
                "assert(count == 1, 'guicursor duplicated on ColorScheme: ' .. tostring(count)); "
                "assert(vim.api.nvim_get_hl(0, { name = 'HyprVibeDashHiddenCursor' }).blend == 100, 'hl lost after ColorScheme'); "
                "local other_buf = vim.api.nvim_create_buf(false, true); vim.api.nvim_set_current_buf(other_buf); vim.api.nvim_exec_autocmds('BufEnter', {}); "
                "assert(vim.o.guicursor == orig_gc, 'guicursor not restored leaving dashboard'); "
                "vim.api.nvim_set_current_buf(dash_buf); vim.api.nvim_exec_autocmds('BufEnter', {}); "
                "assert(vim.o.guicursor:find('HyprVibeDashHiddenCursor', 1, true), 'cursor not re-hidden returning to dashboard'); "
                "vim.api.nvim_exec_autocmds('VimLeavePre', {}); "
                "assert(vim.o.guicursor == orig_gc, 'guicursor not restored on VimLeavePre'); "
                "local cs = require('plugins.colorschemes'); "
                "assert(#cs == 6, 'expected 6 consolidated colorschemes'); "
                "local fx = nil; for _, s in ipairs(cs) do if s.name == 'flexoki' then fx = s end end; "
                "assert(fx and fx[1] == 'kepano/flexoki-neovim' and fx.opts == nil and fx.config == nil, 'flexoki spec must stay uncustomized'); "
                "local lsp = require('plugins.lsp'); "
                "assert(#lsp == 3, 'expected 3 consolidated lsp specs'); "
                "print('NVIM_OK timers=' .. tostring(timers_created) .. ' fl=' .. t.theme_map['flexoki-light'])"
            )
            res_probe = subprocess.run(
                ["nvim", "--headless", "-u", "NONE", "-c", f"lua {probe}", "-c", "qa!"],
                capture_output=True,
                text=True,
                timeout=15,
            )
            self.assertEqual(res_probe.returncode, 0, res_probe.stderr + res_probe.stdout)
            combined = res_probe.stdout + res_probe.stderr
            self.assertIn("NVIM_OK timers=0 fl=flexoki-light", combined)

            # 3. Real unstubbed switch check (when flexoki plugin is installed)
            real_probe = (
                "if vim.fn.isdirectory(vim.fn.stdpath('data') .. '/lazy/flexoki') == 0 then "
                "  print('NVIM_REAL_SKIP'); return end; "
                "local t = require('config.theme'); "
                f"t.theme_file = {os.path.join(tmp, 'none.name')!r}; t.colors_file = {os.path.join(tmp, 'none.toml')!r}; "
                "local events = 0; "
                "vim.api.nvim_create_autocmd('ColorScheme', { callback = function() events = events + 1 end }); "
                "events = 0; t.apply_theme('flexoki-light'); "
                "local fx_bg = string.format('#%06x', vim.api.nvim_get_hl(0, { name = 'Normal' }).bg); "
                "assert(vim.o.background == 'light' and fx_bg == '#fffcf0', 'flexoki-light bg=' .. fx_bg .. ' mode=' .. vim.o.background); "
                "assert(events == 1, 'flexoki-light fired ' .. tostring(events) .. ' ColorScheme events'); "
                "events = 0; t.apply_theme('monochrome-light'); "
                "assert(vim.o.background == 'dark' and vim.g.colors_name == 'immortal', 'monochrome-light cs=' .. tostring(vim.g.colors_name) .. ' mode=' .. vim.o.background); "
                "assert(events == 1, 'monochrome-light fired ' .. tostring(events) .. ' ColorScheme events'); "
                "events = 0; t.apply_theme('everforest'); "
                "local ef_bg = string.format('#%06x', vim.api.nvim_get_hl(0, { name = 'Normal' }).bg); "
                "assert(vim.o.background == 'dark' and ef_bg == '#272e33', 'everforest bg=' .. ef_bg .. ' mode=' .. vim.o.background); "
                "assert(events == 1, 'everforest fired ' .. tostring(events) .. ' ColorScheme events'); "
                "print('NVIM_REAL_OK')"
            )
            res_real = subprocess.run(
                ["nvim", "--headless", "-c", f"lua {real_probe}", "-c", "qa!"],
                env=boot_env,
                capture_output=True,
                text=True,
                timeout=20,
            )
            self.assertEqual(res_real.returncode, 0, res_real.stderr + res_real.stdout)
            real_out = res_real.stdout + res_real.stderr
            self.assertTrue("NVIM_REAL_OK" in real_out or "NVIM_REAL_SKIP" in real_out, real_out)

        with open(os.path.join(nvim_root, "lua/plugins/dashboard.lua"), "r", encoding="utf-8") as f:
            dash_src = f.read()
        self.assertNotIn("new_timer", dash_src, "dashboard.lua must not run a shimmer timer")


if __name__ == "__main__":
    unittest.main()
