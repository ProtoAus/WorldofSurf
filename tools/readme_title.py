#!/usr/bin/env python3
"""README title: the WOS-Launcher hero (Quakers-Launcher src/ftesurf_ui.rs LOGO) as a PNG.

Cells are drawn as geometry, like a terminal's box drawing, so the block rows tile without the
gaps a font's line height leaves.  usage: python3 tools/readme_title.py .github/title.png
"""
import os
import sys
from PIL import Image, ImageDraw, ImageFont

FONTS = ('/usr/share/fonts/TTF/DejaVuSansMono-Bold.ttf',
         '/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf',
         '/usr/share/fonts/dejavu-sans-mono-fonts/DejaVuSansMono-Bold.ttf')

LOGO = [
    "███████╗██╗   ██╗██████╗ ███████╗",
    "██╔════╝██║   ██║██╔══██╗██╔════╝",
    "███████╗██║   ██║██████╔╝█████╗  ",
    "╚════██║██║   ██║██╔══██╗██╔══╝  ",
    "███████║╚██████╔╝██║  ██║██║     ",
    "╚══════╝ ╚═════╝ ╚═╝  ╚═╝╚═╝     ",
]
BLACK, CYAN, PURPLE, WHITE = (0, 0, 0), (77, 235, 239), (174, 123, 255), (228, 239, 255)

SS = 4                      # supersampling
CW, CH = 24 * SS, 48 * SS   # cell (terminal 1:2)
T, G = 3 * SS, 4 * SS       # double-line stroke and gap
W, H = 1200 * SS, 488 * SS
PAD_TOP = 64 * SS
TEXT = "W O R L D   O F"


def cell(d, x, y, ch, col):
    cx, cy = x + CW // 2, y + CH // 2
    xa, xb = cx - G // 2 - T, cx + G // 2          # left/right vertical strokes (left edge)
    ya, yb = cy - G // 2 - T, cy + G // 2          # top/bottom horizontal strokes (top edge)
    r = lambda x0, y0, x1, y1: d.rectangle([x0, y0, x1 - 1, y1 - 1], fill=col)
    if ch == '█':
        r(x, y, x + CW, y + CH)
    elif ch == '═':
        r(x, ya, x + CW, ya + T); r(x, yb, x + CW, yb + T)
    elif ch == '║':
        r(xa, y, xa + T, y + CH); r(xb, y, xb + T, y + CH)
    elif ch == '╗':
        r(x, ya, xb + T, ya + T); r(xb, ya, xb + T, y + CH)
        r(x, yb, xa + T, yb + T); r(xa, yb, xa + T, y + CH)
    elif ch == '╔':
        r(xa, ya, x + CW, ya + T); r(xa, ya, xa + T, y + CH)
        r(xb, yb, x + CW, yb + T); r(xb, yb, xb + T, y + CH)
    elif ch == '╚':
        r(xa, y, xa + T, yb + T); r(xa, yb, x + CW, yb + T)
        r(xb, y, xb + T, ya + T); r(xb, ya, x + CW, ya + T)
    elif ch == '╝':
        r(xb, y, xb + T, yb + T); r(x, yb, xb + T, yb + T)
        r(xa, y, xa + T, ya + T); r(x, ya, xa + T, ya + T)
    elif ch != ' ':
        raise ValueError(ch)


def main(out):
    img = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    mask = Image.new('L', (W, H), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, W - 1, H - 1], radius=28 * SS, fill=255)
    img.paste(Image.new('RGBA', (W, H), BLACK + (255,)), (0, 0), mask)
    d = ImageDraw.Draw(img)

    font = ImageFont.truetype(next(f for f in FONTS if os.path.isfile(f)), int(CW / 0.602))
    tw = len(TEXT) * CW
    d.text(((W - tw) // 2, PAD_TOP), TEXT, font=font, fill=WHITE)

    cols = len(LOGO[0])
    x0, y0 = (W - cols * CW) // 2, PAD_TOP + 2 * CH
    for row, line in enumerate(LOGO):
        assert len(line) == cols
        for col, ch in enumerate(line):
            cell(d, x0 + col * CW, y0 + row * CH, ch, CYAN if row < 3 else PURPLE)
    img.resize((W // SS, H // SS), Image.LANCZOS).save(out, optimize=True)


if __name__ == '__main__':
    main(sys.argv[1])
