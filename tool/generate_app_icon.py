#!/usr/bin/env python3
"""Draws WinSnap's app icon -> Resources/AppIcon.icns.

Same family as the other apps: one solid tint, one bold flat white glyph.
Glyph is a snap layout: a tall left tile and two stacked right tiles, the lower one tinted.
macOS doesn't mask icons, so the tile is drawn as a rounded square on the standard 824/1024 grid.

Run: python3 tool/generate_app_icon.py
"""

import pathlib
import subprocess
import tempfile

from PIL import Image, ImageDraw

SS = 4
S = 1024
TINT = (242, 112, 58)
WHITE = (255, 255, 255, 255)
SOFT = (255, 255, 255, 140)


def rr(d, box, r, fill):
    d.rounded_rectangle([v * SS for v in box], radius=r * SS, fill=fill)


def render():
    img = Image.new("RGBA", (S * SS, S * SS), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    rr(d, (100, 100, 924, 924), 185, TINT + (255,))
    glyph = Image.new("RGBA", img.size, (0, 0, 0, 0))
    g = ImageDraw.Draw(glyph)
    x0, y0, x1, y1, gap = 262, 292, 762, 732, 36
    mid, ymid = (x0 + x1) // 2, (y0 + y1) // 2
    rr(g, (x0, y0, mid - gap // 2, y1), 44, WHITE)
    rr(g, (mid + gap // 2, y0, x1, ymid - gap // 2), 44, WHITE)
    rr(g, (mid + gap // 2, ymid + gap // 2, x1, y1), 44, SOFT)
    img.alpha_composite(glyph)
    return img.resize((S, S), Image.LANCZOS)


def main():
    root = pathlib.Path(__file__).resolve().parent.parent
    master = render()
    master.save(root / "Resources/AppIcon.png")
    with tempfile.TemporaryDirectory() as t:
        iconset = pathlib.Path(t) / "AppIcon.iconset"
        iconset.mkdir()
        for size in (16, 32, 128, 256, 512):
            master.resize((size, size), Image.LANCZOS).save(iconset / f"icon_{size}x{size}.png")
            master.resize((size * 2, size * 2), Image.LANCZOS).save(iconset / f"icon_{size}x{size}@2x.png")
        subprocess.run(["iconutil", "-c", "icns", str(iconset), "-o", str(root / "Resources/AppIcon.icns")], check=True)


if __name__ == "__main__":
    main()
