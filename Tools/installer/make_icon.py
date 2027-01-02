#!/usr/bin/env python3
"""Draw the Agent Huddle app icon with Pillow (runs on Linux, no Xcode needed).

Same proportions as `RobotAvatar` in `Agent Huddle/UI/Components.swift` (body, two eyes, mouth,
two legs), drawn in `robotPalette[0]` blue, standing still (no jump offset), on a rounded-square
tile in `huddleBackground` dark grey with a subtle vertical gradient. Apple's macOS icon grid:
an 824x824 tile centred on a 1024 transparent canvas, corner radius about 185. Drawn at 4x and
downsampled for anti-aliased edges. No text, no badge.

Run from the repo root:

    python3 Tools/installer/make_icon.py

Writes every PNG the AppIcon.appiconset's Contents.json lists, all derived from one 1024x1024
master so every size agrees on the same drawing.
"""
import os
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_DIR = os.path.join(ROOT, "Agent Huddle", "Assets.xcassets", "AppIcon.appiconset")

SCALE = 4
CANVAS = 1024 * SCALE
TILE = 824 * SCALE
RADIUS = 185 * SCALE
OFFSET = (CANVAS - TILE) // 2

# Color.huddleBackground = Color(red: 0.14, green: 0.14, blue: 0.15)
BG_BASE = (36, 36, 38)
# Color.robotPalette[0] = Color(red: 0.36, green: 0.55, blue: 0.98)
ROBOT_BLUE = (92, 140, 250)
ROBOT_BLUE_DIM = (76, 116, 207)  # the gradient's 0.82-opacity-over-background bottom tone
FACE = (0, 0, 0, 191)  # Color.black.opacity(0.75) over the blue body -> ~0.75*255

# Sizes the Contents.json below lists (mac AppIcon: 16-512, 1x and 2x).
OUTPUTS = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]


def rounded_rect_mask(size_w, size_h, radius):
    mask = Image.new("L", (size_w, size_h), 0)
    d = ImageDraw.Draw(mask)
    d.rounded_rectangle([0, 0, size_w - 1, size_h - 1], radius=radius, fill=255)
    return mask


def vertical_gradient(width, height, top, bottom):
    grad = Image.new("RGB", (1, height))
    for y in range(height):
        t = y / max(1, height - 1)
        col = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
        grad.putpixel((0, y), col)
    return grad.resize((width, height))


def paste_rounded_rect(canvas, box, radius, fill):
    x0, y0, x1, y1 = box
    w, h = x1 - x0, y1 - y0
    patch = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    mask = rounded_rect_mask(w, h, radius)
    solid = Image.new("RGBA", (w, h), fill)
    patch.paste(solid, (0, 0), mask)
    canvas.alpha_composite(patch, (x0, y0))


def draw_robot(canvas, cx, cy, w, color):
    """w = RobotAvatar's `size` (the body's own height). Everything below mirrors its math."""
    body_w = w * 0.9
    body_h = w
    leg_h = w * 0.14
    total_h = body_h + leg_h  # VStack(spacing: 0) { body, legs }

    top = cy - total_h / 2
    body_box = (cx - body_w / 2, top, cx + body_w / 2, top + body_h)
    paste_rounded_rect(canvas, tuple(int(round(v)) for v in body_box), int(w * 0.2), color + (255,))

    # Face: eyes + mouth, a VStack centred inside the body's own bounds.
    eye_w, eye_h = w * 0.1, w * 0.16
    eye_gap = w * 0.24
    mouth_w, mouth_h = w * 0.26, max(1.5 * SCALE, w * 0.06)
    face_gap = w * 0.12
    face_h = eye_h + face_gap + mouth_h
    face_top = cy - total_h / 2 + (body_h - face_h) / 2

    eyes_total_w = eye_w * 2 + eye_gap
    eyes_left = cx - eyes_total_w / 2
    for i in range(2):
        ex0 = eyes_left + i * (eye_w + eye_gap)
        box = (ex0, face_top, ex0 + eye_w, face_top + eye_h)
        paste_rounded_rect(canvas, tuple(int(round(v)) for v in box), int(w * 0.03), FACE)

    mouth_top = face_top + eye_h + face_gap
    mbox = (cx - mouth_w / 2, mouth_top, cx + mouth_w / 2, mouth_top + mouth_h)
    paste_rounded_rect(canvas, tuple(int(round(v)) for v in mbox), int(mouth_h / 2), FACE)

    # Legs: HStack(spacing: w*0.28), centred under the body (outer VStack is .center-aligned).
    leg_w = w * 0.1
    leg_gap = w * 0.28
    legs_total_w = leg_w * 2 + leg_gap
    legs_left = cx - legs_total_w / 2
    legs_top = top + body_h
    leg_color = tuple(int(c * 0.85 + 0 * 0.15) for c in color)  # color.opacity(0.85) over black
    for i in range(2):
        lx0 = legs_left + i * (leg_w + leg_gap)
        box = (lx0, legs_top, lx0 + leg_w, legs_top + leg_h)
        paste_rounded_rect(canvas, tuple(int(round(v)) for v in box), int(leg_w * 0.18), leg_color + (255,))


def render_master():
    canvas = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))

    top = tuple(min(255, c + 8) for c in BG_BASE)
    bottom = tuple(max(0, c - 8) for c in BG_BASE)
    grad = vertical_gradient(TILE, TILE, top, bottom).convert("RGBA")
    mask = rounded_rect_mask(TILE, TILE, RADIUS)
    tile = Image.new("RGBA", (TILE, TILE), (0, 0, 0, 0))
    tile.paste(grad, (0, 0), mask)
    canvas.alpha_composite(tile, (OFFSET, OFFSET))

    robot_w = CANVAS * 0.46  # body height, tuned so body+legs fill the tile without crowding it
    draw_robot(canvas, CANVAS / 2, CANVAS / 2 + CANVAS * 0.01, robot_w, ROBOT_BLUE)

    master = canvas.resize((1024, 1024), Image.LANCZOS)
    return master


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    master = render_master()
    master_path = os.path.join(OUT_DIR, "_master_1024.png")
    master.save(master_path)
    for filename, size in OUTPUTS:
        img = master.resize((size, size), Image.LANCZOS) if size != 1024 else master
        img.save(os.path.join(OUT_DIR, filename))
        print("wrote", filename, size)
    os.remove(master_path)


if __name__ == "__main__":
    main()
