#!/usr/bin/env python3
"""
Build the production monochrome GRUB2 theme into grub-theme/hyprvibe/.

Engine-verified against GNU GRUB2 C source (gui_canvas.c, gui_image.c, gui_label.c,
gui_list.c, gui_progress_bar.c):
  1. gui_canvas.c:canvas_add() prepends children to a singly linked list, so theme.txt
     is painted in REVERSE order (LAST component paints FIRST as background; FIRST
     component paints LAST on top!). Therefore card_bg.png MUST be LAST in theme.txt.
  2. gui_image.c:image_get_minimal_size() clamps width/height to raw bitmap dimensions,
     so 1px borders & dividers MUST use 1x1 RGBA PNGs.
  3. gui_progress_bar.c:progress_bar_get_minimal_size() enforces min height = 28px;
     to render a crisp 3px progress bar seated on the 1px footer divider, bar_n.png is
     1x12 transparent and bar_s.png is 1x13 transparent (28 - 12 - 13 = 3px track).
  4. All bands are strictly non-overlapping (header, boot_menu, progress_bar, footer).
  5. Zero branding / zero left-side vertical accent bar / no terminal-box border flash.
"""

import os
import shutil
import struct
import subprocess
from PIL import Image

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(REPO_ROOT, "grub-theme", "hyprvibe")

FONT_ORBITRON_BOLD = "/usr/share/fonts/TTF/Orbitron Bold.ttf"
FONT_OXANIUM_REG = "/usr/share/fonts/TTF/Oxanium-Regular.ttf"
FONT_OXANIUM_BOLD = "/usr/share/fonts/TTF/Oxanium-Bold.ttf"
FONT_PROTO_REG = "/usr/share/fonts/TTF/0xProtoNerdFont-Regular.ttf"

# Exact monochrome tokens
CARD_BG = (10, 10, 10, 255)       # #0a0a0a
CARD_BORDER = (74, 74, 74, 255)   # #4a4a4a crisp 1px outer card border
DIVIDER = (38, 38, 38, 255)       # #262626 hairline header/footer divider
HL_FILL = (32, 32, 32, 255)       # #202020 selection fill
HL_BORDER = (128, 128, 128, 255)  # #808080 equal 4-sided 1px selection border
BAR_FILL = (210, 210, 210, 255)   # #d2d2d2 crisp 3px progress fill on footer splitter
SCROLL_THUMB = (96, 96, 96, 255)  # #606060 thin monochrome scrollbar thumb

GLYPH_RANGE = "0x0020-0x00FF,0x2010-0x2026"


def make_pf2(ttf_path, size, out_pf2, family_name):
    subprocess.run(
        [
            "grub-mkfont",
            "-s", str(size),
            "-n", family_name,
            "-r", GLYPH_RANGE,
            "-o", out_pf2,
            ttf_path,
        ],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    return read_pf2_metrics(out_pf2)


def read_pf2_metrics(pf2_path):
    data = open(pf2_path, "rb").read()
    i = 0
    info = {"name": None, "asce": 0, "desc": 0, "maxh": 0}
    while i + 8 <= len(data):
        tag = data[i:i+4]
        sz = struct.unpack(">I", data[i+4:i+8])[0]
        body = data[i+8:i+8+sz]
        if tag == b"NAME":
            info["name"] = body.rstrip(b"\x00").decode("utf-8")
        elif tag == b"ASCE" and sz == 2:
            info["asce"] = struct.unpack(">H", body)[0]
        elif tag == b"DESC" and sz == 2:
            info["desc"] = struct.unpack(">H", body)[0]
        elif tag == b"MAXH" and sz == 2:
            info["maxh"] = struct.unpack(">H", body)[0]
        elif tag == b"DATA":
            break
        i += 8 + sz
    return info


def build_surface_assets(out_dir):
    """1x1 solid RGBA PNGs so gui_image.c get_minimal_size() allows true 1px lines."""
    Image.new("RGBA", (1, 1), CARD_BG).save(os.path.join(out_dir, "card_bg.png"))
    Image.new("RGBA", (1, 1), CARD_BORDER).save(os.path.join(out_dir, "card_border.png"))
    Image.new("RGBA", (1, 1), DIVIDER).save(os.path.join(out_dir, "divider.png"))


def build_select_9slice(out_dir):
    """Uniform 4-sided 1px crisp selection box with 20px left/right padding (no left accent bar)."""
    pad_x = 20

    Image.new("RGBA", (1, 1), HL_FILL).save(os.path.join(out_dir, "select_c.png"))
    Image.new("RGBA", (1, 1), HL_BORDER).save(os.path.join(out_dir, "select_n.png"))
    Image.new("RGBA", (1, 1), HL_BORDER).save(os.path.join(out_dir, "select_s.png"))

    for name in ("select_nw.png", "select_ne.png", "select_sw.png", "select_se.png"):
        Image.new("RGBA", (pad_x, 1), HL_BORDER).save(os.path.join(out_dir, name))

    img_w = Image.new("RGBA", (pad_x, 1), HL_FILL)
    img_w.putpixel((0, 0), HL_BORDER)
    img_w.save(os.path.join(out_dir, "select_w.png"))

    img_e = Image.new("RGBA", (pad_x, 1), HL_FILL)
    img_e.putpixel((pad_x - 1, 0), HL_BORDER)
    img_e.save(os.path.join(out_dir, "select_e.png"))


def build_progress_and_scrollbar(out_dir):
    """
    gui_progress_bar.c forces min height = 28px.
    Transparent bar_n (1x12) + bar_s (1x13) pad leaves an exact 3px inner track
    (28 - 12 - 13 = 3px) at y = top + 12..top + 14.
    bar_hl (1x1 borders + 1x1 center = 3px total drawn height) glides smoothly along the
    1px footer divider with zero thick-bar bloat!
    """
    transparent = (0, 0, 0, 0)
    Image.new("RGBA", (1, 12), transparent).save(os.path.join(out_dir, "bar_nw.png"))
    Image.new("RGBA", (1, 12), transparent).save(os.path.join(out_dir, "bar_n.png"))
    Image.new("RGBA", (1, 12), transparent).save(os.path.join(out_dir, "bar_ne.png"))
    Image.new("RGBA", (1, 1), transparent).save(os.path.join(out_dir, "bar_w.png"))
    Image.new("RGBA", (1, 1), transparent).save(os.path.join(out_dir, "bar_c.png"))
    Image.new("RGBA", (1, 1), transparent).save(os.path.join(out_dir, "bar_e.png"))
    Image.new("RGBA", (1, 13), transparent).save(os.path.join(out_dir, "bar_sw.png"))
    Image.new("RGBA", (1, 13), transparent).save(os.path.join(out_dir, "bar_s.png"))
    Image.new("RGBA", (1, 13), transparent).save(os.path.join(out_dir, "bar_se.png"))

    for suffix in ("nw", "n", "ne", "w", "c", "e", "sw", "s", "se"):
        Image.new("RGBA", (1, 1), BAR_FILL).save(os.path.join(out_dir, f"bar_hl_{suffix}.png"))

    # Thin 3px monochrome scrollbar thumb inside an 8px slot
    for name, h in (("slider_n.png", 4), ("slider_c.png", 1), ("slider_s.png", 4)):
        img = Image.new("RGBA", (8, h), transparent)
        for y in range(h):
            img.putpixel((3, y), SCROLL_THUMB)
            img.putpixel((4, y), SCROLL_THUMB)
            img.putpixel((5, y), SCROLL_THUMB)
        img.save(os.path.join(out_dir, name))


def write_theme_txt(out_dir, metrics):
    # Card frame: left=24%, width=52% (right=76%), top=22%, height=56% (bottom=78%)
    # Header inner band: 22%+1 .. 22%+85 (85px tall) -> optical center at 22%+43
    # Header divider:    22%+86 (1px)
    # Entries band:      22%+102 .. 78%-90 -> height = 56%-192
    # Progress bar box:  top=78%-87, height=28 -> 3px visible fill at 78%-75..78%-73
    #                    (straddles/rests directly on top of the 1px footer divider at 78%-74!)
    # Footer divider:    78%-74 (1px)
    # Footer inner band: 78%-73 .. 78%-2 (72px tall) -> optical center at 78%-37
    hdr_asce = metrics["hdr"]["asce"]
    hdr_h = metrics["hdr"]["asce"] + metrics["hdr"]["desc"]
    # Optical cap center sits ~0.62*asce below bounds.top in PF2 rasterized fonts
    hdr_top_off = round(43 - (hdr_asce * 0.62))

    hint_asce = metrics["hint"]["asce"]
    hint_h = metrics["hint"]["asce"] + metrics["hint"]["desc"]
    hint_bot_off = round(37 + (hint_asce * 0.62))

    cd_asce = metrics["cd"]["asce"]
    cd_h = metrics["cd"]["asce"] + metrics["cd"]["desc"]
    cd_bot_off = round(37 + (cd_asce * 0.62))

    # CRITICAL GRUB2 Z-ORDER RULE (gui_canvas.c:canvas_add prepends at head of list):
    # Components declared FIRST in theme.txt paint LAST (TOP / FOREGROUND).
    # Components declared LAST in theme.txt paint FIRST (BOTTOM / BACKGROUND).
    theme_txt = f"""# Minimal Monochrome GRUB2 Theme (Resolution-Independent)
title-text: ""
desktop-color: "#000000"

# Borderless monochrome terminal styling for Edit (E) and Console (C)
message-font: "{metrics['term']['name']}"
message-color: "#bdbdbd"
message-bg-color: "#000000"
terminal-font: "{metrics['term']['name']}"
terminal-left: "0%"
terminal-top: "0%"
terminal-width: "100%"
terminal-height: "100%"
terminal-border: "0"

# ------------------------------------------------------------------------------
# LAYER 1 (TOP / FOREGROUND — painted LAST due to gui_canvas.c head-prepend)
# ------------------------------------------------------------------------------

# Header title: BOOT OPTIONS (Orbitron Bold 32, optically centered in 85px header band)
+ label {{
    left = 24%+30
    top = 22%+{hdr_top_off}
    width = 52%-60
    height = {hdr_h + 6}
    align = "left"
    text = "BOOT OPTIONS"
    font = "{metrics['hdr']['name']}"
    color = "#f2f2f2"
}}

# Footer key hints (0xProto Regular 19, left, optically centered in 72px footer band)
+ label {{
    left = 24%+30
    top = 78%-{hint_bot_off}
    width = 52%-280
    height = {hint_h + 6}
    align = "left"
    text = "Up/Dn Select  Enter Boot  E Edit  C Shell  Esc Back"
    font = "{metrics['hint']['name']}"
    color = "#7a7a7a"
}}

# Footer timeout countdown (Oxanium Regular 24, bottom-right, vanishes with bar on keypress)
+ label {{
    id = "__timeout__"
    left = 76%-250
    top = 78%-{cd_bot_off}
    width = 220
    height = {cd_h + 6}
    align = "right"
    text = "Booting in %ds"
    font = "{metrics['cd']['name']}"
    color = "#bdbdbd"
}}

# Full-width 3px timeout progress bar seated directly on top of the 1px footer splitter
# (height=28 satisfies gui_progress_bar.c minimum; bar_n=12px + bar_s=13px transparent padding)
+ progress_bar {{
    id = "__timeout__"
    left = 24%+1
    top = 78%-87
    width = 52%-2
    height = 28
    show_text = false
    bar_style = "bar_*.png"
    highlight_style = "bar_hl_*.png"
}}

# ------------------------------------------------------------------------------
# LAYER 2 (MIDDLE — dynamic boot entries strictly between header & footer)
# ------------------------------------------------------------------------------
+ boot_menu {{
    left = 24%+18
    top = 22%+102
    width = 52%-36
    height = 56%-192
    item_font = "{metrics['item']['name']}"
    selected_item_font = "{metrics['sel']['name']}"
    item_color = "#7a7a7a"
    selected_item_color = "#f2f2f2"
    item_height = 60
    item_padding = 0
    item_spacing = 8
    icon_width = 0
    icon_height = 0
    item_icon_space = 0
    selected_item_pixmap_style = "select_*.png"
    scrollbar = true
    scrollbar_width = 8
    scrollbar_thumb = "slider_*.png"
}}

# ------------------------------------------------------------------------------
# LAYER 3 (CARD CHROME — crisp 1px dividers & outer borders)
# ------------------------------------------------------------------------------
+ image {{
    left = 24%+1
    top = 22%+86
    width = 52%-2
    height = 1
    file = "divider.png"
}}
+ image {{
    left = 24%+1
    top = 78%-74
    width = 52%-2
    height = 1
    file = "divider.png"
}}
+ image {{
    left = 24%
    top = 22%
    width = 52%
    height = 1
    file = "card_border.png"
}}
+ image {{
    left = 24%
    top = 78%-1
    width = 52%
    height = 1
    file = "card_border.png"
}}
+ image {{
    left = 24%
    top = 22%
    width = 1
    height = 56%
    file = "card_border.png"
}}
+ image {{
    left = 76%-1
    top = 22%
    width = 1
    height = 56%
    file = "card_border.png"
}}

# ------------------------------------------------------------------------------
# LAYER 4 (BOTTOM / BACKGROUND — declared LAST so gui_canvas.c paints it FIRST!)
# ------------------------------------------------------------------------------
+ image {{
    left = 24%
    top = 22%
    width = 52%
    height = 56%
    file = "card_bg.png"
}}
"""
    with open(os.path.join(out_dir, "theme.txt"), "w", encoding="utf-8") as f:
        f.write(theme_txt)


def main():
    if os.path.exists(OUT_DIR):
        shutil.rmtree(OUT_DIR)
    os.makedirs(OUT_DIR, exist_ok=True)

    metrics = {
        "hdr": make_pf2(FONT_ORBITRON_BOLD, 32, os.path.join(OUT_DIR, "orbitron-bold-32.pf2"), "Orbitron"),
        "item": make_pf2(FONT_OXANIUM_REG, 28, os.path.join(OUT_DIR, "oxanium-28.pf2"), "Oxanium"),
        "sel": make_pf2(FONT_OXANIUM_BOLD, 28, os.path.join(OUT_DIR, "oxanium-bold-28.pf2"), "Oxanium"),
        "cd": make_pf2(FONT_OXANIUM_REG, 24, os.path.join(OUT_DIR, "oxanium-24.pf2"), "Oxanium"),
        "hint": make_pf2(FONT_PROTO_REG, 19, os.path.join(OUT_DIR, "0xproto-19.pf2"), "0xProto"),
        "term": make_pf2(FONT_PROTO_REG, 20, os.path.join(OUT_DIR, "0xproto-20.pf2"), "0xProto"),
    }

    build_surface_assets(OUT_DIR)
    build_select_9slice(OUT_DIR)
    build_progress_and_scrollbar(OUT_DIR)
    write_theme_txt(OUT_DIR, metrics)

    for k, m in metrics.items():
        print(f"  [{k:4s}] {m['name']:24s} asce={m['asce']:2d} desc={m['desc']:2d} maxh={m['maxh']:2d}")
    print(f"Built GRUB2-source-verified theme in {OUT_DIR}")


if __name__ == "__main__":
    main()
