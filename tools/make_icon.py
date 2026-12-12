#!/usr/bin/env python3
"""Generate the RokidCast app icon (1024 master + macOS .icns)."""
import math
import os
import subprocess
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter

S = 2048  # supersampled canvas
K = S / 1024.0


def px(value):
    return int(round(value * K))


def rounded_mask():
    mask = Image.new("L", (S, S), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle([px(100), px(100), px(924), px(924)],
                           radius=px(200), fill=255)
    return mask


def background():
    top = (10, 16, 34)
    bottom = (5, 7, 16)
    img = Image.new("RGBA", (S, S))
    draw = ImageDraw.Draw(img)
    for y in range(0, S, 2):
        t = y / (S - 1)
        color = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
        draw.rectangle([0, y, S, y + 2], fill=color + (255,))

    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    for radius in range(px(560), 0, -px(16)):
        alpha = int(7 * (1 - radius / px(560)))
        gd.ellipse([S / 2 - radius, px(470) - radius, S / 2 + radius, px(470) + radius],
                   fill=(24, 92, 170, alpha))
    glow = glow.filter(ImageFilter.GaussianBlur(px(40)))
    img = Image.alpha_composite(img, glow)
    return img


def lens_gradient(box, top_color, bottom_color, radius):
    x0, y0, x1, y1 = box
    w, h = x1 - x0, y1 - y0
    grad = Image.new("RGBA", (w, h))
    gd = ImageDraw.Draw(grad)
    for y in range(h):
        t = y / max(1, h - 1)
        color = tuple(int(top_color[i] + (bottom_color[i] - top_color[i]) * t) for i in range(3))
        gd.line([(0, y), (w, y)], fill=color + (150,))
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, w - 1, h - 1], radius=radius, fill=255)
    grad.putalpha(ImageChops.multiply(grad.getchannel("A"), mask))
    return grad


def cube(draw, cx, cy, size, stroke, color):
    h = size / 2
    offset = size * 0.34
    front = [(cx - h, cy - h), (cx + h, cy - h), (cx + h, cy + h), (cx - h, cy + h)]
    back = [(x + offset, y - offset) for x, y in front]
    for square in (front, back):
        draw.line(square + [square[0]], fill=color, width=stroke, joint="curve")
    for i in range(4):
        draw.line([front[i], back[i]], fill=color, width=stroke)


def draw_icon():
    mask = rounded_mask()
    base = background()

    # Lens fills.
    left_box = (px(172), px(352), px(468), px(648))
    right_box = (px(556), px(352), px(852), px(648))
    radius = px(76)
    left_fill = lens_gradient(left_box, (40, 190, 230), (10, 30, 60), radius)
    right_fill = lens_gradient(right_box, (230, 90, 170), (30, 12, 40), radius)
    base.alpha_composite(left_fill, (left_box[0], left_box[1]))
    base.alpha_composite(right_fill, (right_box[0], right_box[1]))

    # Glow layer.
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.rounded_rectangle(left_box, radius=radius, outline=(110, 235, 255, 255), width=px(10))
    gd.rounded_rectangle(right_box, radius=radius, outline=(255, 150, 210, 255), width=px(10))
    cube(gd, px(314), px(500), px(150), px(8), (170, 245, 255, 255))
    cube(gd, px(710), px(500), px(150), px(8), (255, 205, 235, 255))
    gd.rounded_rectangle([px(458), px(446), px(566), px(494)], radius=px(22),
                         fill=(30, 80, 120, 255), outline=(120, 220, 250, 255), width=px(6))
    glow = glow.filter(ImageFilter.GaussianBlur(px(22)))
    base = ImageChops.add(base, glow)

    # Crisp layer.
    draw = ImageDraw.Draw(base)
    draw.rounded_rectangle(left_box, radius=radius, outline=(150, 240, 255, 255), width=px(7))
    draw.rounded_rectangle(right_box, radius=radius, outline=(255, 175, 220, 255), width=px(7))
    cube(draw, px(314), px(500), px(150), px(6), (235, 253, 255, 255))
    cube(draw, px(710), px(500), px(150), px(6), (255, 240, 250, 255))

    # Temples.
    draw.line([(px(172), px(390)), (px(128), px(430))], fill=(50, 100, 140, 255), width=px(14))
    draw.line([(px(852), px(390)), (px(896), px(430))], fill=(50, 100, 140, 255), width=px(14))

    # Bridge + sensor.
    draw.rounded_rectangle([px(458), px(446), px(566), px(494)], radius=px(22),
                           fill=(16, 44, 70, 255), outline=(140, 230, 255, 255), width=px(5))
    draw.ellipse([px(500), px(460), px(524), px(484)], fill=(120, 245, 255, 255))

    # Outer rim.
    draw.rounded_rectangle([px(100), px(100), px(924), px(924)], radius=px(200),
                           outline=(255, 255, 255, 46), width=px(3))

    out = base.resize((1024, 1024), Image.LANCZOS)
    # Apply rounded alpha at final size for clean edges.
    final_mask = Image.new("L", (1024, 1024), 0)
    ImageDraw.Draw(final_mask).rounded_rectangle([100, 100, 924, 924], radius=200, fill=255)
    out.putalpha(final_mask)
    return out


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    icon = draw_icon()
    docs = os.path.join(root, "docs")
    resources = os.path.join(root, "Resources")
    os.makedirs(docs, exist_ok=True)
    os.makedirs(resources, exist_ok=True)

    master = os.path.join(docs, "icon.png")
    icon.save(master)
    print("wrote", master)

    iconset = os.path.join(root, "AppIcon.iconset")
    os.makedirs(iconset, exist_ok=True)
    sizes = [16, 32, 128, 256, 512]
    for size in sizes:
        icon.resize((size, size), Image.LANCZOS).save(
            os.path.join(iconset, f"icon_{size}x{size}.png"))
        icon.resize((size * 2, size * 2), Image.LANCZOS).save(
            os.path.join(iconset, f"icon_{size}x{size}@2x.png"))
    icns = os.path.join(resources, "AppIcon.icns")
    subprocess.run(["iconutil", "-c", "icns", iconset, "-o", icns], check=True)
    print("wrote", icns)


if __name__ == "__main__":
    main()
