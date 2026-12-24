#!/usr/bin/env python3
"""Draw Melodia's app icon and write every size Android and iOS need.

The icon is a slice of the keyboard the app is built around: three ivory
keys, two ebony ones, and the strip of red felt where they meet the case, on
the app's violet.

    python3 tool/gen_icons.py

Needs Pillow. Android gets an adaptive icon (foreground, background and a
monochrome layer for themed icons) plus legacy PNGs; iOS gets the files
already listed in AppIcon.appiconset, replaced in place.
"""
import os
import re

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "android", "app", "src", "main", "res")
IOS = os.path.join(ROOT, "ios", "Runner", "Assets.xcassets", "AppIcon.appiconset")

IVORY = (244, 239, 229, 255)
IVORY_SHADE = (217, 210, 196, 255)
EBONY = (23, 23, 28, 255)
FELT = (255, 101, 132, 255)  # the app's coral
GAP = (92, 86, 150, 255)
TOP = (126, 118, 255, 255)  # violet, lighter at the top
BOTTOM = (72, 64, 208, 255)
SS = 8  # supersampling


def keyboard(size, mono=False):
    """The keys on a transparent square of `size` px, laid out on a 108-unit
    adaptive-icon canvas so everything stays inside the 66-unit safe zone."""
    s = size * SS
    u = s / 108.0
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    def box(x0, y0, x1, y1):
        return [round(x0 * u), round(y0 * u), round(x1 * u), round(y1 * u)]

    left, right, top, bottom = 28.0, 80.0, 31.0, 79.0
    felt_bottom = top + 6.0
    key_w = (right - left - 2.0) / 3.0
    white = (255, 255, 255, 255)

    if not mono:
        # A soft shadow so the keys sit on the background.
        shadow = Image.new("RGBA", (s, s), (0, 0, 0, 0))
        ImageDraw.Draw(shadow).rounded_rectangle(
            box(left, top + 3, right, bottom + 3), radius=round(5 * u), fill=(20, 16, 70, 90))
        img.alpha_composite(shadow)

    # White keys.
    for i in range(3):
        x0 = left + i * (key_w + 1.0)
        d.rounded_rectangle(box(x0, top + 2, x0 + key_w, bottom), radius=round(4.2 * u),
                            fill=white if mono else IVORY)
        if not mono:
            d.rounded_rectangle(box(x0, bottom - 5, x0 + key_w, bottom), radius=round(4.2 * u),
                                fill=IVORY_SHADE)
            d.rectangle(box(x0, bottom - 5, x0 + key_w, bottom - 3.4), fill=IVORY)
    # Felt strip across the top.
    d.rounded_rectangle(box(left, top, right, felt_bottom), radius=round(2.4 * u),
                        fill=white if mono else FELT)
    if not mono:
        d.rectangle(box(left, felt_bottom - 2.4, right, felt_bottom), fill=FELT)
    # Black keys, over the joins. In the monochrome layer they are cut out.
    for i in (1, 2):
        cx = left + i * (key_w + 1.0) - 0.5
        rect = box(cx - 5.4, felt_bottom, cx + 5.4, felt_bottom + 27)
        if mono:
            d.rounded_rectangle(rect, radius=round(2.6 * u), fill=(0, 0, 0, 0))
        else:
            d.rounded_rectangle(rect, radius=round(2.6 * u), fill=EBONY)
            d.rounded_rectangle(
                box(cx - 3.6, felt_bottom, cx + 3.6, felt_bottom + 22), radius=round(1.6 * u),
                fill=(44, 44, 54, 255))
    return img.resize((size, size), Image.LANCZOS)


def background(size):
    img = Image.new("RGBA", (size, size))
    px = img.load()
    for y in range(size):
        t = y / max(1, size - 1)
        row = tuple(round(TOP[c] + (BOTTOM[c] - TOP[c]) * t) for c in range(4))
        for x in range(size):
            px[x, y] = row
    return img


def composed(size, shape):
    """The finished icon as one image. Android shows the middle 72 of the
    108-unit canvas, so the layers are drawn larger and cropped to that."""
    canvas = round(size * 108 / 72)
    full = background(canvas)
    full.alpha_composite(keyboard(canvas))
    off = (canvas - size) // 2
    icon = full.crop((off, off, off + size, off + size))
    if shape == "square":
        return icon.convert("RGB")
    mask = Image.new("L", (size * 4, size * 4), 0)
    md = ImageDraw.Draw(mask)
    if shape == "circle":
        md.ellipse([0, 0, size * 4 - 1, size * 4 - 1], fill=255)
    else:
        md.rounded_rectangle([0, 0, size * 4 - 1, size * 4 - 1], radius=size * 4 * 0.22, fill=255)
    icon.putalpha(mask.resize((size, size), Image.LANCZOS))
    return icon


def main():
    densities = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
    for name, scale in densities.items():
        folder = os.path.join(RES, f"mipmap-{name}")
        os.makedirs(folder, exist_ok=True)
        layer = round(108 * scale)
        keyboard(layer).save(os.path.join(folder, "ic_launcher_foreground.png"))
        keyboard(layer, mono=True).save(os.path.join(folder, "ic_launcher_monochrome.png"))
        legacy = round(48 * scale)
        composed(legacy, "rounded").save(os.path.join(folder, "ic_launcher.png"))
        composed(legacy, "circle").save(os.path.join(folder, "ic_launcher_round.png"))
        # For the launch screen. A name of its own with no adaptive (anydpi)
        # variant: from Android 8 the launcher icon names resolve to XML,
        # which the launch screen's <bitmap> cannot draw.
        composed(round(96 * scale), "circle").save(os.path.join(folder, "launch_icon.png"))
    print("android: 5 densities written")

    count = 0
    for file in sorted(os.listdir(IOS)):
        m = re.match(r"Icon-App-([\d.]+)x[\d.]+@(\d)x\.png$", file)
        if not m:
            continue
        px = round(float(m.group(1)) * int(m.group(2)))
        # iOS icons are full-bleed squares with no transparency; the system
        # rounds the corners.
        composed(px, "square").save(os.path.join(IOS, file))
        count += 1
    print(f"ios: {count} files replaced in place")


if __name__ == "__main__":
    main()
