#!/usr/bin/env python3
"""Warp color frames with Depth Anything depth maps into half-SBS stereo."""
import glob
import os
import sys

import numpy as np
from PIL import Image, ImageFilter

src = sys.argv[1] if len(sys.argv) > 1 else "/tmp/bbb_depth"
out = sys.argv[2] if len(sys.argv) > 2 else "/tmp/bbb_sbs"
still = sys.argv[3] if len(sys.argv) > 3 else None
os.makedirs(out, exist_ok=True)

colors = sorted(glob.glob(os.path.join(src, "color_*.jpg")))
depths = sorted(glob.glob(os.path.join(src, "depth_*.f32")))
assert len(colors) == len(depths) and colors

# Global depth range so the disparity does not pump between frames.
lo, hi = float("inf"), float("-inf")
for path in depths[::5]:
    data = np.fromfile(path, dtype=np.float32)
    lo = min(lo, float(np.percentile(data, 1)))
    hi = max(hi, float(np.percentile(data, 99)))
print("depth range", lo, hi)

strength = 48.0


def warp(color, depth, sign):
    h, w, _ = color.shape
    dn = np.clip((depth - lo) / max(1e-3, hi - lo), 0.0, 1.0)
    depth_img = Image.fromarray((dn * 255).astype(np.uint8))
    depth_img = depth_img.filter(ImageFilter.GaussianBlur(2)).resize((w, h), Image.BICUBIC)
    d = np.asarray(depth_img, dtype=np.float32) / 255.0
    disparity = (d - 0.5) * strength
    xs = np.arange(w, dtype=np.float32)[None, :] - disparity * sign
    xs = np.clip(xs, 0, w - 1).astype(np.int32)[..., None]
    xs = np.repeat(xs, 3, axis=2)
    return np.take_along_axis(color, xs, axis=1)


for index, (color_path, depth_path) in enumerate(zip(colors, depths)):
    color = np.asarray(Image.open(color_path).convert("RGB"), dtype=np.uint8)
    h, w, _ = color.shape
    depth = np.fromfile(depth_path, dtype=np.float32).reshape(518, 518)

    left = warp(color, depth, +1.0)
    right = warp(color, depth, -1.0)
    left = np.asarray(Image.fromarray(left).resize((w // 2, h), Image.BILINEAR))
    right = np.asarray(Image.fromarray(right).resize((w // 2, h), Image.BILINEAR))
    sbs = np.concatenate([left, right], axis=1)

    frame = Image.fromarray(sbs)
    frame.save(os.path.join(out, f"frame_{index:04d}.png"))
    if index == 30 and still:
        frame.save(still)
    if index % 60 == 0:
        print("frame", index)

print("done", len(colors), "->", out)
