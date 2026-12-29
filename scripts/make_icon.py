#!/usr/bin/env python3
"""Generates the Imageline app icon (AppIcon.icns + preview PNG) with Pillow.

The artwork is the same unbroken looping stroke used by the in-app brand
mark, drawn as a thick warm line on an ink rounded square.
"""
from __future__ import annotations

import math
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "Resources"
MASTER = 4096  # supersampled master, downscaled to 1024


def cubic(p0, p1, p2, p3, steps=96):
    pts = []
    for i in range(steps + 1):
        t = i / steps
        u = 1 - t
        x = u**3 * p0[0] + 3 * u * u * t * p1[0] + 3 * u * t * t * p2[0] + t**3 * p3[0]
        y = u**3 * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t**3 * p3[1]
        pts.append((x, y))
    return pts


def mark_points(rect):
    """Same 32x32 mark as singleLineMarkPath(in:) in Theme.swift."""
    rx, ry, rw, rh = rect

    def p(x, y):
        return (rx + x / 32.0 * rw, ry + y / 32.0 * rh)

    curves = [
        ((5.0, 17.5), (4.2, 10.2), (8.6, 5.4), (14.5, 6.5)),
        ((14.5, 6.5), (21.8, 7.6), (26.4, 9.6), (25.6, 13.2)),
        ((25.6, 13.2), (24.8, 18.4), (21.8, 26.6), (14.4, 25.8)),
        ((14.4, 25.8), (8.2, 25.1), (5.6, 19.4), (8.0, 14.4)),
        ((8.0, 14.4), (10.8, 8.2), (18.2, 11.0), (23.0, 20.4)),
        ((23.0, 20.4), (25.6, 23.6), (22.4, 27.4), (18.4, 26.6)),
    ]
    points = []
    for a, b, c, d in curves:
        seg = cubic(p(*a), p(*b), p(*c), p(*d))
        if points:
            seg = seg[1:]
        points.extend(seg)
    return points


def rounded_mask(size, inset, radius):
    mask = Image.new("L", (size, size), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle((inset, inset, size - inset, size - inset), radius=radius, fill=255)
    return mask


def render_icon() -> Image.Image:
    s = MASTER
    # Background gradient: deep ink with a warm lift towards the top-left.
    top = (42, 38, 34)
    bottom = (20, 18, 16)
    bg = Image.new("RGB", (s, s), bottom)
    bg_draw = ImageDraw.Draw(bg)
    for y in range(s):
        t = y / (s - 1)
        # ease-out curve for a subtle studio light feel
        t = t ** 0.85
        c = tuple(round(top[i] * (1 - t) + bottom[i] * t) for i in range(3))
        bg_draw.line((0, y, s, y), fill=c)

    # Soft terracotta glow in the lower-right corner.
    glow = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse((s * 0.52, s * 0.50, s * 1.12, s * 1.10), fill=(208, 81, 47, 92))
    glow = glow.filter(ImageFilter.GaussianBlur(s * 0.085))
    bg = Image.alpha_composite(bg.convert("RGBA"), glow)

    # Rounded square mask (macOS style inset with generous corner radius).
    inset = round(s * 0.058)
    radius = round(s * 0.215)
    mask = rounded_mask(s, inset, radius)

    # Thin warm inner stroke.
    border = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    bd = ImageDraw.Draw(border)
    bd.rounded_rectangle(
        (inset, inset, s - inset, s - inset),
        radius=radius,
        outline=(255, 238, 218, 34),
        width=round(s * 0.006),
    )
    bg = Image.alpha_composite(bg, border)

    # Continuous line mark, scaled up and centred.
    mark_size = s * 0.61
    rect = ((s - mark_size) / 2, (s - mark_size) / 2 - s * 0.005, mark_size, mark_size)
    pts = mark_points(rect)
    line_layer = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    ld = ImageDraw.Draw(line_layer)
    stroke = round(s * 0.044)
    peach = (242, 163, 126, 255)
    ld.line(pts, fill=peach, width=stroke, joint="curve")
    r = stroke / 2
    for x, y in (pts[0], pts[-1]):
        ld.ellipse((x - r, y - r, x + r, y + r), fill=peach)
    # Round every join generously as well, avoiding tiny miter corners.
    for x, y in pts:
        rr = stroke * 0.50
        ld.ellipse((x - rr, y - rr, x + rr, y + rr), fill=peach)
    # Redraw the line over the join dots to keep the stroke clean.
    ld.line(pts, fill=peach, width=stroke, joint="curve")
    bg = Image.alpha_composite(bg, line_layer)

    # Terracotta accent dot and an outlined satellite ring, echoing the hero.
    accents = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    ad = ImageDraw.Draw(accents)
    dot_r = s * 0.028
    cx, cy = s * 0.745, s * 0.745
    ad.ellipse((cx - dot_r, cy - dot_r, cx + dot_r, cy + dot_r), fill=(208, 81, 47, 255))
    ring_r = s * 0.032
    rx, ry = s * 0.255, s * 0.25
    ring_w = s * 0.012
    ad.ellipse((rx - ring_r, ry - ring_r, rx + ring_r, ry + ring_r), outline=(242, 163, 126, 220), width=round(ring_w))
    bg = Image.alpha_composite(bg, accents)

    # Apply rounded-square transparency and a soft drop shadow.
    result = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    shadow = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    shadow_mask = rounded_mask(s, inset, radius)
    solid = Image.new("RGBA", (s, s), (0, 0, 0, 120))
    shadow.paste(solid, (0, round(s * 0.018)), shadow_mask)
    shadow = shadow.filter(ImageFilter.GaussianBlur(s * 0.028))
    result = Image.alpha_composite(result, shadow)
    rounded_bg = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    rounded_bg.paste(bg, (0, 0), mask)
    result = Image.alpha_composite(result, rounded_bg)
    return result


def main():
    RESOURCES.mkdir(parents=True, exist_ok=True)
    master = render_icon()
    icon_1024 = master.resize((1024, 1024), Image.Resampling.LANCZOS)
    preview = RESOURCES / "AppIcon-1024.png"
    icon_1024.save(preview)

    with tempfile.TemporaryDirectory() as tmp:
        iconset = Path(tmp) / "AppIcon.iconset"
        iconset.mkdir()
        sizes = [
            ("icon_16x16.png", 16),
            ("icon_16x16@2x.png", 32),
            ("icon_32x32.png", 32),
            ("icon_32x32@2x.png", 64),
            ("icon_128x128.png", 128),
            ("icon_128x128@2x.png", 256),
            ("icon_256x256.png", 256),
            ("icon_256x256@2x.png", 512),
            ("icon_512x512.png", 512),
            ("icon_512x512@2x.png", 1024),
        ]
        for name, size in sizes:
            master.resize((size, size), Image.Resampling.LANCZOS).save(iconset / name)
        out = RESOURCES / "AppIcon.icns"
        subprocess.run(["iconutil", "-c", "icns", str(iconset), "-o", str(out)], check=True)
    print(f"Ícone criado: {RESOURCES / 'AppIcon.icns'}")
    print(f"Pré-visualização: {preview}")


if __name__ == "__main__":
    main()
