#!/usr/bin/env -S python3 -S -B
"""HyprVibe minimal stdlib-only theme compiler and target renderer.

Single-process pure-data pipeline (`python3 -S -B`, stdlib only):
- Loads templates/defaults.toml, colors.toml, fonts.toml, theme-scope.toml,
  global-shell.toml, and per-theme/global overrides.
- Computes WCAG sRGB contrast tokens, alpha blends, and font scaling.
- Renders templates/themed/*.tpl, deep-merged shell.toml, hypr-theme.lua,
  fonts.toml, and declarative GTK/Dunst/LibreWolf/SDDM targets atomically.
"""

import json
import os
import re
import sys
import tomllib
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parents[2]
HEX6_RE = re.compile(r"^#?[0-9A-Fa-f]{6}$")
HEX8_RE = re.compile(r"^#[0-9A-Fa-f]{8}$")
TPL_TOKEN_RE = re.compile(r"\{\{ ([A-Za-z0-9_]+) \}\}")
COLOR_KEY_RE = re.compile(r"^[A-Za-z0-9_]+$")
TOML_KEY_RE = re.compile(r"^[A-Za-z0-9_.-]+$")
ROUNDING_RE = re.compile(r'^-- hyprvibe-settings:.*"rounding":\s*(\d+)', re.M)
INCLUDE_RE = re.compile(r"^([ \t]*)/\*\s*@include\s+([A-Za-z0-9_.-]+)\s*\*/[ \t]*$", re.M)

ROLES = ("heading", "body", "mono", "clock", "terminal", "gtk")
WEIGHT_FC = {
    100: "thin", 200: "extralight", 300: "light", 400: "regular", 500: "medium",
    600: "semibold", 700: "bold", 800: "extrabold", 900: "black",
}
WEIGHT_LABEL = {
    100: "Thin", 200: "ExtraLight", 300: "Light", 400: "Regular", 500: "Medium",
    600: "SemiBold", 700: "Bold", 800: "ExtraBold", 900: "Black",
}
SIZE_BOUNDS = {
    "heading": (10, 32), "body": (10, 24), "mono": (9, 24),
    "clock": (9, 28), "terminal": (8, 24), "gtk": (8, 20),
}
EXCLUDED_HYPR_KEYS = frozenset({
    "gaps_in", "gaps_out", "border_size", "rounding", "active_opacity",
    "inactive_opacity", "blur_enabled", "blur_size", "blur_passes", "shadow_enabled",
})
EXCLUDED_SECTIONS = frozenset({"roles", "apps", "sizes", "weights"})
HYPR_THEME_KEYS = (
    "active_opacity", "inactive_opacity",
    "blur_enabled", "blur_size", "blur_passes", "shadow_enabled",
)
BG_EXTS = (".jpg", ".jpeg", ".png", ".webp")
DEFAULTS_SPEC = (
    ("font_family", "fonts", "family", "JetBrainsMono Nerd Font"),
    ("size_heading", "sizes", "heading", 18),
    ("size_body", "sizes", "body", 15),
    ("size_mono", "sizes", "mono", 15),
    ("size_clock", "sizes", "clock", 16),
    ("size_terminal", "sizes", "terminal", 13),
    ("size_gtk", "sizes", "gtk", 12),
    ("icon_pack", "desktop", "icon-pack", "Flat-Remix-Grey-Dark"),
    ("icon_fallback", "desktop", "icon-fallback", "Adwaita"),
    ("cursor_theme", "desktop", "cursor-theme", "Simp1e"),
    ("cursor_size", "desktop", "cursor-size", 26),
    ("scope_surfaces", "scope-keys", "surfaces",
     "bar.transparent,panels.background-alpha,launcher.background-alpha,polkit.background-alpha"),
    ("scope_hyprland", "scope-keys", "hyprland", "effects.enabled,effects.bar-glitch,hyprland.*"),
)


def _strip_comment(line: str) -> str:
    in_dq = in_sq = esc = False
    for i, ch in enumerate(line):
        if esc:
            esc = False
        elif ch == "\\" and in_dq:
            esc = True
        elif ch == '"' and not in_sq:
            in_dq = not in_dq
        elif ch == "'" and not in_dq:
            in_sq = not in_sq
        elif ch == "#" and not in_dq and not in_sq:
            return line[:i]
    return line


def _parse_scalar_fallback(raw: str, *, literal_dq: bool = False):
    v = raw.strip()
    if len(v) >= 2 and v[0] == '"' and v[-1] == '"':
        body = v[1:-1]
        if literal_dq:
            return body
        return re.sub(r'\\(["\\nrt])', lambda m: m.group(1) if m.group(1) in ('"', "\\") else "", body)
    if len(v) >= 2 and v[0] == "'" and v[-1] == "'":
        return v[1:-1]
    if v in ("true", "false"):
        return v == "true"
    if re.fullmatch(r"[+-]?[0-9]+", v):
        return int(v, 10)
    if re.fullmatch(r"[+-]?[0-9]+\.[0-9]+", v):
        return float(v)
    return v


def load_toml_file(path: Path, *, flat_colors: bool = False) -> dict:
    if not path.is_file():
        return {}
    text = path.read_text(encoding="utf-8", errors="replace")
    try:
        data = tomllib.loads(text)
        if flat_colors:
            return {
                k: str(v).replace("\r", "").replace("\n", "")
                for k, v in data.items()
                if COLOR_KEY_RE.match(k) and not isinstance(v, (dict, list))
            }
        return data
    except tomllib.TOMLDecodeError:
        pass

    # Tolerant fallback for legacy/test TOML (leading-zero ints 08/09, ignored bad keys, raw escapes)
    res: dict = {}
    cur = res
    for raw_line in text.splitlines():
        line = _strip_comment(raw_line).strip()
        if not line:
            continue
        if line.startswith("[") and line.endswith("]"):
            sec = line[1:-1].strip()
            if not flat_colors and TOML_KEY_RE.match(sec):
                cur = res.setdefault(sec, {})
            continue
        if "=" not in line:
            continue
        k_raw, v_raw = line.split("=", 1)
        key = k_raw.strip().strip('"').strip("'")
        if flat_colors:
            if COLOR_KEY_RE.match(key):
                val = str(_parse_scalar_fallback(v_raw, literal_dq=True))
                res[key] = val.replace("\r", "").replace("\n", "")
        elif TOML_KEY_RE.match(key):
            cur[key] = _parse_scalar_fallback(v_raw)
    return res


def load_defaults() -> dict:
    env_path = os.environ.get("HYPRVIBE_DEFAULTS_TOML", "").strip()
    raw = load_toml_file(Path(env_path) if env_path else ROOT_DIR / "templates/defaults.toml")
    out = {}
    for dest, sec, key, fb in DEFAULTS_SPEC:
        val = raw.get(sec, {}).get(key) if isinstance(raw.get(sec), dict) else None
        if isinstance(fb, int):
            try:
                out[dest] = int(val)
            except (TypeError, ValueError):
                out[dest] = fb
        else:
            out[dest] = str(val) if val not in (None, "") else fb
    return out


def _rel_lum(hex_str: str) -> float:
    h = hex_str.lstrip("#")
    lin = [
        (v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4)
        for v in (int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))
    ]
    return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]


def contrast_text_on_hex(bg: str, dark_fg: str = "#11111b", light_fg: str = "#ffffff") -> str:
    if HEX6_RE.match(bg) and HEX6_RE.match(dark_fg) and HEX6_RE.match(light_fg):
        lb, ld, ll = _rel_lum(bg), _rel_lum(dark_fg), _rel_lum(light_fg)
        if (max(lb, ld) + 0.05) / (min(lb, ld) + 0.05) >= (max(lb, ll) + 0.05) / (min(lb, ll) + 0.05):
            return dark_fg
    return light_fg


def _blend_hex(fg_hex: str, bg_hex: str, pct: int, fallback: str) -> str:
    if HEX6_RE.match(fg_hex) and HEX6_RE.match(bg_hex):
        fg, bg = fg_hex.lstrip("#"), bg_hex.lstrip("#")
        ch = [(int(fg[i:i + 2], 16) * pct + int(bg[i:i + 2], 16) * (100 - pct) + 50) // 100 for i in (0, 2, 4)]
        return f"#{ch[0]:02x}{ch[1]:02x}{ch[2]:02x}"
    return fallback


def _clamp(val, lo: int, hi: int, fb: int) -> int:
    try:
        return max(lo, min(hi, int(val)))
    except (TypeError, ValueError):
        return fb


def _norm_weight(val) -> int | None:
    try:
        n = int(val)
    except (TypeError, ValueError):
        return None
    return max(100, min(900, ((n + 50) // 100) * 100)) if 100 <= n <= 900 else None


def _escape_dq(s: str) -> str:
    return (
        s.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\n", "\\n")
        .replace("\r", "\\r")
        .replace("\t", "\\t")
    )


def _sanitize_font(s: str) -> str:
    return s.replace("\r", "").replace("\n", "")


def resolve_colors(colors_path: Path, defaults: dict) -> dict[str, str]:
    if not colors_path.is_file():
        raise FileNotFoundError(f"colors file not found: {colors_path}")
    c = load_toml_file(colors_path, flat_colors=True)

    def _fill(k: str, v: str) -> None:
        if not c.get(k):
            c[k] = v

    for k, v in (
        ("mode", "dark"),
        ("background", c.get("bg") or "#000000"),
        ("foreground", c.get("fg") or "#ffffff"),
    ):
        _fill(k, v)

    _fill("lighter_background", c.get("selection") or c["background"])
    _fill("dark_foreground", c.get("muted") or c["foreground"])
    _fill("accent", c.get("blue") or c["foreground"])
    _fill("selection", c["lighter_background"])
    _fill("muted", c["dark_foreground"])

    for k, v in (
        ("black", "#000000"), ("white", "#ffffff"), ("red", "#cc241d"),
        ("green", "#98971a"), ("yellow", "#d79921"), ("blue", c["accent"]),
        ("magenta", "#b16286"), ("cyan", "#689d6a"),
    ):
        _fill(k, v)
    _fill("orange", c["yellow"])
    for base in ("red", "green", "yellow", "blue", "magenta", "cyan"):
        _fill(f"bright_{base}", c[base])
    _fill("dark_background", c.get("darker_background") or c["background"])
    _fill("darker_background", c["dark_background"])
    _fill("light_foreground", c["foreground"])
    _fill("bright_foreground", c["foreground"])

    ansi_lo = ("black", "red", "green", "yellow", "blue", "magenta", "cyan", "white")
    for i, name in enumerate(ansi_lo):
        _fill(f"color{i}", c[name])
    _fill("color8", c["dark_foreground"])
    for i, name in enumerate(ansi_lo[1:7], 9):
        _fill(f"color{i}", c.get(f"bright_{name}") or c[f"color{i - 8}"])
    _fill("color15", c["white"])

    fam = defaults["font_family"]
    for role in ROLES:
        _fill(f"font_{role}", fam)
        _fill(f"font_{role}_size", str(defaults[f"size_{role}"]))
        c.setdefault(f"font_{role}_weight", "")
    c.setdefault("font_terminal_fc_weight", "")
    _fill("font_clock_size_lock", "110")
    _fill("font_heading_size_lock", "29")
    _fill("font_body_size_lock", "28")

    is_light = c["mode"] == "light"
    for k, v in (
        ("surface", c["background"]),
        ("surface_sunken", c["dark_background"] if is_light else c["darker_background"]),
        ("surface_raised", c["lighter_background"]),
        ("title", c["bright_foreground"]),
        ("text_subtle", c["muted"]),
        ("text_disabled", c["dark_foreground"]),
        ("border_focused", c["accent"]),
        ("accent_alt", c["accent"]),
        ("success", c["green"]),
        ("warning", c["yellow"]),
        ("error", c["red"]),
        ("info", c["cyan"]),
        ("foot_dim_blend", "white" if is_light else "black"),
    ):
        _fill(k, v)
    _fill("border", c["surface_raised"])
    if not c.get("bright_foreground") or c["bright_foreground"] == c["foreground"]:
        c["bright_foreground"] = c["title"]

    dark_ink, light_ink = (c["title"], c["surface"]) if is_light else (c["surface_sunken"], c["title"])
    for tok, fill in (
        ("on_accent", "accent"), ("on_selection", "selection"),
        ("on_success", "success"), ("on_warning", "warning"), ("on_error", "error"),
    ):
        _fill(tok, contrast_text_on_hex(c[fill], dark_ink, light_ink))
    _fill("divider", _blend_hex(c["text_subtle"], c["surface"], 34, c["border"]))
    _fill("prompt_git_bg", _blend_hex(c["surface_raised"], c["background"], 55, c["selection"]))

    for k in list(c):
        if k.startswith("font_"):
            continue
        v = c[k]
        if HEX8_RE.match(v):
            v = c[k] = v[:7]
        h = v.lstrip("#")
        c[f"{k}_strip"] = h
        if len(v) == 7 and v[0] == "#" and HEX6_RE.match(v):
            c[f"{k}_rgb"] = f"{int(h[0:2], 16)},{int(h[2:4], 16)},{int(h[4:6], 16)}"
    return c


def load_font_layers(files: list[Path]) -> dict[str, dict]:
    merged: dict[str, dict] = {}
    for f in files:
        for sec, tbl in load_toml_file(f).items():
            if isinstance(tbl, dict):
                merged.setdefault(sec, {}).update({k: v for k, v in tbl.items() if v not in (None, "")})
    return merged


def apply_fonts(
    tokens: dict[str, str], raw_fonts: dict[str, dict], defaults: dict,
    *, fonts_global: bool = False, shell_family_fallback: str = "",
) -> dict:
    fam = defaults["font_family"]
    roles, apps = raw_fonts.get("roles", {}), raw_fonts.get("apps", {})
    sizes, weights = raw_fonts.get("sizes", {}), raw_fonts.get("weights", {})

    body = _sanitize_font(str(roles.get("body") or ("" if fonts_global else shell_family_fallback) or fam))
    gtk_raw = _sanitize_font(str(apps.get("gtk") or ""))
    fams = {
        "heading": _sanitize_font(str(roles.get("heading") or fam)),
        "body": body,
        "mono": _sanitize_font(str(roles.get("mono") or fam)),
        "clock": _sanitize_font(str(roles.get("clock") or fam)),
        "terminal": _sanitize_font(str(apps.get("terminal") or fam)).replace(",", " ").replace(":", " "),
        "gtk": gtk_raw or fam,
    }
    eff_sizes = {k: _clamp(sizes.get(k), *SIZE_BOUNDS[k], defaults[f"size_{k}"]) for k in ROLES}
    eff_weights = {k: _norm_weight(weights.get(k)) for k in ROLES}

    for k in ROLES:
        tokens[f"font_{k}"] = fams[k]
        tokens[f"font_{k}_size"] = str(eff_sizes[k])
        tokens[f"font_{k}_weight"] = str(eff_weights[k] or "")
    tokens["font_terminal_fc_weight"] = f":weight={WEIGHT_FC[eff_weights['terminal']]}" if eff_weights["terminal"] else ""
    tokens["font_clock_size_lock"] = str(_clamp((96 * eff_sizes["clock"] + 7) // 14, 48, 160, 96))
    tokens["font_heading_size_lock"] = str(_clamp((31 * eff_sizes["heading"] + 9) // 19, 16, 56, 31))
    tokens["font_body_size_lock"] = str(_clamp((26 * eff_sizes["body"] + 7) // 14, 14, 48, 26))

    # In global fonts scope, omitted apps.gtk uses canonical default (never leaks roles.body)
    return {
        **fams, "gtk_toml": fams["gtk"], "gtk_ui": gtk_raw or (fam if fonts_global else body),
        "sizes": eff_sizes, "weights": eff_weights,
    }


def render_text(template_text: str, tokens: dict[str, str]) -> str:
    return TPL_TOKEN_RE.sub(lambda m: tokens.get(m.group(1), m.group(0)), template_text)


def atomic_write_bytes(path: Path, data: bytes, mode: int = 0o644) -> bool:
    if path.is_file() and not path.is_symlink():
        try:
            if path.read_bytes() == data:
                return False
        except OSError:
            pass
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
    except OSError:
        pass
    tmp = path.parent / f".{path.name}.{os.getpid()}.tmp"
    try:
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, mode)
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        os.chmod(tmp, mode)
        os.replace(tmp, path)
        return True
    except PermissionError:
        tmp.unlink(missing_ok=True)
        # Hardened SDDM layout: root-owned 0555 dir with user-writable 0644 theme.conf
        if path.is_file() and os.access(path, os.W_OK):
            path.write_bytes(data)
            try:
                os.chmod(path, mode)
            except OSError:
                pass
            return True
        return False
    except OSError:
        tmp.unlink(missing_ok=True)
        return False


def atomic_write(path: Path, content: str, mode: int = 0o644) -> bool:
    return atomic_write_bytes(path, content.encode("utf-8"), mode)


def _format_toml_val(val) -> str:
    if isinstance(val, bool):
        return "true" if val else "false"
    if isinstance(val, (int, float)):
        return str(val)
    return f'"{_escape_dq(str(val))}"'


def _parse_drop_rules(csv_rules: str) -> tuple[set[str], set[tuple[str, str]]]:
    secs, keys = set(), set()
    for part in (p.strip() for p in csv_rules.split(",")):
        if part.endswith(".*"):
            secs.add(part[:-2])
        elif "." in part:
            secs_k = part.split(".", 1)
            keys.add((secs_k[0], secs_k[1]))
    return secs, keys


def render_shell_toml(
    base_toml: str, theme_layers: list[Path], global_layers: list[Path],
    drop_secs: set[str], drop_keys: set[tuple[str, str]], fonts: dict,
) -> str:
    sections: dict[str, dict] = {}

    def _merge(data: dict, *, apply_drop: bool = False) -> None:
        for sec, tbl in data.items():
            if not isinstance(tbl, dict) or sec in EXCLUDED_SECTIONS or (apply_drop and sec in drop_secs):
                continue
            dst = sections.setdefault(sec, {})
            for k, v in tbl.items():
                if (sec == "hyprland" and k in EXCLUDED_HYPR_KEYS) or (apply_drop and (sec, k) in drop_keys):
                    continue
                dst[k] = v

    _merge(tomllib.loads(base_toml))
    for f in theme_layers:
        if f.is_file():
            _merge(load_toml_file(f), apply_drop=bool(drop_secs or drop_keys))
    for f in global_layers:
        if f.is_file():
            _merge(load_toml_file(f))

    font_sec = sections.setdefault("font", {})
    for role in ("heading", "body", "mono", "clock"):
        font_sec[f"{role}-size"] = fonts["sizes"][role]
        if fonts["weights"][role]:
            font_sec[f"{role}-weight"] = fonts["weights"][role]

    return "\n\n".join(
        f"[{sec}]\n" + "\n".join(f"{k} = {_format_toml_val(v)}" for k, v in tbl.items())
        for sec, tbl in sections.items() if tbl
    ) + "\n"


def render_fonts_toml(fonts: dict) -> str:
    s, w = fonts["sizes"], fonts["weights"]
    blocks = [
        "[roles]\n" + "\n".join(f'{k} = "{_escape_dq(fonts[k])}"' for k in ("heading", "body", "mono", "clock")),
        f'[apps]\nterminal = "{_escape_dq(fonts["terminal"])}"\ngtk = "{_escape_dq(fonts["gtk_toml"])}"',
        "[sizes]\n" + "\n".join(f"{k} = {s[k]}" for k in ROLES),
    ]
    wt_lines = [f"{k} = {w[k]}" for k in ROLES if w[k]]
    if wt_lines:
        blocks.append("[weights]\n" + "\n".join(wt_lines))
    return "\n\n".join(blocks) + "\n"


def render_hypr_theme_lua(source_files: list[Path]) -> str:
    hv = {}
    for f in source_files:
        hsec = load_toml_file(f).get("hyprland")
        if isinstance(hsec, dict):
            hv.update({k: hsec[k] for k in HYPR_THEME_KEYS if hsec.get(k) not in (None, "")})
    if not hv:
        return "-- No per-theme Hyprland appearance overrides\n"

    lv = lambda v: "true" if v is True else ("false" if v is False else str(v))  # noqa: E731
    meta = json.dumps({k: hv[k] for k in HYPR_THEME_KEYS if k in hv}, separators=(",", ":"))
    lines = [
        "-- Auto-generated per-theme Hyprland appearance overrides",
        f"-- hyprvibe-settings: {meta}",
        "hl.config({", "\tdecoration = {",
    ]
    for k in ("active_opacity", "inactive_opacity"):
        if k in hv:
            lines.append(f"\t\t{k} = {lv(hv[k])},")
    blur_keys = [k for k in ("blur_enabled", "blur_size", "blur_passes") if k in hv]
    if blur_keys:
        lines.append("\t\tblur = {")
        for k in blur_keys:
            lines.append(f"\t\t\t{k.removeprefix('blur_')} = {lv(hv[k])},")
        lines.append("\t\t},")
    if "shadow_enabled" in hv:
        lines.extend(["\t\tshadow = {", f"\t\t\tenabled = {lv(hv['shadow_enabled'])},", "\t\t},"])
    lines.extend(["\t},", "})"])
    return "\n".join(lines) + "\n"


def _env_paths() -> dict[str, Path]:
    home = Path(os.environ.get("HOME") or str(Path.home()))
    uh = Path(os.environ.get("USER_HOME") or str(home))
    prefix = str(uh).rstrip("/") + "/"
    xdg_cfg = os.environ.get("XDG_CONFIG_HOME", "")
    xdg_data = os.environ.get("XDG_DATA_HOME", "")
    cfg = Path(xdg_cfg) if xdg_cfg.startswith(prefix) else uh / ".config"
    data = Path(xdg_data) if xdg_data.startswith(prefix) else uh / ".local/share"
    return {
        "home": home, "user_home": uh, "cfg_home": cfg, "data_home": data,
        "themes_dir": Path(os.environ.get("THEMES_DIR") or ROOT_DIR / "themes"),
        "user_themes_dir": Path(os.environ.get("USER_THEMES_DIR") or home / ".config/hyprvibe/themes"),
        "templates_dir": Path(os.environ.get("TEMPLATES_DIR") or ROOT_DIR / "templates/themed"),
        "state_dir": Path(os.environ.get("STATE_DIR") or home / ".local/state/hyprvibe/current"),
        "ov_root": Path(os.environ.get("HYPRVIBE_THEME_OVERRIDES_DIR") or uh / ".config/hyprvibe/theme-overrides"),
        "scope_file": Path(os.environ.get("HYPRVIBE_THEME_SCOPE_FILE") or cfg / "hyprvibe/theme-scope.toml"),
        "gov_dir": Path(os.environ.get("HYPRVIBE_GLOBAL_OVERRIDES_DIR") or cfg / "hyprvibe/global-overrides"),
    }


def list_themes(paths: dict[str, Path]) -> list[str]:
    seen, out = set(), []
    for base in (paths["themes_dir"], paths["user_themes_dir"]):
        if base.is_dir():
            for entry in sorted(base.iterdir(), key=lambda p: p.name):
                if entry.is_dir() and (entry / "colors.toml").is_file() and entry.name not in seen:
                    seen.add(entry.name)
                    out.append(entry.name)
    return out


def resolve_theme_target(query: str, paths: dict[str, Path]) -> tuple[str, Path] | None:
    if not query or "/" in query or query in (".", ".."):
        return None
    for base in (paths["user_themes_dir"], paths["themes_dir"]):
        cand = base / query
        if cand.is_dir() and (cand / "colors.toml").is_file():
            return query, cand
    norm_q = query.lower().replace(" ", "-").replace("_", "-")
    for base in (paths["user_themes_dir"], paths["themes_dir"]):
        if base.is_dir():
            for cand in sorted(base.iterdir(), key=lambda p: p.name):
                if cand.is_dir() and (cand / "colors.toml").is_file():
                    if cand.name.lower().replace(" ", "-").replace("_", "-") == norm_q:
                        return cand.name, cand
    return None


def _get_scopes(paths: dict[str, Path]) -> dict[str, str]:
    sec = load_toml_file(paths["scope_file"]).get("scope", {})
    sec = sec if isinstance(sec, dict) else {}
    return {t: ("global" if str(sec.get(t, "")).strip() == "global" else "per-theme") for t in ("fonts", "surfaces", "hyprland")}


def _resolve_rounding(paths: dict[str, Path], hypr_rounding: int | None) -> tuple[int, bool]:
    hg = paths["cfg_home"] / "hyprvibe/hypr-global.lua"
    if hg.is_file():
        m = ROUNDING_RE.search(hg.read_text(encoding="utf-8", errors="replace"))
        if m:
            return int(m.group(1), 10), True
    return (hypr_rounding, False) if (hypr_rounding is not None and hypr_rounding >= 0) else (0, False)


def _resolve_desktop_assets(paths: dict[str, Path], defaults: dict) -> tuple[str, str, int]:
    gs = load_toml_file(paths["cfg_home"] / "hyprvibe/global-shell.toml")
    uh = paths["user_home"]
    dirs = [Path(d) for d in (os.environ.get("HYPRVIBE_ICON_DIRS") or f"{uh}/.local/share/icons:{uh}/.icons:/usr/share/icons").split(":") if d]
    has_icon = lambda n: bool(n) and any((d / n / "index.theme").is_file() for d in dirs)  # noqa: E731
    has_cur = lambda n: bool(n) and any((d / n / "cursors").is_dir() or (d / n / "hyprcursors").is_dir() for d in dirs)  # noqa: E731

    cur = gs.get("cursor") if isinstance(gs.get("cursor"), dict) else {}
    cursor_theme = str(cur.get("theme", "")).strip()
    if not has_cur(cursor_theme):
        cursor_theme = defaults["cursor_theme"]
    raw_csize = cur.get("size")
    try:
        parsed_csize = int(raw_csize) if raw_csize is not None and str(raw_csize).isdigit() else -1
    except (TypeError, ValueError):
        parsed_csize = -1
    cursor_size = parsed_csize if 16 <= parsed_csize <= 64 else defaults["cursor_size"]

    ico = gs.get("icons") if isinstance(gs.get("icons"), dict) else {}
    ic_cand = str(ico.get("base", "")).strip()
    if has_icon(ic_cand):
        icon_theme = ic_cand
    else:
        tf = paths["state_dir"] / "theme/icons.theme"
        t_cand = tf.read_text(encoding="utf-8", errors="replace").strip() if tf.is_file() else ""
        icon_theme = t_cand if has_icon(t_cand) else (defaults["icon_pack"] if has_icon(defaults["icon_pack"]) else defaults["icon_fallback"])
    return icon_theme, cursor_theme, cursor_size


def discover_librewolf_profiles(user_home: Path) -> list[Path]:
    prefix = str(user_home).rstrip("/") + "/"
    xdg_cfg = os.environ.get("XDG_CONFIG_HOME", "").rstrip("/")
    cfg_home = Path(xdg_cfg) if xdg_cfg.startswith(prefix) else user_home / ".config"
    seen_roots, seen_profs, profiles = set(), set(), []

    def _add(cand: Path) -> None:
        if cand.is_dir():
            real = os.path.realpath(cand)
            if real not in seen_profs:
                seen_profs.add(real)
                profiles.append(cand)

    for root in (cfg_home / "librewolf/librewolf", user_home / ".config/librewolf/librewolf", user_home / ".librewolf"):
        if not root.is_dir() or str(root) in seen_roots:
            continue
        seen_roots.add(str(root))
        for ini_name in ("installs.ini", "profiles.ini"):
            ini = root / ini_name
            if not ini.is_file():
                continue
            text = ini.read_text(encoding="utf-8", errors="replace")
            if ini_name == "installs.ini":
                for rel in re.findall(r"^\s*Default\s*=\s*(.+?)\s*$", text, re.M):
                    _add(Path(rel) if rel.startswith("/") else root / rel)
            else:
                for block in re.split(r"(?m)^(?=\[)", text):
                    if not block.lstrip().startswith("[Profile"):
                        continue
                    mp = re.search(r"^\s*Path\s*=\s*(.+?)\s*$", block, re.M)
                    mr = re.search(r"^\s*IsRelative\s*=\s*(\S+)", block, re.M)
                    if mp:
                        p = mp.group(1)
                        _add(Path(p) if (p.startswith("/") or (mr and mr.group(1) == "0")) else root / p)
    return profiles


def install_librewolf_profiles(tpl_dir: Path, state_dir: Path, user_home: Path, defaults: dict) -> None:
    if not tpl_dir.is_dir():
        return
    tok_file = state_dir / "librewolf-tokens.css"
    if tok_file.is_file():
        tokens_css = tok_file.read_text(encoding="utf-8")
    else:
        tpl_file = tpl_dir / "librewolf-tokens.css.tpl"
        fam = _escape_dq(_sanitize_font(defaults["font_family"]))
        fb = {
            "background": "#000000", "dark_background": "#0d0d0d", "darker_background": "#080808",
            "lighter_background": "#1e1e1e", "foreground": "#b0b0b0", "bright_foreground": "#f5f5f5",
            "accent": "#8f8f8f", "on_accent": "#f5f5f5", "selection": "#2e2e2e", "muted": "#6e6e6e",
            "red": "#cc241d", "yellow": "#d79921", "green": "#98971a", "blue": "#458588",
            "librewolf_font_ui": fam, "librewolf_font_mono": fam,
            "librewolf_win_r": "0", "librewolf_ctrl_r": "0", "librewolf_small_r": "0",
            "librewolf_pill_r": "0", "librewolf_scheme": "dark",
        }
        tokens_css = render_text(tpl_file.read_text(encoding="utf-8"), fb) if tpl_file.is_file() else ""

    def _expand(text: str) -> str:
        cleaned = re.sub(r'^@import\s+"hyprvibe-tokens\.css";\s*\n?', "", text, flags=re.M)
        def _inc(m: re.Match) -> str:
            p = tpl_dir / m.group(2)
            if not p.is_file():
                return m.group(0)
            return "\n".join((m.group(1) + ln if ln.strip() else "") for ln in p.read_text(encoding="utf-8").splitlines())
        return INCLUDE_RE.sub(_inc, cleaned)

    bodies = {}
    for name in ("userChrome.css", "userContent.css"):
        src = tpl_dir / name
        if src.is_file():
            body = "/* Managed by HyprVibe theme engine. Do not edit directly. */\n" + tokens_css.rstrip("\n") + "\n\n" + _expand(src.read_text(encoding="utf-8")).lstrip("\n")
            bodies[name] = body if body.endswith("\n") else body + "\n"

    for prof in discover_librewolf_profiles(user_home):
        chrome = prof / "chrome"
        chrome.mkdir(parents=True, exist_ok=True)
        for name, content in bodies.items():
            dst = chrome / name
            if dst.is_symlink():
                dst.unlink()
            elif dst.exists():
                cur = dst.read_text(encoding="utf-8", errors="replace")
                if "Managed by HyprVibe" not in cur and '@import "hyprvibe-tokens.css";' not in cur:
                    import time
                    dst.rename(chrome / f"{name}.hyprvibe_bak_{time.strftime('%Y%m%d_%H%M%S')}")
            atomic_write(dst, content)


def sync_sddm_target(target_root: Path, bg_src: Path | None, sddm_tokens: dict[str, str]) -> None:
    if not target_root.is_dir():
        return
    assets_dir = target_root / "assets"
    bg_name = "default-bg.jpg"
    if bg_src and bg_src.is_file():
        ext = bg_src.suffix.lower().lstrip(".")
        bg_name = f"default-bg.{ext if ext in ('jpg', 'jpeg', 'png', 'webp') else 'jpg'}"
        if not assets_dir.is_dir() and os.access(target_root, os.W_OK):
            assets_dir.mkdir(parents=True, exist_ok=True)
        if assets_dir.is_dir() and os.access(assets_dir, os.W_OK):
            try:
                os.chmod(assets_dir, 0o755)
            except OSError:
                pass
            atomic_write_bytes(assets_dir / bg_name, bg_src.read_bytes(), 0o644)
            for old in assets_dir.glob("default-bg.*"):
                if old.name != bg_name:
                    old.unlink(missing_ok=True)
    elif assets_dir.is_dir():
        existing = sorted(assets_dir.glob("default-bg.*"))
        if existing:
            bg_name = existing[0].name

    tpl = (ROOT_DIR / "templates/sddm/theme.conf.tpl").read_text(encoding="utf-8")
    atomic_write(target_root / "theme.conf", render_text(tpl, {**sddm_tokens, "sddm_bg_name": bg_name}))


def render_appearance_targets(
    paths: dict[str, Path], tokens: dict[str, str], fonts: dict, defaults: dict,
    rounding: int, sddm_bg: Path | None,
) -> dict[str, str]:
    r = max(0, rounding)
    ctrl_r = min(8, r - 4 if r > 4 else (r - 1 if r > 2 else r)) if r > 0 else 0
    small_r = (4 if ctrl_r > 4 else (ctrl_r // 2 if ctrl_r > 1 else 1)) if r > 0 else 0

    gtk_fam, gtk_pt, gtk_wt = _sanitize_font(fonts["gtk_ui"]), fonts["sizes"]["gtk"], fonts["weights"]["gtk"]
    gtk_font_spec = f"{gtk_fam} {WEIGHT_LABEL[gtk_wt]} {gtk_pt}" if gtk_wt else f"{gtk_fam} {gtk_pt}"
    icon_theme, cursor_theme, cursor_size = _resolve_desktop_assets(paths, defaults)
    is_light = tokens.get("mode") == "light"
    color_scheme = "prefer-light" if is_light else "prefer-dark"
    gtk_theme_name = "adw-gtk3" if is_light else "adw-gtk3-dark"

    dunst_font, dunst_wt = fonts["body"], fonts["weights"]["body"]
    dunst_pt = _clamp((fonts["sizes"]["body"] * 3 + 2) // 4, 8, 18, 11)
    dunst_spec = f"{dunst_font} {WEIGHT_LABEL[dunst_wt]} {dunst_pt}" if dunst_wt else f"{dunst_font} {dunst_pt}"

    tt = {
        **tokens,
        "rounding": str(r), "win_r": str(r), "ctrl_r": str(ctrl_r),
        "small_r": str(small_r), "switch_r": "999" if r > 0 else "0",
        "gtk_font_escaped": _escape_dq(gtk_fam), "gtk_pt_size": str(gtk_pt),
        "gtk_weight_css": f"\n    font-weight: {gtk_wt};" if gtk_wt else "",
        "gtk_theme_name": gtk_theme_name, "gtk_dark_pref": "0" if is_light else "1",
        "gtk_font_spec_escaped": _escape_dq(gtk_font_spec),
        "icon_theme_escaped": _escape_dq(icon_theme),
        "cursor_theme_escaped": _escape_dq(cursor_theme), "cursor_size": str(cursor_size),
        "dunst_pb_r": str(min(4, r) if r > 0 else 0), "dunst_font_spec": dunst_spec,
        "librewolf_font_ui": _escape_dq(gtk_fam),
        "librewolf_font_mono": _escape_dq(_sanitize_font(fonts["mono"])),
        "librewolf_win_r": str(r), "librewolf_ctrl_r": str(min(6, r)),
        "librewolf_small_r": str(min(4, r)), "librewolf_pill_r": "9999" if r > 0 else "0",
        "librewolf_scheme": "light" if is_light else "dark",
    }

    tdir, sdir = ROOT_DIR / "templates/targets", paths["state_dir"]
    dunst_changed = atomic_write(
        paths["user_home"] / ".config/dunst/dunstrc.d/99-hyprvibe-settings.conf",
        render_text((tdir / "dunst-settings.conf.tpl").read_text(encoding="utf-8"), tt),
    )
    for tpl_name, dst in (
        ("gtk-appearance.css.tpl", sdir / "gtk-appearance.css"),
        ("hyprlock-rounding.conf.tpl", sdir / "hyprlock-rounding.conf"),
        ("gtkrc-2.0.tpl", sdir / "gtkrc-2.0"),
        ("hypr-cursor.lua.tpl", sdir / "hypr-cursor.lua"),
        ("icon-index.theme.tpl", paths["data_home"] / "icons/default/index.theme"),
    ):
        atomic_write(dst, render_text((tdir / tpl_name).read_text(encoding="utf-8"), tt))

    lw_dir = ROOT_DIR / "templates/librewolf"
    lw_tpl = lw_dir / "librewolf-tokens.css.tpl"
    if lw_tpl.is_file():
        atomic_write(sdir / "librewolf-tokens.css", render_text(lw_tpl.read_text(encoding="utf-8"), tt))
        install_librewolf_profiles(lw_dir, sdir, paths["user_home"], defaults)

    sddm_tokens = {
        "sddm_accent": tokens.get("accent", "#b2b2b2"),
        "sddm_surface": tokens.get("surface", "#000000"),
        "sddm_foreground": tokens.get("foreground", "#bdbdbd"),
        "sddm_muted": tokens.get("text_subtle", "#666666"),
        "sddm_error": tokens.get("error", "#fb4934"),
        "sddm_border": tokens.get("border", "#383838"),
        "sddm_rounding": str(r),
    }
    for env_var in ("REPO_SDDM_DIR", "SDDM_THEME_DIR"):
        raw_dir = os.environ.get(env_var, "").strip()
        if raw_dir:
            sync_sddm_target(Path(raw_dir), sddm_bg, sddm_tokens)

    return {
        "dunst_font": dunst_font, "dunst_changed": "1" if dunst_changed else "0",
        "color_scheme": color_scheme, "gtk_theme_name": gtk_theme_name,
        "gtk_font_spec": gtk_font_spec, "icon_theme": icon_theme,
        "cursor_theme": cursor_theme, "cursor_size": str(cursor_size),
    }


def _print_meta(meta: dict[str, str]) -> None:
    sys.stdout.write("".join(f"{k}\t{str(v).replace(chr(13), '').replace(chr(10), '')}\n" for k, v in meta.items()))


def _flag_int(args: list[str], flag: str) -> int | None:
    if flag in args:
        i = args.index(flag) + 1
        if i < len(args) and args[i].isdigit():
            return int(args[i], 10)
    return None


def _read_nul_map() -> dict[str, str]:
    parts = sys.stdin.buffer.read().split(b"\0")
    return {
        parts[i].decode("utf-8", errors="replace"): parts[i + 1].decode("utf-8", errors="replace")
        for i in range(0, len(parts) - 1, 2) if parts[i]
    }


def cmd_compile(args: list[str]) -> int:
    if not args:
        sys.stderr.write("Error: Theme name required. Usage: hyprvibe-theme set <theme_name>\n")
        return 1
    paths, defaults = _env_paths(), load_defaults()
    resolved = resolve_theme_target(args[0], paths)
    if not resolved:
        sys.stderr.write(f"Error: Theme '{args[0]}' does not exist.\n")
        return 1
    theme_name, target_dir = resolved
    sdir, ov_dir, gov_dir = paths["state_dir"], paths["ov_root"] / theme_name, paths["gov_dir"]
    sdir.mkdir(parents=True, exist_ok=True)
    scopes = _get_scopes(paths)
    drop_surf, drop_fx, fonts_glob = scopes["surfaces"] == "global", scopes["hyprland"] == "global", scopes["fonts"] == "global"

    font_files = [gov_dir / "fonts.toml"] if fonts_glob else [target_dir / "fonts.toml", ov_dir / "fonts.toml"]
    tokens = resolve_colors(target_dir / "colors.toml", defaults)
    fonts = apply_fonts(tokens, load_font_layers(font_files), defaults, fonts_global=fonts_glob)

    drop_csv = ",".join(
        ([defaults["scope_surfaces"]] if drop_surf else []) + ([defaults["scope_hyprland"]] if drop_fx else [])
    )
    drop_secs, drop_keys = _parse_drop_rules(drop_csv)
    theme_layers = [target_dir / "defaults.toml", ov_dir / "theme.toml"]
    global_layers = ([gov_dir / "surfaces.toml"] if drop_surf else []) + ([gov_dir / "hyprland.toml"] if drop_fx else [])

    tpl_dir = paths["templates_dir"]
    if not tpl_dir.is_dir():
        sys.stderr.write(f"Error: Templates directory not found: {tpl_dir}\n")
        return 1
    for tpl in sorted(tpl_dir.glob("*.tpl")):
        out_name = tpl.name[:-4]
        tpl_text = tpl.read_text(encoding="utf-8")
        if out_name == "shell.toml":
            safe_tokens = {**tokens, **{f"font_{k}": _escape_dq(fonts[k]) for k in ROLES}}
            rendered = render_shell_toml(
                render_text(tpl_text, safe_tokens), theme_layers, global_layers, drop_secs, drop_keys, fonts
            )
        else:
            rendered = render_text(tpl_text, tokens)
        atomic_write(sdir / out_name, rendered)

    atomic_write(sdir / "fonts.toml", render_fonts_toml(fonts))
    atomic_write(sdir / "hypr-theme.lua", render_hypr_theme_lua([gov_dir / "hyprland.toml"] if drop_fx else theme_layers))
    atomic_write_bytes(sdir / "colors.toml", (target_dir / "colors.toml").read_bytes(), 0o644)
    atomic_write(sdir / "theme.name", f"{theme_name}\n")

    tlink = sdir / "theme"
    if not (tlink.is_symlink() and os.readlink(tlink) == str(target_dir)):
        tmp_lnk = sdir / f".theme.{os.getpid()}.lnk"
        tmp_lnk.unlink(missing_ok=True)
        os.symlink(target_dir, tmp_lnk)
        os.replace(tmp_lnk, tlink)

    wall_root = paths["user_home"] / "Pictures/Wallpapers"
    try:
        wall_root.mkdir(parents=True, exist_ok=True)
        for t in list_themes(paths):
            (wall_root / t).mkdir(exist_ok=True)
    except OSError:
        pass

    bgs = [
        p for d in (target_dir / "backgrounds", wall_root / theme_name) if d.is_dir()
        for p in sorted(d.iterdir(), key=lambda x: x.name) if p.is_file() and p.suffix.lower() in BG_EXTS
    ]
    sddm_bg = bgs[int.from_bytes(os.urandom(2), "big") % len(bgs)] if bgs else None
    rounding, from_file = _resolve_rounding(paths, _flag_int(args[1:], "--hypr-rounding"))
    meta = render_appearance_targets(paths, tokens, fonts, defaults, rounding, sddm_bg)
    meta.update({
        "theme_name": theme_name, "target_dir": str(target_dir),
        "background": tokens.get("background", "#000000"),
        "first_bg": str(bgs[0]) if bgs else "",
        "need_rounding_resync": "0" if from_file else "1", "used_rounding": str(rounding),
    })
    _print_meta(meta)
    return 0


def cmd_sync_appearance(args: list[str]) -> int:
    paths, defaults = _env_paths(), load_defaults()
    sdir = paths["state_dir"]
    cfile = sdir / "colors.toml"
    if not cfile.is_file():
        return 0
    fonts_glob = _get_scopes(paths)["fonts"] == "global"
    shell_fam = ""
    if fonts_glob:
        font_files = [paths["gov_dir"] / "fonts.toml"]
    else:
        tname = (sdir / "theme.name").read_text(encoding="utf-8", errors="replace").strip() if (sdir / "theme.name").is_file() else ""
        res = resolve_theme_target(tname, paths) if tname else None
        font_files = ([res[1] / "fonts.toml"] if res else []) + [sdir / "fonts.toml"] + ([paths["ov_root"] / tname / "fonts.toml"] if tname else [])
        fsec = load_toml_file(sdir / "shell.toml").get("font")
        shell_fam = str(fsec.get("family") or "") if isinstance(fsec, dict) else ""

    tokens = resolve_colors(cfile, defaults)
    fonts = apply_fonts(tokens, load_font_layers(font_files), defaults, fonts_global=fonts_glob, shell_family_fallback=shell_fam)
    rounding, _ = _resolve_rounding(paths, _flag_int(args, "--hypr-rounding"))
    _print_meta(render_appearance_targets(paths, tokens, fonts, defaults, rounding, None))
    return 0


def cmd_get(args: list[str]) -> int:
    if not args:
        sys.stderr.write("Error: Key required. Usage: hyprvibe-theme get <color_key>\n")
        return 1
    paths, defaults = _env_paths(), load_defaults()
    sdir = paths["state_dir"]
    current = (sdir / "theme.name").read_text(encoding="utf-8", errors="replace").strip() if (sdir / "theme.name").is_file() else "monochrome"
    res = resolve_theme_target(current, paths)
    tname, tdir = res if res else (current, None)
    cfile = sdir / "colors.toml"
    if not cfile.is_file():
        cfile = (tdir / "colors.toml") if (tdir and (tdir / "colors.toml").is_file()) else (paths["themes_dir"] / current / "colors.toml")
    if not cfile.is_file():
        sys.stderr.write("Error: No active colors file found\n")
        return 1

    fonts_glob = _get_scopes(paths)["fonts"] == "global"
    if fonts_glob:
        font_files = [paths["gov_dir"] / "fonts.toml"]
    else:
        font_files = [p for p in ((tdir / "fonts.toml" if tdir else None), paths["ov_root"] / tname / "fonts.toml") if p and p.is_file()]
        if not font_files and (sdir / "fonts.toml").is_file():
            font_files = [sdir / "fonts.toml"]

    tokens = resolve_colors(cfile, defaults)
    apply_fonts(tokens, load_font_layers(font_files), defaults, fonts_global=fonts_glob)
    val = tokens.get(args[0])
    if val:
        sys.stdout.write(val + "\n")
        return 0
    return 1


def cmd_sddm_seed(args: list[str]) -> int:
    if not args:
        return 1
    toks = {
        "sddm_bg_name": "default-bg.jpg", "sddm_accent": "#b2b2b2", "sddm_surface": "#000000",
        "sddm_foreground": "#bdbdbd", "sddm_muted": "#666666", "sddm_error": "#fb4934",
        "sddm_border": "#383838", "sddm_rounding": "0",
    }
    tpl = (ROOT_DIR / "templates/sddm/theme.conf.tpl").read_text(encoding="utf-8")
    atomic_write(Path(args[0]), render_text(tpl, toks))
    return 0


def cmd_dump_colors(args: list[str]) -> int:
    if not args:
        return 1
    defaults = load_defaults()
    try:
        tokens = resolve_colors(Path(args[0]), defaults)
    except FileNotFoundError as exc:
        sys.stderr.write(f"Error: {exc}\n")
        return 1
    if len(args) > 1:
        apply_fonts(tokens, load_font_layers([Path(p) for p in args[1:]]), defaults)
    sys.stdout.buffer.write(b"".join(k.encode() + b"\0" + str(v).encode() + b"\0" for k, v in tokens.items()))
    return 0


def cmd_render_template(args: list[str]) -> int:
    if len(args) < 2 or not Path(args[0]).is_file():
        sys.stderr.write(f"Error: Template not found: {args[0] if args else ''}\n")
        return 1
    atomic_write(Path(args[1]), render_text(Path(args[0]).read_text(encoding="utf-8"), _read_nul_map()))
    return 0


def cmd_render_all(args: list[str]) -> int:
    if len(args) < 2 or not Path(args[0]).is_dir():
        sys.stderr.write(f"Error: Templates directory not found: {args[0] if args else ''}\n")
        return 1
    out_dir, tokens = Path(args[1]), _read_nul_map()
    out_dir.mkdir(parents=True, exist_ok=True)
    for tpl in sorted(Path(args[0]).glob("*.tpl")):
        atomic_write(out_dir / tpl.name[:-4], render_text(tpl.read_text(encoding="utf-8"), tokens))
    return 0


def cmd_link_librewolf(args: list[str]) -> int:
    if len(args) < 2:
        return 1
    uh = Path(args[2]) if len(args) >= 3 and args[2] else _env_paths()["user_home"]
    install_librewolf_profiles(Path(args[0]), Path(args[1]), uh, load_defaults())
    return 0


COMMANDS = {
    "compile": cmd_compile,
    "sync-appearance": cmd_sync_appearance,
    "get": cmd_get,
    "list": lambda _a: (sys.stdout.write("\n".join(list_themes(_env_paths())) + "\n"), 0)[1],
    "sddm-seed": cmd_sddm_seed,
    "dump-colors": cmd_dump_colors,
    "render-template": cmd_render_template,
    "render-all": cmd_render_all,
    "link-librewolf": cmd_link_librewolf,
}


def main(argv: list[str]) -> int:
    fn = COMMANDS.get(argv[0]) if argv else None
    if not fn:
        sys.stderr.write(f"Usage: theme_compile.py <{'|'.join(COMMANDS)}> ...\n")
        return 1
    return fn(argv[1:])


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
