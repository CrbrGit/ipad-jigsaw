#!/usr/bin/env python3
"""Draws the app icon from real piece outlines. Needs Pillow."""
import json
import pathlib

from PIL import Image, ImageChops, ImageDraw, ImageFilter

from check_vectors import cut

ROOT = pathlib.Path(__file__).resolve().parent.parent
SET = ROOT / "App" / "Assets.xcassets" / "AppIcon.appiconset"
S = 2048  # drawn at double size


def outline(points, scale, dx, dy):
    result = []
    for i in range(0, len(points) - 1, 3):
        a, b, c, d = points[i:i + 4]
        for n in range(24):
            t = n / 24
            u = 1 - t
            result.append(tuple((u**3 * a[k] + 3 * u * u * t * b[k] + 3 * u * t * t * c[k] + t**3 * d[k]) * scale + o
                                for k, o in ((0, dx), (1, dy))))
    return result


def gradient(top, bottom):
    strip = Image.new("RGB", (1, S))
    for y in range(S):
        strip.putpixel((0, y), tuple(round(a + (b - a) * y / S) for a, b in zip(top, bottom)))
    return strip.resize((S, S))


icon = gradient((38, 70, 110), (18, 32, 62))
pieces = cut(2, 2, 1.0, "classic", 4)
colors = [((255, 205, 92), (250, 165, 60)), ((255, 122, 104), (235, 80, 84)),
          ((92, 205, 170), (40, 160, 140)), ((120, 180, 255), (70, 125, 235))]
scale = 1.36
start = (S - 1000 * scale) / 2
for i in (0, 1, 2, 3):
    lift = (120, 120, -9) if i == 3 else (0, 0, 0)
    mask = Image.new("L", (S, S))
    ImageDraw.Draw(mask).polygon(outline(pieces[i], scale, start, start), fill=255)
    if i == 3:
        mask = mask.rotate(lift[2], resample=Image.Resampling.BICUBIC, center=(S * 0.67, S * 0.67), translate=lift[:2])
    shadow = ImageChops.offset(mask, 18, 34 if i < 3 else 60).filter(ImageFilter.GaussianBlur(24 if i < 3 else 44))
    icon.paste((6, 12, 28), mask=shadow.point(lambda v: v * 0.55))
    icon.paste(gradient(*colors[i]), mask=mask)
    light = ImageChops.subtract(mask, ImageChops.offset(mask, 10, 10)).filter(ImageFilter.GaussianBlur(3))
    dark = ImageChops.subtract(mask, ImageChops.offset(mask, -10, -10)).filter(ImageFilter.GaussianBlur(3))
    icon.paste((255, 255, 255), mask=light.point(lambda v: v * 0.55))
    icon.paste((0, 0, 0), mask=dark.point(lambda v: v * 0.28))

SET.mkdir(parents=True, exist_ok=True)
icon.resize((1024, 1024), Image.Resampling.LANCZOS).save(SET / "icon.png")
info = {"info": {"author": "xcode", "version": 1}}
(SET / "Contents.json").write_text(json.dumps(
    {"images": [{"filename": "icon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}], **info}, indent=2) + "\n")
(SET.parent / "Contents.json").write_text(json.dumps(info, indent=2) + "\n")
