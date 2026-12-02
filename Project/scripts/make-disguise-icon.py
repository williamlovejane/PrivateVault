#!/usr/bin/env python3
"""生成伪装用的「魔塔」图标（纯像素绘制，不依赖任何素材）。

用法：
    python3 make-disguise-icon.py <输出目录>

脚本先画一张 64x64 的像素图，再用最近邻放大到 1024，最后导出 AppIcon 需要的
全部尺寸。图标为不透明 RGB（iOS 要求），不画圆角（系统会自动裁）。
"""

import os
import random
import sys

from PIL import Image, ImageDraw

GRID = 64
OUTLINE = (12, 12, 24)
SKY_TOP = (16, 16, 44)
SKY_BOTTOM = (48, 36, 88)
STAR = (240, 236, 200)
MOON = (242, 232, 196)
HILL_BACK = (26, 30, 62)
HILL_FRONT = (22, 52, 44)
STONE_LIGHT = (150, 150, 186)
STONE = (106, 106, 143)
STONE_DARK = (74, 74, 107)
AMBER = (255, 196, 90)
AMBER_DEEP = (255, 138, 61)
ROOF = (128, 96, 255)
ROOF_DARK = (92, 68, 206)
FLAG = (255, 90, 90)
HERO = (255, 233, 201)
BLADE = (223, 233, 255)


def lerp(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def build_grid():
    img = Image.new("RGB", (GRID, GRID), SKY_BOTTOM)
    draw = ImageDraw.Draw(img)

    for y in range(GRID):
        draw.line([(0, y), (GRID, y)], fill=lerp(SKY_TOP, SKY_BOTTOM, y / (GRID - 1)))

    rng = random.Random(7)
    for _ in range(26):
        x = rng.randrange(1, GRID - 1)
        y = rng.randrange(3, 34)
        if 26 <= x <= 40:
            continue
        draw.point((x, y), fill=STAR)
        if rng.random() > 0.7:
            draw.point((x + 1, y), fill=lerp(STAR, SKY_TOP, 0.5))

    # 月亮
    draw.ellipse([45, 8, 55, 18], fill=MOON)
    draw.ellipse([48, 6, 58, 16], fill=lerp(SKY_TOP, SKY_BOTTOM, 0.2))

    # 远山与地面
    draw.polygon([(0, 56), (12, 47), (24, 55), (38, 46), (GRID, 57), (GRID, GRID), (0, GRID)], fill=HILL_BACK)
    draw.rectangle([0, 58, GRID, GRID], fill=HILL_FRONT)

    def block(x0, y0, x1, y1, fill):
        draw.rectangle([x0, y0, x1, y1], fill=fill, outline=OUTLINE)

    # 三层塔身（下宽上窄）
    block(21, 42, 43, 58, STONE)
    block(24, 30, 40, 42, STONE_LIGHT)
    block(27, 20, 37, 30, STONE)

    # 城垛
    for x in range(21, 44, 4):
        block(x, 39, x + 2, 42, STONE_DARK)
    for x in range(24, 41, 4):
        block(x, 27, x + 2, 30, STONE_DARK)
    for x in range(27, 38, 4):
        block(x, 17, x + 2, 20, STONE_DARK)

    # 右侧阴影
    draw.rectangle([38, 43, 42, 57], fill=STONE_DARK)
    draw.rectangle([36, 31, 39, 41], fill=STONE)
    draw.rectangle([34, 21, 36, 29], fill=STONE_DARK)

    # 塔顶与旗
    draw.polygon([(26, 17), (38, 17), (32, 8)], fill=ROOF, outline=OUTLINE)
    draw.polygon([(32, 17), (38, 17), (32, 8)], fill=ROOF_DARK)
    draw.line([(32, 8), (32, 3)], fill=OUTLINE)
    draw.polygon([(33, 3), (39, 5), (33, 7)], fill=FLAG, outline=OUTLINE)

    # 窗
    for x, y in ((27, 45), (33, 45), (26, 33), (33, 33), (30, 22)):
        draw.rectangle([x, y, x + 2, y + 3], fill=AMBER, outline=OUTLINE)
        draw.point((x + 1, y + 1), fill=AMBER_DEEP)

    # 门
    draw.rectangle([29, 50, 35, 57], fill=(32, 26, 46), outline=OUTLINE)
    draw.arc([29, 44, 35, 52], 180, 360, fill=OUTLINE)

    # 台阶
    draw.rectangle([25, 58, 39, 60], fill=STONE_DARK, outline=OUTLINE)

    # 勇者（右侧，举剑）。小尺寸下描边会吃掉像素，这里只填色不描边。
    draw.rectangle([48, 43, 51, 46], fill=HERO)
    draw.rectangle([47, 47, 52, 54], fill=(176, 190, 226))
    draw.rectangle([48, 55, 49, 58], fill=STONE_DARK)
    draw.rectangle([51, 55, 52, 58], fill=STONE_DARK)
    draw.rectangle([53, 47, 54, 48], fill=(120, 130, 160))
    draw.rectangle([54, 38, 55, 47], fill=BLADE)
    draw.rectangle([53, 45, 56, 45], fill=BLADE)

    return img


SIZES = {
    "Private Vault-20.png": 20,
    "Private Vault-20@2x.png": 40,
    "Private Vault-20@3x.png": 60,
    "Private Vault-29.png": 29,
    "Private Vault-29@2x.png": 58,
    "Private Vault-29@3x.png": 87,
    "Private Vault-40.png": 40,
    "Private Vault-40@2x.png": 80,
    "Private Vault-40@3x.png": 120,
    "Private Vault-60@2x.png": 120,
    "Private Vault-60@3x.png": 180,
    "Private Vault-76.png": 76,
    "Private Vault-76@2x.png": 152,
    "Private Vault-83.5@2x.png": 167,
    "Private Vault-1024.png": 1024,
}


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "."
    os.makedirs(out, exist_ok=True)
    grid = build_grid()
    large = grid.resize((1024, 1024), Image.NEAREST)
    for name, size in SIZES.items():
        image = large if size == 1024 else large.resize((size, size), Image.LANCZOS)
        image.save(os.path.join(out, name), format="PNG")
    print(f"wrote {len(SIZES)} icons to {out}")


if __name__ == "__main__":
    main()
