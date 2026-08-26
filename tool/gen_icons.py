#!/usr/bin/env python3
"""Generate the Field Console app icon for every platform from one drawing.

An amber terminal window on the shared Field Notes dark chrome, with a green
prompt and an amber block cursor inside it. Renders at 1024 then downscales,
so the small sizes stay crisp.

Run from the repo root:  python3 tool/gen_icons.py
"""
from PIL import Image, ImageDraw
import os

BG = (11, 19, 32, 255)        # 0B1320
EDGE = (35, 54, 76, 255)      # 23364C
AMBER = (245, 158, 11, 255)   # F59E0B
GREEN = (52, 211, 153, 255)   # 34D399

S = 1024


def draw_icon(size=S):
    img = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    k = size / S

    # rounded dark plate
    d.rounded_rectangle([0, 0, size - 1, size - 1], radius=180 * k, fill=BG,
                        outline=EDGE, width=max(1, int(10 * k)))

    # amber terminal window frame
    frame = [176 * k, 232 * k, 848 * k, 792 * k]
    d.rounded_rectangle(frame, radius=64 * k, outline=AMBER,
                        width=max(2, int(44 * k)))
    # title bar separator — reads as a window rather than a plain box
    d.line([(176 * k, 356 * k), (848 * k, 356 * k)], fill=AMBER,
           width=max(2, int(36 * k)))

    # green prompt chevron
    lw = max(2, int(52 * k))
    d.line([(300 * k, 480 * k), (410 * k, 570 * k), (300 * k, 660 * k)],
           fill=GREEN, width=lw, joint='curve')

    # amber block cursor on the same baseline
    d.rounded_rectangle([470 * k, 612 * k, 700 * k, 664 * k], radius=12 * k,
                        fill=AMBER)
    return img


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    master = draw_icon()

    # macOS asset catalog
    macdir = os.path.join(root, 'macos/Runner/Assets.xcassets/AppIcon.appiconset')
    for px in (16, 32, 64, 128, 256, 512, 1024):
        master.resize((px, px), Image.LANCZOS).save(
            os.path.join(macdir, f'app_icon_{px}.png'))

    # Windows .ico
    ico = os.path.join(root, 'windows/runner/resources/app_icon.ico')
    master.save(ico, sizes=[(16, 16), (24, 24), (32, 32), (48, 48),
                            (64, 64), (128, 128), (256, 256)])

    # Linux hicolor set for the .deb / tarball packaging
    lindir = os.path.join(root, 'linux/packaging/icons')
    os.makedirs(lindir, exist_ok=True)
    for px in (16, 24, 32, 48, 64, 128, 256, 512):
        master.resize((px, px), Image.LANCZOS).save(
            os.path.join(lindir, f'{px}.png'))

    # one big PNG for the sites / release page
    master.save(os.path.join(root, 'tool/icon-1024.png'))
    print('icons written')


if __name__ == '__main__':
    main()
