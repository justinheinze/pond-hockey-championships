"""Build original surface maps for the rink. Run with Python 3 and Pillow."""
from pathlib import Path
from math import cos, sin, pi
from random import Random
from PIL import Image, ImageDraw, ImageFont

root = Path(__file__).resolve().parent
rng = Random(417)
size = 2048
cuts = Image.new("L", (size, size))
pen = ImageDraw.Draw(cuts)
# Tile curved skate grooves. Add feathered stops and paired edges.
for i in range(2900):
    x, y = rng.randrange(size), rng.randrange(size)
    a = rng.random() * 2 * pi
    length = rng.uniform(42, 590)
    curve = rng.uniform(-1.1, 1.1)
    strength = rng.randint(16, 145)
    for k in range(12):
        t = k / 12
        angle = a + curve * t
        dx, dy = cos(angle) * length / 12, sin(angle) * length / 12
        for j in range(6 if i % 14 == 0 else 2):
            offset = j * (1.6 + t)
            u = (x - sin(angle) * offset) % size
            v = (y + cos(angle) * offset) % size
            for sx in [0, -size if u > size / 2 else size]:
                for sy in [0, -size if v > size / 2 else size]:
                    pen.line((u+sx, v+sy, u+dx+sx, v+dy+sy), int(strength*sin(pi*(t+0.04))))
        x, y = x + dx, y + dy
cuts.save(root / "grooves.png")

# A painted tournament seal, with pine silhouettes above crossed sticks.
stamp = Image.new("RGBA", (1024, 1024))
pen = ImageDraw.Draw(stamp)
navy, white, red = "#16364a", "#eaf6fa", "#b12d37"
for r, c in [(500, navy), (481, white), (470, navy), (342, white), (330, navy), (316, white)]:
    pen.ellipse((512-r,512-r,512+r,512+r), c)
font = ImageFont.truetype(str(root.parent / "fonts/BarlowCondensed-Bold.ttf"), 98)
for text, sign in [("POND HOCKEY", 1), ("CHAMPIONSHIPS", -1)]:
    for i, ch in enumerate(text):
        a = (i-(len(text)-1)/2)*0.171
        glyph = Image.new("RGBA", (140,140))
        ImageDraw.Draw(glyph).text((70,70), ch, font=font, fill=white, anchor="mm")
        stamp.alpha_composite(glyph.rotate(-sign*a*180/pi, resample=Image.Resampling.BICUBIC),
                              (round(442+406*sin(a)), round(442-sign*406*cos(a))))
for x in [106,918,512]:
    y = 512 if x != 512 else 290
    pen.polygon([(x+(53 if k%2==0 else 14)*cos(pi*k/4), y+(53 if k%2==0 else 14)*sin(pi*k/4)) for k in range(8)], red)
for x, y, h in [(512,342,210),(383,378,132),(641,378,132)]:
    for j in range(3):
        w = h*(0.28+0.1*j)
        top = y+h*0.25*j
        pen.polygon([(x,top),(x-w,top+h*0.53),(x+w,top+h*0.53)], navy)
for side in [-1,1]:
    pen.polygon([(512+side*x,y) for x,y in [(-207,505),(89,703),(172,692),(150,733),(74,737),(-212,527)]],navy)
pen.ellipse((468,710,556,744), red)
stamp.save(root / "seal.png")
