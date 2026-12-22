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

# The painted centre-ice seal: the warming house, a stick leaning on each wall
# and a puck out on the ice. Drawn at twice the size and scaled down so the
# edges come out smooth.
S = 2
stamp = Image.new("RGBA", (1024 * S, 1024 * S))
pen = ImageDraw.Draw(stamp)
navy, white, red, gold = "#16364a", "#eaf6fa", "#b12d37", "#ffbd3b"


def scaled(points):
    return [(x * S, y * S) for x, y in points]


def disc(pen, cx, cy, r, colour):
    pen.ellipse(((cx - r) * S, (cy - r) * S, (cx + r) * S, (cy + r) * S), colour)


def box(pen, x0, y0, x1, y1, colour):
    pen.rectangle((x0 * S, y0 * S, x1 * S, y1 * S), colour)


for r, c in [(500, navy), (481, white), (470, navy), (342, white), (330, navy), (316, white)]:
    disc(pen, 512, 512, r, c)
font = ImageFont.truetype(str(root.parent / "fonts/BarlowCondensed-Bold.ttf"), 98 * S)
for text, sign, step in [("WARMING HOUSE", 1, 0.171), ("HOCKEY", -1, 0.205)]:
    for i, ch in enumerate(text):
        a = (i-(len(text)-1)/2)*step
        glyph = Image.new("RGBA", (140 * S, 140 * S))
        ImageDraw.Draw(glyph).text((70 * S, 70 * S), ch, font=font, fill=white, anchor="mm")
        stamp.alpha_composite(glyph.rotate(-sign*a*180/pi, resample=Image.Resampling.BICUBIC),
                              (round((442+406*sin(a)) * S), round((442-sign*406*cos(a)) * S)))
# A lit lantern pane either side of the lettering.
for x in [106, 918]:
    pen.polygon(scaled([(x, 466), (x + 30, 512), (x, 558), (x - 30, 512)]), gold)

scene = Image.new("RGBA", stamp.size)
pen = ImageDraw.Draw(scene)
ground = 648
# The chimney stands behind the roof, with its smoke drifting off.
box(pen, 596, 352, 640, 440, navy)
box(pen, 588, 340, 648, 358, navy)
for cx, cy, r in [(624, 310, 13), (646, 284, 17), (676, 266, 21)]:
    disc(pen, cx, cy, r, navy)
# Red walls under a navy roof with a band of snow along the top.
pen.polygon(scaled([(374, ground), (374, 480), (512, 366), (650, 480), (650, ground)]), red)
pen.polygon(scaled([(512, 312), (704, 470), (680, 500), (512, 362), (344, 500), (320, 470)]), navy)
pen.polygon(scaled([(512, 322), (694, 472), (686, 482), (512, 339), (338, 482), (330, 472)]), white)
# The door and the lit windows.
box(pen, 478, 532, 546, ground, navy)
disc(pen, 533, 594, 5, gold)
for x in [402, 574]:
    box(pen, x, 516, x + 48, 576, navy)
    box(pen, x + 6, 522, x + 42, 570, gold)
    box(pen, x + 22, 522, x + 26, 570, navy)
    box(pen, x + 6, 544, x + 42, 548, navy)
disc(pen, 512, 446, 22, navy)
disc(pen, 512, 446, 15, gold)
# A stick leans on each wall with its blade out on the snow.
for side in [-1, 1]:
    wall = 512 + side * 138
    heel = (wall + side * 78, ground - 6)
    pen.line(scaled([heel, (wall + side * 4, 522)]), navy, 13 * S)
    pen.polygon(scaled([(heel[0] - side * 9, ground), (heel[0] + side * 5, ground - 19),
                        (heel[0] + side * 52, ground - 13), (heel[0] + side * 54, ground)]), navy)
# The shoreline, the puck and the shine on the ice.
box(pen, 236, ground, 788, ground + 11, navy)
pen.ellipse((468 * S, 716 * S, 556 * S, 750 * S), red)
box(pen, 468, 722, 556, 733, red)
pen.ellipse((468 * S, 705 * S, 556 * S, 739 * S), red)
for x0, x1, y in [(318, 430, 700), (352, 418, 724), (594, 706, 700), (606, 672, 724)]:
    pen.line(scaled([(x0, y), (x1, y)]), navy, 6 * S)
stamp.alpha_composite(scene, (0, 14 * S))
stamp.resize((1024, 1024), Image.Resampling.LANCZOS).save(root / "seal.png")
