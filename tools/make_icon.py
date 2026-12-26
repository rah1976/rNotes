"""Generate rNotes' .ico: a light note page with an orange heading bar.

Frames below 256 px are written as 32bpp bitmaps (System.Drawing.Icon cannot
parse PNG frames), the 256 px frame stays PNG for Explorer.
"""

import os
import sys

from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ico_writer import write_ico  # noqa: E402

PAPER = (244, 242, 238, 255)
EDGE = (214, 209, 199, 255)
FOLD = (206, 200, 189, 255)
ACCENT = (224, 87, 26, 255)
INK = (154, 148, 136, 255)

SIZES = [16, 24, 32, 48, 64, 128, 256]
MASTER = 1024


def draw_master() -> Image.Image:
    img = Image.new("RGBA", (MASTER, MASTER), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    margin = MASTER * 0.11
    left = margin
    top = margin * 0.85
    right = MASTER - margin
    bottom = MASTER - margin * 0.85
    radius = MASTER * 0.075

    d.rounded_rectangle([left, top, right, bottom], radius=radius, fill=PAPER, outline=EDGE, width=int(MASTER * 0.008))

    # folded corner
    fold = MASTER * 0.20
    d.polygon([(right - fold, top), (right, top + fold), (right - fold, top + fold)], fill=FOLD)
    d.line([(right - fold, top), (right - fold, top + fold), (right, top + fold)], fill=EDGE, width=int(MASTER * 0.008))

    # orange heading bar
    bx = left + MASTER * 0.115
    by = top + MASTER * 0.13
    bw = (right - left) * 0.62
    bh = MASTER * 0.055
    d.rounded_rectangle([bx, by, bx + bw, by + bh], radius=bh / 2, fill=ACCENT)

    # text bars
    line_h = MASTER * 0.036
    gap = MASTER * 0.062
    y = by + bh + MASTER * 0.075
    widths = [0.62, 0.50, 0.56, 0.34]
    for w in widths:
        d.rounded_rectangle(
            [bx, y, bx + (right - left) * w, y + line_h],
            radius=line_h / 2, fill=INK)
        y += gap

    return img


def main() -> None:
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "App.ico")
    out = os.path.normpath(out)
    os.makedirs(os.path.dirname(out), exist_ok=True)

    master = draw_master()
    frames = [master.resize((s, s), Image.LANCZOS) for s in SIZES]
    write_ico(frames, out)
    print("wrote", out, "sizes", SIZES)


if __name__ == "__main__":
    main()
