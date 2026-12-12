#!/usr/bin/env python3
"""Diagnostic half-SBS images: alignment (zero parallax) and left/right split test."""
import os

from PIL import Image, ImageDraw, ImageFont

W, H = 1920, 1080
EYE_W = W // 2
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


F_TITLE = load_font(128, True)
F_HUGE = load_font(300, True)
F_MID = load_font(42, True)
F_CN = load_font(38, chinese=True)
F_CN_SMALL = load_font(26, chinese=True)


def eye_align():
    img = Image.new("RGB", (W, H), (10, 12, 20))
    draw = ImageDraw.Draw(img)
    step = 120
    for x in range(0, W + 1, step):
        color = (70, 100, 160) if x % (step * 4) == 0 else (34, 46, 74)
        draw.line([(x, 0), (x, H)], fill=color, width=2)
    for y in range(0, H + 1, step):
        color = (70, 100, 160) if y % (step * 4) == 0 else (34, 46, 74)
        draw.line([(0, y), (W, y)], fill=color, width=2)

    cx, cy = W // 2, H // 2
    draw.line([(cx - 90, cy), (cx + 90, cy)], fill=(255, 90, 90), width=6)
    draw.line([(cx, cy - 90), (cx, cy + 90)], fill=(255, 90, 90), width=6)
    draw.ellipse([cx - 14, cy - 14, cx + 14, cy + 14], fill=(255, 90, 90))

    draw.text((cx, 130), "3D ALIGN · 0 px", font=F_TITLE, fill=(255, 255, 255), anchor="mm")
    draw.text((cx, H - 190), "左右眼应完全重合、清晰", font=F_CN,
              fill=(215, 225, 250), anchor="mm")
    draw.text((cx, H - 130), "如果看到两幅并排画面 → 眼镜还没进入 3D(SBS) 模式", font=F_CN_SMALL,
              fill=(160, 172, 205), anchor="mm")
    return img


def compose_align():
    eye = eye_align().resize((EYE_W, H), Image.BILINEAR)
    frame = Image.new("RGB", (W, H))
    frame.paste(eye, (0, 0))
    frame.paste(eye, (EYE_W, 0))
    return frame


def compose_split():
    frame = Image.new("RGB", (W, H), (0, 0, 0))
    draw = ImageDraw.Draw(frame)
    draw.rectangle([0, 0, EYE_W, H], fill=(200, 40, 45))
    draw.rectangle([EYE_W, 0, W, H], fill=(40, 70, 210))

    draw.text((EYE_W // 2, H * 0.40), "L", font=F_HUGE, fill=(255, 255, 255), anchor="mm")
    draw.text((EYE_W + EYE_W // 2, H * 0.40), "R", font=F_HUGE,
              fill=(255, 255, 255), anchor="mm")
    draw.text((EYE_W // 2, H * 0.62), "LEFT EYE", font=F_MID, fill=(255, 255, 255), anchor="mm")
    draw.text((EYE_W + EYE_W // 2, H * 0.62), "RIGHT EYE", font=F_MID,
              fill=(255, 255, 255), anchor="mm")
    draw.text((EYE_W // 2, H * 0.88), "3D 开：整屏只剩一种颜色", font=F_CN_SMALL,
              fill=(255, 240, 240), anchor="mm")
    draw.text((EYE_W + EYE_W // 2, H * 0.88), "3D 关：左红右蓝并排", font=F_CN_SMALL,
              fill=(240, 240, 255), anchor="mm")
    return frame


def main():
    out_dir = os.path.dirname(os.path.abspath(__file__)) + "/../Samples"
    out_dir = os.path.normpath(out_dir)
    os.makedirs(out_dir, exist_ok=True)
    compose_align().save(os.path.join(out_dir, "rokid-3d-align.png"))
    compose_split().save(os.path.join(out_dir, "rokid-3d-split.png"))
    print("wrote", os.path.join(out_dir, "rokid-3d-align.png"))
    print("wrote", os.path.join(out_dir, "rokid-3d-split.png"))


if __name__ == "__main__":
    main()
