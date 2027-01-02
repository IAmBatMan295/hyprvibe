#!/usr/bin/env python3
"""Shared hermetic sandboxing helpers for HyprVibe automated tests."""

import os
import shutil
import stat
import subprocess
import textwrap
from types import SimpleNamespace

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
QS_DIR = os.path.join(REPO, "dotfiles/quickshell/.config/quickshell")
THEME_BIN = os.path.join(REPO, "bin/hyprvibe-theme")
THEME_LIB = os.path.join(REPO, "bin/lib/theme-engine.sh")
TEMPLATES_DIR = os.path.join(REPO, "templates/themed")
MISC_SH = os.path.join(REPO, "bin/miscellaneous.sh")

_SESSION_VARS_TO_STRIP = (
    "DBUS_SESSION_BUS_ADDRESS",
    "HYPRLAND_INSTANCE_SIGNATURE",
    "WAYLAND_DISPLAY",
    "DISPLAY",
    "SWAYSOCK",
    "HYPRVIBE_LAUNCHER_SOCKET",
)

_DEFAULT_THEME_NOOPS = (
    "quickshell",
    "pgrep",
    "hyprctl",
    "dunstctl",
    "tmux",
    "notify-send",
    "awww",
    "awww-daemon",
    "gsettings",
)


def make_exec(path: str, content: str) -> str:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(textwrap.dedent(content).lstrip("\n"))
    st = os.stat(path)
    os.chmod(path, st.st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    return path


def sandbox_env(
    tmp: str,
    *,
    home: str | None = None,
    runtime_dir: str | None = None,
    extra_path: str | None = None,
    keep_session: bool = False,
    extra: dict[str, str] | None = None,
) -> dict[str, str]:
    """Build a strictly isolated environment that cannot read/mutate real $HOME or live session."""
    home = home or os.path.join(tmp, "home")
    runtime_dir = runtime_dir or os.path.join(tmp, "run")
    os.makedirs(home, exist_ok=True)
    os.makedirs(runtime_dir, mode=0o700, exist_ok=True)

    env = os.environ.copy()
    if not keep_session:
        for key in _SESSION_VARS_TO_STRIP:
            env.pop(key, None)

    env["HOME"] = home
    env["USER_HOME"] = home
    env["ZDOTDIR"] = home
    env["XDG_CONFIG_HOME"] = os.path.join(home, ".config")
    env["XDG_DATA_HOME"] = os.path.join(home, ".local/share")
    env["XDG_STATE_HOME"] = os.path.join(home, ".local/state")
    env["XDG_CACHE_HOME"] = os.path.join(home, ".cache")
    env["XDG_RUNTIME_DIR"] = runtime_dir
    env["HYPRVIBE_THEME_OVERRIDES_DIR"] = os.path.join(home, ".config/hyprvibe/theme-overrides")
    env["QT_QPA_PLATFORM"] = "offscreen"

    if extra_path:
        env["PATH"] = f"{extra_path}:{env.get('PATH', '/usr/bin:/bin')}"
    if extra:
        env.update(extra)
    return env


def make_theme_sandbox(
    tmp: str,
    *,
    themes_dir: str | None = None,
    noop_bins: tuple[str, ...] = _DEFAULT_THEME_NOOPS,
    extra_env: dict[str, str] | None = None,
) -> SimpleNamespace:
    """Create a hermetic sandbox for hyprvibe-theme / theme-engine tests."""
    home = os.path.join(tmp, "home")
    rt = os.path.join(tmp, "run")
    sbin = os.path.join(tmp, "bin")
    state_dir = os.path.join(home, ".local/state/hyprvibe/current")
    ov_dir = os.path.join(home, ".config/hyprvibe/theme-overrides")
    user_themes = os.path.join(home, ".config/hyprvibe/themes")
    scope_file = os.path.join(home, ".config/hyprvibe/theme-scope.toml")
    gov_dir = os.path.join(home, ".config/hyprvibe/global-overrides")
    sddm_dir = os.path.join(tmp, "sddm_theme")
    repo_sddm_dir = os.path.join(tmp, "repo_sddm_theme")

    for d in (
        home,
        sbin,
        state_dir,
        ov_dir,
        user_themes,
        gov_dir,
        os.path.join(sddm_dir, "assets"),
        os.path.join(repo_sddm_dir, "assets"),
    ):
        os.makedirs(d, exist_ok=True)
    os.makedirs(rt, mode=0o700, exist_ok=True)

    for noop in noop_bins:
        make_exec(os.path.join(sbin, noop), "#!/usr/bin/env bash\nexit 0\n")

    resolved_themes = themes_dir or os.path.join(REPO, "themes")
    env = sandbox_env(
        tmp,
        home=home,
        runtime_dir=rt,
        extra={
            "PATH": f"{sbin}:/usr/bin:/bin",
            "THEMES_DIR": resolved_themes,
            "HYPRVIBE_THEMES_DIR": resolved_themes,
            "USER_THEMES_DIR": user_themes,
            "HYPRVIBE_THEME_OVERRIDES_DIR": ov_dir,
            "HYPRVIBE_THEME_SCOPE_FILE": scope_file,
            "HYPRVIBE_GLOBAL_OVERRIDES_DIR": gov_dir,
            "TEMPLATES_DIR": TEMPLATES_DIR,
            "STATE_DIR": state_dir,
            "SDDM_THEME_DIR": sddm_dir,
            "REPO_SDDM_DIR": repo_sddm_dir,
        },
    )
    if extra_env:
        env.update(extra_env)

    return SimpleNamespace(
        home=home,
        rt=rt,
        sbin=sbin,
        state_dir=state_dir,
        ov_dir=ov_dir,
        user_themes=user_themes,
        scope_file=scope_file,
        gov_dir=gov_dir,
        sddm_dir=sddm_dir,
        repo_sddm_dir=repo_sddm_dir,
        env=env,
    )


def make_qs_sandbox(
    tmp: str,
    *,
    extra_shell_toml: str = "",
    theme: str = "catppuccin",
    copy_tree: bool = False,
    extra_env: dict[str, str] | None = None,
) -> tuple[str, str, dict[str, str]]:
    """Create a hermetic Quickshell offscreen sandbox returning (home, qs_dir, env)."""
    home = os.path.join(tmp, "home")
    rt = os.path.join(tmp, "run")
    sbin = os.path.join(tmp, "bin")
    qs_dir = os.path.join(home, ".config/quickshell")
    cur_state = os.path.join(home, ".local/state/hyprvibe/current")

    os.makedirs(home, exist_ok=True)
    os.makedirs(rt, mode=0o700, exist_ok=True)
    os.makedirs(sbin, exist_ok=True)
    os.makedirs(cur_state, exist_ok=True)

    if copy_tree:
        shutil.copytree(QS_DIR, qs_dir, symlinks=True)
    else:
        os.makedirs(qs_dir, exist_ok=True)
        for entry in os.listdir(QS_DIR):
            if entry in ("shell.qml", "shell.json", "user-shell.json"):
                continue
            os.symlink(os.path.join(QS_DIR, entry), os.path.join(qs_dir, entry))
        shutil.copy2(os.path.join(QS_DIR, "shell.json"), os.path.join(qs_dir, "shell.json"))

    with open(os.path.join(cur_state, "theme.name"), "w", encoding="utf-8") as f:
        f.write(f"{theme}\n")
    shutil.copyfile(
        os.path.join(REPO, "themes", theme, "colors.toml"),
        os.path.join(cur_state, "colors.toml"),
    )
    with open(os.path.join(cur_state, "shell.toml"), "w", encoding="utf-8") as f:
        f.write(
            '[font]\nheading-size = 19\nbody-size = 14\nfamily = "JetBrainsMono Nerd Font"\n'
            + extra_shell_toml
        )

    make_exec(
        os.path.join(sbin, "hyprctl"),
        """
        #!/usr/bin/env python3
        import json, sys
        args = sys.argv[1:]
        if args[:2] == ["-j", "--batch"]:
            out = [
                json.dumps({"option": "decoration:rounding", "int": 10, "set": True}),
                json.dumps({"option": "general:gaps_out", "css": "5 5 5 5", "set": True}),
                json.dumps({"option": "general:border_size", "int": 2, "set": True}),
            ]
            print("\\n\\n\\n".join(out))
        elif args[:2] == ["-j", "getoption"]:
            print(json.dumps({"option": args[2], "int": 10, "set": True}))
        elif args and args[0] == "monitors":
            print("[]")
        sys.exit(0)
        """,
    )

    env = sandbox_env(
        tmp,
        home=home,
        runtime_dir=rt,
        extra_path=sbin,
        extra={
            "QML_IMPORT_PATH": os.path.join(QS_DIR, "Launcher"),
            "HYPRVIBE_THEMES_DIR": os.path.join(REPO, "themes"),
        },
    )
    if extra_env:
        env.update(extra_env)
    return home, qs_dir, env


def run_qs_probe(
    qs_dir: str,
    env: dict[str, str],
    filename: str,
    qml_source: str,
    *,
    timeout: int = 12,
) -> subprocess.CompletedProcess[str]:
    """Write a temporary QML probe inside qs_dir and run it under offscreen Quickshell."""
    probe_path = os.path.join(qs_dir, filename)
    with open(probe_path, "w", encoding="utf-8") as f:
        f.write(textwrap.dedent(qml_source).lstrip("\n"))
    return subprocess.run(
        ["timeout", str(timeout), "quickshell", "--no-duplicate", "-p", probe_path],
        env=env,
        capture_output=True,
        text=True,
    )
