# Regenerates packaging/AppIcon.png (needs Pillow): python3 packaging/make_icon.py packaging/AppIcon.png
import sys
from PIL import Image, ImageDraw, ImageFilter

S = 1024
SS = 2  # supersample
W = S * SS
img = Image.new("RGBA", (W, W), (0, 0, 0, 0))

def sc(v): return int(v * SS)

# Apple icon grid: 824x824 body, centered, ~185 corner radius.
body = (sc(100), sc(100), sc(924), sc(924))
radius = sc(185)

# Drop shadow
shadow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
ImageDraw.Draw(shadow).rounded_rectangle((body[0], body[1] + sc(14), body[2], body[3] + sc(14)), radius, fill=(0, 0, 0, 110))
shadow = shadow.filter(ImageFilter.GaussianBlur(sc(18)))
img.alpha_composite(shadow)

# Background gradient (deep blue → near black)
grad = Image.new("RGBA", (W, W))
gd = ImageDraw.Draw(grad)
top, bot = (40, 74, 128), (14, 18, 30)
for y in range(W):
    t = y / W
    gd.line([(0, y), (W, y)], fill=tuple(int(top[i] + (bot[i] - top[i]) * t) for i in range(3)) + (255,))
mask = Image.new("L", (W, W), 0)
ImageDraw.Draw(mask).rounded_rectangle(body, radius, fill=255)
img.paste(grad, (0, 0), mask)
d = ImageDraw.Draw(img)

# Rack frame
rx0, rx1 = sc(250), sc(774)
ry0, ry1 = sc(205), sc(843)
d.rounded_rectangle((rx0 - sc(22), ry0 - sc(22), rx1 + sc(22), ry1 + sc(22)), sc(26), fill=(28, 30, 36, 255))
# side rails with holes
for x in (rx0, rx1 - sc(34)):
    d.rectangle((x, ry0, x + sc(34), ry1), fill=(70, 74, 84, 255))
    y = ry0 + sc(14)
    while y < ry1 - sc(10):
        d.rounded_rectangle((x + sc(11), y, x + sc(23), y + sc(10)), sc(2), fill=(20, 22, 26, 255))
        y += sc(26)

inner0, inner1 = rx0 + sc(34), rx1 - sc(34)
u = sc(78)  # unit height in icon

def unit(y, h, color, x0=None, x1=None):
    x0 = inner0 if x0 is None else x0
    x1 = inner1 if x1 is None else x1
    d.rounded_rectangle((x0 + sc(4), y + sc(4), x1 - sc(4), y + h - sc(4)), sc(8), fill=color)
    # top highlight
    r, g, b, _ = color
    d.line((x0 + sc(14), y + sc(7), x1 - sc(14), y + sc(7)), fill=(min(r + 28, 255), min(g + 28, 255), min(b + 28, 255), 255), width=sc(2))
    return x0 + sc(4), y + sc(4), x1 - sc(4), y + h - sc(4)

y = ry0 + sc(10)
# 1: network switch with port row + LEDs
bx = unit(y, u, (46, 92, 150, 255))
for i in range(12):
    px = bx[0] + sc(40) + i * sc(28)
    d.rectangle((px, bx[1] + sc(26), px + sc(18), bx[1] + sc(48)), fill=(18, 30, 48, 255))
    d.ellipse((px + sc(5), bx[1] + sc(14), px + sc(11), bx[1] + sc(20)), fill=(80, 230, 140, 255) if i % 3 else (255, 190, 60, 255))
y += u
# 2: 2U mixer/stagebox with meters
bx = unit(y, u * 2, (52, 56, 66, 255))
for i in range(16):
    mx = bx[0] + sc(34) + i * sc(22)
    level = [9, 6, 8, 5, 7, 9, 4, 6, 8, 7, 5, 9, 6, 8, 4, 7][i]
    for j in range(level):
        c = (90, 220, 120, 255) if j < 6 else ((250, 205, 70, 255) if j < 8 else (240, 80, 70, 255))
        yy = bx[3] - sc(20) - j * sc(12)
        d.rectangle((mx, yy, mx + sc(14), yy + sc(8)), fill=c)
y += u * 2
# 3: half + half (side by side)
mid = (inner0 + inner1) // 2
bx = unit(y, u, (36, 38, 44, 255), inner0, mid)
d.ellipse((bx[0] + sc(20), bx[1] + sc(24), bx[0] + sc(42), bx[1] + sc(46)), fill=(70, 160, 255, 255))
d.rounded_rectangle((bx[0] + sc(60), bx[1] + sc(26), bx[2] - sc(20), bx[1] + sc(44)), sc(4), fill=(16, 80, 120, 255))
bx = unit(y, u, (36, 38, 44, 255), mid, inner1)
d.ellipse((bx[0] + sc(20), bx[1] + sc(24), bx[0] + sc(42), bx[1] + sc(46)), fill=(70, 160, 255, 255))
d.rounded_rectangle((bx[0] + sc(60), bx[1] + sc(26), bx[2] - sc(20), bx[1] + sc(44)), sc(4), fill=(16, 80, 120, 255))
y += u
# 4: amp with vents + power LED
bx = unit(y, u * 2, (24, 25, 29, 255))
for i in range(14):
    vx = bx[0] + sc(30) + i * sc(20)
    d.rounded_rectangle((vx, bx[1] + sc(22), vx + sc(8), bx[3] - sc(22)), sc(4), fill=(10, 10, 12, 255))
d.ellipse((bx[2] - sc(60), bx[1] + sc(60), bx[2] - sc(36), bx[1] + sc(84)), fill=(255, 120, 60, 255))
y += u * 2
# 5: power conditioner with display
bx = unit(y, u, (30, 30, 34, 255))
d.rounded_rectangle((bx[0] + sc(30), bx[1] + sc(18), bx[0] + sc(150), bx[3] - sc(18)), sc(4), fill=(40, 200, 255, 255))
for i in range(6):
    ox = bx[0] + sc(190) + i * sc(40)
    d.rounded_rectangle((ox, bx[1] + sc(20), ox + sc(26), bx[3] - sc(20)), sc(5), fill=(12, 12, 14, 255))

y += u
# 6: 1U vent panel
bx = unit(y, u, (26, 27, 31, 255))
for i in range(22):
    vx = bx[0] + sc(22) + i * sc(19)
    d.rounded_rectangle((vx, bx[1] + sc(24), vx + sc(9), bx[3] - sc(24)), sc(4), fill=(12, 12, 14, 255))

img = img.resize((S, S), Image.LANCZOS)
img.save(sys.argv[1])
