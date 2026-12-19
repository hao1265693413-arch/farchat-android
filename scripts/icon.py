#!/usr/bin/env python3
"""Generate Android launcher icons (mipmaps) for FarChat / 远聊."""
import os
import sys

from PIL import Image, ImageDraw

TOP = (124, 77, 255)
BOTTOM = (70, 32, 210)


def render(size):
    img = Image.new("RGB", (size, size), TOP)
    d = ImageDraw.Draw(img)
    for y in range(size):
        t = y / max(1, size - 1)
        c = tuple(int(TOP[i] * (1 - t) + BOTTOM[i] * t) for i in range(3))
        d.line([(0, y), (size, y)], fill=c)

    left = int(size * 0.16)
    right = int(size * 0.72)
    top = int(size * 0.16)
    bottom = int(size * 0.58)
    d.rounded_rectangle([left, top, right, bottom], radius=int(size * 0.13), fill=(255, 255, 255))

    tx = int(size * 0.27)
    d.polygon([(tx, bottom - 2), (tx, int(size * 0.70)), (tx + int(size * 0.13), bottom - 2)],
              fill=(255, 255, 255))

    r = int(size * 0.036)
    cy = (top + bottom) // 2
    for cx in (int(size * 0.31), int(size * 0.44), int(size * 0.57)):
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=TOP)

    gr = int(size * 0.20)
    gx, gy = int(size * 0.66), int(size * 0.72)
    d.ellipse([gx - gr, gy - gr, gx + gr, gy + gr], fill=(255, 255, 255))
    w = max(1, int(size * 0.014))
    d.ellipse([gx - gr // 2, gy - gr, gx + gr // 2, gy + gr], outline=TOP, width=w)
    d.ellipse([gx - gr, gy - gr // 2, gx + gr, gy + gr // 2], outline=TOP, width=w)
    d.line([(gx - gr, gy), (gx + gr, gy)], fill=TOP, width=w)
    d.ellipse([gx - gr, gy - gr, gx + gr, gy + gr], outline=TOP, width=w)
    return img


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else "app/src/main/res"
    sizes = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    for folder, size in sizes.items():
        path = os.path.join(root, folder)
        os.makedirs(path, exist_ok=True)
        out = os.path.join(path, "ic_launcher.png")
        render(size).save(out)
        print("icon:", out, size)


if __name__ == "__main__":
    main()