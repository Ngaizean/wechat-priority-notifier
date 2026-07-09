#!/usr/bin/env python3
"""Generate the master 1024px app icon PNG: WeChat-green squircle + white bell + gold priority star."""
import sys
from PIL import Image, ImageDraw, ImageFilter
import math


def make_icon(size=1024):
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    margin = int(size * 0.06)
    rect = [margin, margin, size - margin, size - margin]
    radius = int(size * 0.22)

    # WeChat-green gradient fill masked to the squircle.
    grad = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    gd = ImageDraw.Draw(grad)
    steps = 60
    r0, g0, b0 = (7, 193, 96)      # #07C160
    r1, g1, b1 = (15, 169, 104)
    for i in range(steps):
        t = i / (steps - 1)
        r = int(r0 + (r1 - r0) * t)
        g = int(g0 + (g1 - g0) * t)
        b = int(b0 + (b1 - b0) * t)
        inset = int(margin * t)
        rr = [rect[0] - inset + 2, rect[1] - inset + 2, rect[2] + inset - 2, rect[3] + inset - 2]
        gd.rounded_rectangle(rr, radius=max(1, radius - int(size * 0.02 * t)), fill=(r, g, b, 255))
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(rect, radius=radius, fill=255)
    img.paste(grad, (0, 0), mask)

    # Glassy top highlight.
    hl = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    ImageDraw.Draw(hl).rounded_rectangle(
        [rect[0], rect[1], rect[2], rect[1] + (rect[3] - rect[1]) // 2],
        radius=radius, fill=(255, 255, 255, 40),
    )
    hl = hl.filter(ImageFilter.GaussianBlur(size * 0.03))
    img.alpha_composite(hl)

    d = ImageDraw.Draw(img)
    scale = size / 1024.0
    def s(v): return int(v * scale)

    cx, cy = size // 2, int(size * 0.46)
    white = (255, 255, 255, 255)
    bw, bh = s(360), s(330)
    top = cy - s(165)
    # Bell dome + skirt.
    d.ellipse([cx - bw // 2, top, cx + bw // 2, top + bh], fill=white)
    skirt_top = top + s(150)
    skirt_h = s(95)
    d.polygon([
        (cx - bw // 2 + s(8), skirt_top),
        (cx + bw // 2 - s(8), skirt_top),
        (cx + bw // 2 + s(45), skirt_top + skirt_h),
        (cx - bw // 2 - s(45), skirt_top + skirt_h),
    ], fill=white)
    d.ellipse([cx - bw // 2 - s(45), skirt_top + skirt_h - s(60),
               cx + bw // 2 + s(45), skirt_top + skirt_h + s(30)], fill=white)
    # Knob + clapper.
    kr = s(26)
    d.ellipse([cx - kr, top - kr * 2, cx + kr, top], fill=white)
    cr = s(30)
    d.ellipse([cx - cr, skirt_top + skirt_h + s(18), cx + cr, skirt_top + skirt_h + s(18) + cr * 2], fill=white)

    # Gold priority star badge top-right.
    bcx, bcy = int(size * 0.74), int(size * 0.26)
    br = s(150)
    d.ellipse([bcx - br - s(16), bcy - br - s(16), bcx + br + s(16), bcy + br + s(16)], fill=white)
    for i in range(30):
        t = i / 29
        col = (int(255 * (1 - t * 0.15) + 200 * t * 0.15), int(193 * (1 - t) + 150 * t), int(39 * (1 - t) + 20 * t))
        rr = br - int(br * 0.3 * t)
        d.ellipse([bcx - rr, bcy - rr, bcx + rr, bcy + rr], fill=col + (255,))

    def star(cx_, cy_, r):
        pts = []
        for i in range(10):
            ang = -math.pi / 2 + i * math.pi / 5
            rr = r if i % 2 == 0 else r * 0.45
            pts.append((cx_ + rr * math.cos(ang), cy_ + rr * math.sin(ang)))
        d.polygon(pts, fill=white)

    star(bcx, bcy, s(85))
    return img


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "icon_1024.png"
    make_icon(1024).save(out)
    print("saved", out)
