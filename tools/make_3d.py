#!/usr/bin/env python3
"""Render a half-SBS (left/right eye) 3D test clip for Rokid Max.

Each eye is rendered at 1920x1080, squeezed to 960x1080 and packed left|right,
so the glasses' SBS(1080) mode can split and stretch it back.

usage: make_3d.py <frames_dir> <still_png>
"""
import math
import os
import random
import sys

from PIL import Image, ImageDraw, ImageFont

W, H = 1920, 1080
EYE_W = W // 2
FPS = 30
SECONDS = 6.0
FRAMES = int(FPS * SECONDS)

FONT_DIR = "/System/Library/Fonts"


def load_font(size, bold=False, chinese=False):
    candidates = []
    if chinese:
        candidates = [("PingFang.ttc", 0), ("Hiragino Sans GB.ttc", 0)]
    candidates += [("HelveticaNeue.ttc", 1 if bold else 0), ("Helvetica.ttc", 1 if bold else 0)]
    for name, index in candidates:
        path = os.path.join(FONT_DIR, name)
        if os.path.exists(path):
            try:
                return ImageFont.truetype(path, size, index=index)
            except Exception:
                pass
    return ImageFont.load_default()


F_BIG = load_font(112, True)
F_MID = load_font(38, True)
F_SMALL = load_font(26)
F_TINY = load_font(20)
F_CN = load_font(34, chinese=True)

random.seed(7)
STARS = [(random.uniform(0, W), random.uniform(0, H * 0.7),
          random.uniform(1.2, 3.2), random.uniform(0, 6.28)) for _ in range(90)]


def make_background():
    bg = Image.new("RGB", (W, H))
    draw = ImageDraw.Draw(bg)
    for y in range(0, H, 4):
        t = y / H
        draw.rectangle([0, y, W, y + 4],
                       fill=(int(6 + 16 * t), int(8 + 20 * t), int(18 + 44 * t)))
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    for r in range(760, 0, -40):
        alpha = int(4 * (1 - r / 760))
        gd.ellipse([W / 2 - r * 1.5, H / 2 - r, W / 2 + r * 1.5, H / 2 + r],
                   fill=(50, 90, 255, alpha))
    return Image.alpha_composite(bg.convert("RGBA"), glow).convert("RGB")


BG = make_background()


def draw_floor(draw, shift):
    vx, vy = W / 2 + shift, H * 0.66
    for i in range(-9, 10):
        x_bottom = W / 2 + i * (W / 9)
        draw.line([(vx, vy), (x_bottom, H)], fill=(28, 38, 68), width=2)
    for k in range(1, 12):
        t = k / 12
        y = vy + (H - vy) * (t * t)
        draw.line([(0, y), (W, y)], fill=(24, 32, 58), width=2)


def draw_sphere(draw, cx, cy, r, color, shift):
    cx += shift
    steps = 24
    for i in range(steps, 0, -1):
        k = i / steps
        shade = 0.22 + 0.78 * (1 - k) ** 1.4
        c = tuple(min(255, int(v * shade)) for v in color)
        rr = r * k
        draw.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], fill=c)
    draw.ellipse([cx - r * 0.52, cy - r * 0.58, cx - r * 0.16, cy - r * 0.28],
                 fill=(255, 255, 255))


def draw_cube(draw, cx, cy, size, angle, shift):
    s = size / 2
    corners = [(-1, -1, -1), (1, -1, -1), (1, 1, -1), (-1, 1, -1),
               (-1, -1, 1), (1, -1, 1), (1, 1, 1), (-1, 1, 1)]
    edges = [(0, 1), (1, 2), (2, 3), (3, 0), (4, 5), (5, 6), (6, 7), (7, 4),
             (0, 4), (1, 5), (2, 6), (3, 7)]
    projected = []
    for x, y, z in corners:
        x, y, z = x * s, y * s, z * s
        ca, sa = math.cos(angle), math.sin(angle)
        x, z = x * ca - z * sa, x * sa + z * ca
        cb, sb = math.cos(angle * 0.6), math.sin(angle * 0.6)
        y, z = y * cb - z * sb, y * sb + z * cb
        f = 1.0 / (1.0 + z / 1800)
        projected.append((cx + x * f + shift, cy + y * f))
    for a, b in edges:
        draw.line([projected[a], projected[b]], fill=(90, 220, 255), width=3)


def render_eye(t, eye):
    """eye = +1 for left, -1 for right. Positive disparity means in front."""
    img = BG.copy()
    draw = ImageDraw.Draw(img)
    draw_floor(draw, eye * 4)

    for sx, sy, sr, phase in STARS:
        value = int(70 + 90 * (0.5 + 0.5 * math.sin(t * 2.0 + phase)))
        draw.ellipse([sx - sr, sy - sr, sx + sr, sy + sr],
                     fill=(value, value, min(255, value + 45)))

    # Depth ruler: squares with increasing crossed disparity float towards you.
    base_y = H * 0.80
    for index, disparity in enumerate(range(-20, 41, 10)):
        x = 380 + index * 165
        shift = eye * disparity / 2
        size = 34
        draw.rectangle([x - size + shift, base_y - size, x + size + shift, base_y + size],
                       outline=(210, 220, 255), width=3)
        draw.text((x + shift, base_y + 52), f"{disparity:+d}", font=F_TINY,
                  fill=(150, 160, 200), anchor="mm")

    # Far sphere (behind the screen)
    draw_sphere(draw, W / 2, H * 0.43, 128, (120, 90, 255), eye * -16 / 2)
    # Rotating cube
    draw_cube(draw, W / 2, H * 0.55, 250, t * 0.9, eye * 18 / 2)
    # Title at small positive disparity
    draw.text((W / 2 + eye * 6, H * 0.17), "ROKIDCAST 3D", font=F_BIG,
              fill=(255, 255, 255), anchor="mm")
    # Near sphere crossing the screen
    near_x = W / 2 + 560 * math.sin(t * 1.15)
    draw_sphere(draw, near_x, H * 0.58, 96, (255, 150, 40), eye * 40 / 2)
    # Mid sphere
    mid_x = W / 2 - 500 * math.sin(t * 1.15 + 1.0)
    draw_sphere(draw, mid_x, H * 0.63, 72, (40, 220, 255), eye * 24 / 2)

    # Zero-parallax alignment cross
    cx, cy = W / 2, H * 0.50
    draw.line([cx - 34, cy, cx + 34, cy], fill=(255, 90, 90), width=3)
    draw.line([cx, cy - 34, cx, cy + 34], fill=(255, 90, 90), width=3)
    return img


def compose(t):
    left = render_eye(t, +1).resize((EYE_W, H), Image.BILINEAR)
    right = render_eye(t, -1).resize((EYE_W, H), Image.BILINEAR)
    frame = Image.new("RGB", (W, H))
    frame.paste(left, (0, 0))
    frame.paste(right, (EYE_W, 0))

    draw = ImageDraw.Draw(frame)
    draw.text((28, 22), "L", font=F_MID, fill=(255, 90, 90))
    draw.text((W - 28, 22), "R", font=F_MID, fill=(90, 150, 255), anchor="ra")

    caption = "HALF-SBS 1920x1080 · 左右眼 3D"
    for center in (EYE_W // 2, EYE_W + EYE_W // 2):
        draw.text((center, H - 64), caption, font=F_CN, fill=(225, 228, 245), anchor="mm")
        draw.text((center, H - 30), f"frame {int(t * FPS):03d}  ·  {FPS} fps",
                  font=F_TINY, fill=(150, 158, 190), anchor="mm")
    return frame


def main():
    frames_dir = sys.argv[1] if len(sys.argv) > 1 else "/tmp/rokid3d_frames"
    still_path = sys.argv[2] if len(sys.argv) > 2 else "rokid-3d-still.png"
    os.makedirs(frames_dir, exist_ok=True)

    still = compose(1.4)
    still.save(still_path)

    for index in range(FRAMES):
        compose(index / FPS).save(os.path.join(frames_dir, f"frame_{index:04d}.png"),
                                  compress_level=1)
        if index % 30 == 0:
            print(f"frame {index}/{FRAMES}")
    print(f"done: {FRAMES} frames -> {frames_dir}, still -> {still_path}")


if __name__ == "__main__":
    main()
