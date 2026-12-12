#!/usr/bin/env python3
"""Regenerate the accounting app icons (run from app/).

- Android legacy + adaptive-foreground launcher icons (petrol teal tile
  with a white ledger-bars glyph).
- Windows app_icon.ico (256 px PNG inside the ICO).
Requires Pillow: pip install pillow
"""
from PIL import Image, ImageDraw
import os

TEAL = (15, 82, 87, 255)
WHITE = (255, 255, 255, 255)


def glyph(draw, s):
    """Three ledger bars + baseline, centered in a square of size s."""
    w = s
    cx, cy = w / 2, w / 2
    bw = w * 0.11
    gap = w * 0.07
    heights = [0.20, 0.34, 0.48]
    total = 3 * bw + 2 * gap
    x0 = cx - total / 2
    base = cy + w * 0.24
    for i, h in enumerate(heights):
        bh = w * h
        x = x0 + i * (bw + gap)
        draw.rounded_rectangle(
            [x, base - bh, x + bw, base], radius=bw * 0.25, fill=WHITE
        )
    draw.rounded_rectangle(
        [cx - total / 2, base + w * 0.03, cx + total / 2, base + w * 0.09],
        radius=w * 0.03,
        fill=WHITE,
    )


for name, size in [
    ("mdpi", 48),
    ("hdpi", 72),
    ("xhdpi", 96),
    ("xxhdpi", 144),
    ("xxxhdpi", 192),
]:
    # The mipmap-* dirs are empty in a fresh git checkout (git does not
    # track empty dirs and the PNGs are generated, not committed).
    os.makedirs(f"android/app/src/main/res/mipmap-{name}", exist_ok=True)
    im = Image.new("RGBA", (size, size), TEAL)
    glyph(ImageDraw.Draw(im), size)
    im.save(f"android/app/src/main/res/mipmap-{name}/ic_launcher.png")
    fg = Image.new("RGBA", (432, 432), (0, 0, 0, 0))
    d = ImageDraw.Draw(fg)
    d.rounded_rectangle([36, 36, 396, 396], radius=72, fill=TEAL)
    glyph(d, 432)
    fg.save(f"android/app/src/main/res/mipmap-{name}/ic_launcher_foreground.png")

im = Image.new("RGBA", (256, 256), TEAL)
glyph(ImageDraw.Draw(im), 256)
os.makedirs("windows/runner/resources", exist_ok=True)
im.save(
    "windows/runner/resources/app_icon.ico",
    format="ICO",
    sizes=[(256, 256), (128, 128), (64, 64), (48, 48), (32, 32), (16, 16)],
)
print("icons written")
