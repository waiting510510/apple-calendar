#!/usr/bin/env python3
# 生成 Tocal 的 app 图标（1024x1024 PNG）
from PIL import Image, ImageDraw, ImageFilter, ImageFont

SIZE = 1024
R = int(SIZE * 0.225)          # 背景圆角
RED = (240, 58, 46, 255)
RED_LIGHT = (255, 122, 89, 255)

# 背景渐变
grad = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
gd = ImageDraw.Draw(grad)
for y in range(SIZE):
    t = y / SIZE
    r = int(RED_LIGHT[0] + (RED[0] - RED_LIGHT[0]) * t)
    g = int(RED_LIGHT[1] + (RED[1] - RED_LIGHT[1]) * t)
    b = int(RED_LIGHT[2] + (RED[2] - RED_LIGHT[2]) * t)
    gd.line([(0, y), (SIZE, y)], fill=(r, g, b, 255))

mask = Image.new("L", (SIZE, SIZE), 0)
ImageDraw.Draw(mask).rounded_rectangle([0, 0, SIZE - 1, SIZE - 1], radius=R, fill=255)

img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
img.paste(grad, (0, 0), mask)
d = ImageDraw.Draw(img)

# 日历卡片（白色）
m = int(SIZE * 0.14)
card = [m, int(SIZE * 0.20), SIZE - m, int(SIZE * 0.80)]
sh = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
ImageDraw.Draw(sh).rounded_rectangle(card, radius=int(SIZE * 0.05), fill=(0, 0, 0, 70))
sh = sh.filter(ImageFilter.GaussianBlur(24))
img.alpha_composite(sh, (0, int(SIZE * 0.03)))
d = ImageDraw.Draw(img)
d.rounded_rectangle(card, radius=int(SIZE * 0.05), fill=(255, 255, 255, 255))

# 日历头部（红色）+ 两个装订环
head_b = int(SIZE * 0.20) + int(SIZE * 0.13)
d.rounded_rectangle([m, int(SIZE * 0.20), SIZE - m, head_b], radius=int(SIZE * 0.05), fill=RED)
d.rectangle([m, head_b - int(SIZE * 0.02), SIZE - m, head_b], fill=RED)
ring_w, ring_h = int(SIZE * 0.045), int(SIZE * 0.11)
ring_y = int(SIZE * 0.20) - int(SIZE * 0.055)
for cx in (int(SIZE * 0.30), int(SIZE * 0.44)):
    d.rounded_rectangle([cx - ring_w // 2, ring_y, cx + ring_w // 2, ring_y + ring_h],
                        radius=ring_w // 2, fill=(255, 255, 255, 255))

# 日期数字
try:
    font = ImageFont.truetype("/System/Library/Fonts/HelveticaNeue.ttc", int(SIZE * 0.30))
except Exception:
    font = ImageFont.truetype("/System/Library/Fonts/Helvetica.ttc", int(SIZE * 0.30))
num = "17"
box = d.textbbox((0, 0), num, font=font)
tw, th = box[2] - box[0], box[3] - box[1]
body_top = head_b + int(SIZE * 0.03)
body_h = card[3] - body_top
tx = (SIZE - tw) // 2 - box[0]
ty = body_top + (body_h - th) // 2 - box[1]
d.text((tx, ty), num, font=font, fill=(70, 74, 82, 255))

# 右下角 "+" 徽标
br = int(SIZE * 0.135)
cx, cy = SIZE - m - br, card[3] + int(SIZE * 0.07)
d.ellipse([cx - br, cy - br, cx + br, cy + br], fill=(255, 255, 255, 255))
d.ellipse([cx - br + int(SIZE * 0.022), cy - br + int(SIZE * 0.022),
           cx + br - int(SIZE * 0.022), cy + br - int(SIZE * 0.022)], fill=RED)
pl = int(SIZE * 0.055)
d.line([(cx - pl, cy), (cx + pl, cy)], fill=(255, 255, 255, 255), width=int(SIZE * 0.022))
d.line([(cx, cy - pl), (cx, cy + pl)], fill=(255, 255, 255, 255), width=int(SIZE * 0.022))

img.save("icon_1024.png")
print("saved icon_1024.png")
