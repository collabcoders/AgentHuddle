#!/usr/bin/env python3
"""Draw the DMG window's background (no text, one simple arrow). Runs on Linux (Pillow).

Finder draws a disk image's own item-label text in BLACK when its window is in light mode and
WHITE when in dark mode, and the background image itself never changes with that — so this picks
one flat, mid-light grey that keeps both readable, instead of a near-white or near-black tone that
would only work for one of them.

Run from the repo root:

    python3 Tools/installer/make_background.py

Writes `Tools/installer/background.png` (600x400, the DMG window's own size) and
`background@2x.png` (1200x800) from the same drawing, scaled.
"""
import os
from PIL import Image, ImageDraw

OUT_DIR = os.path.dirname(os.path.abspath(__file__))

WINDOW_W, WINDOW_H = 600, 400
SCALE = 4  # draw big, downsample for clean anti-aliased edges

BG = (140, 140, 144)  # mid-light grey: ~6:1 contrast for black Finder labels, ~3.4:1 for white
ARROW = (90, 90, 96)

# Matches the icon x-positions `dmg_settings.py` sets for the app (left) and /Applications
# (right) link, both at icon_size 128 — the arrow sits on the same centre line between them.
APP_X, LINK_X, ICON_Y = 150, 450, 190


def draw_arrow(draw, x0, x1, y, scale):
    shaft_w = 6 * scale
    head_len = 34 * scale
    head_w = 26 * scale
    x0, x1, y = x0 * scale, x1 * scale, y * scale
    shaft_end = x1 - head_len
    draw.rectangle([x0, y - shaft_w / 2, shaft_end, y + shaft_w / 2], fill=ARROW)
    draw.polygon(
        [(shaft_end, y - head_w / 2), (shaft_end, y + head_w / 2), (x1, y)],
        fill=ARROW,
    )


def render_master():
    big = Image.new("RGB", (WINDOW_W * SCALE, WINDOW_H * SCALE), BG)
    d = ImageDraw.Draw(big)
    # Arrow between the two icons' inner edges (icon_size 128 -> ~64px half-width each side).
    draw_arrow(d, APP_X + 70, LINK_X - 70, ICON_Y, SCALE)
    return big


def main():
    master = render_master()
    master.resize((WINDOW_W, WINDOW_H), Image.LANCZOS).save(os.path.join(OUT_DIR, "background.png"))
    master.resize((WINDOW_W * 2, WINDOW_H * 2), Image.LANCZOS).save(os.path.join(OUT_DIR, "background@2x.png"))
    print("wrote background.png + background@2x.png")


if __name__ == "__main__":
    main()
