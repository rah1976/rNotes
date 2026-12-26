"""Generate rNotes' .ico: a charcoal tile holding a light-outlined note page.

The artwork is drawn 4x oversampled on a transparent canvas with a soft
vertical gradient on the tile, downsampled to a 1024 px master, and every
frame is resized from that master.

Frames below 256 px are written as 32bpp bitmaps (System.Drawing.Icon cannot
parse PNG frames), the 256 px frame stays PNG for Explorer.
"""

import os
import sys

from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ico_writer import write_ico  # noqa: E402

ACCENT = (224, 87, 26, 255)

SIZES = [16, 24, 32, 48, 64, 128, 256]
MASTER = 1024
SCALE = 4


def u(value):
    """Design units (1024 px artboard) to oversampled canvas pixels."""
    return value / MASTER * (MASTER * SCALE)


def gradient_rr(canvas, box, radius, top, bottom, outline, width):
    """Fill a rounded rectangle with a vertical gradient, then outline it."""
    left, top_y, right, bottom_y = (int(u(v)) for v in box)
    w, h = right - left, bottom_y - top_y
    grad = Image.new("RGBA", (w, h))
    gd = ImageDraw.Draw(grad)
    for y in range(h):
        f = y / max(1, h - 1)
        col = tuple(int(top[i] + (bottom[i] - top[i]) * f) for i in range(4))
        gd.line([(0, y), (w, y)], fill=col)
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, w - 1, h - 1], radius=u(radius), fill=255)
    canvas.paste(grad, (left, top_y), mask)
    ImageDraw.Draw(canvas).rounded_rectangle(
        [left, top_y, right, bottom_y], radius=u(radius), outline=outline, width=int(u(width)))


def draw_master() -> Image.Image:
    canvas = Image.new("RGBA", (MASTER * SCALE, MASTER * SCALE), (0, 0, 0, 0))
    d = ImageDraw.Draw(canvas)

    # dark rounded tile with a subtle top-to-bottom gradient
    gradient_rr(canvas, (48, 48, 976, 976), 190,
                (44, 43, 43, 255), (22, 21, 21, 255), (66, 64, 62, 255), 10)

    # the note page: dark fill, light outline
    d.rounded_rectangle([u(266), u(196), u(758), u(828)], radius=u(58),
                        fill=(53, 51, 49, 255), outline=(202, 198, 192, 255), width=int(u(38)))

    # orange heading bar
    d.rounded_rectangle([u(336), u(296), u(688), u(360)], radius=u(32), fill=ACCENT)

    # three text lines
    y = 434
    for w in (300, 236, 272):
        d.rounded_rectangle([u(336), u(y), u(336 + w), u(y + 42)], radius=u(21),
                            fill=(162, 158, 152, 255))
        y += 88

    return canvas.resize((MASTER, MASTER), Image.LANCZOS)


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
