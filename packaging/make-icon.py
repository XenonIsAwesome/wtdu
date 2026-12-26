#!/usr/bin/env python3
"""Draws the wtdu-gui icon (nested squares in the accent red) and writes the PNG, ICO and ICNS
files next to this script. Needs Pillow. The results are committed; run this only to change them."""
import pathlib

from PIL import Image, ImageDraw

SIZE = 1024
here = pathlib.Path(__file__).resolve().parent

image = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
draw = ImageDraw.Draw(image)


def square(x, y, w, h, fill, radius=28):
    draw.rounded_rectangle([x, y, x + w - 1, y + h - 1], radius=radius, fill=fill)


square(32, 32, 960, 960, (21, 22, 26, 255), 180)
# One frame holding a large square, and beside it ever smaller ones, as a treemap lays them out.
square(128, 128, 768, 768, (220, 31, 58, 255), 72)
square(184, 184, 416, 656, (245, 245, 247, 255))
square(640, 184, 200, 368, (138, 30, 46, 255))
square(640, 592, 200, 248, (138, 30, 46, 255))
square(240, 240, 304, 320, (220, 31, 58, 255))
square(240, 600, 304, 184, (138, 30, 46, 255))

image.resize((256, 256), Image.LANCZOS).save(here / "wtdu-gui.png")
image.resize((256, 256), Image.LANCZOS).save(here / "wtdu-gui.ico", sizes=[(16, 16), (32, 32), (48, 48), (256, 256)])
image.save(here / "wtdu-gui.icns")
