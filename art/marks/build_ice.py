"""Build original surface maps for the rink and derived crest sizes. Run with Python 3 and Pillow."""
from pathlib import Path
from math import cos, hypot, pi, sin
from random import Random
from PIL import Image, ImageDraw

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

# Derive the painted centre-ice seal (1024x1024) and boot splash (448x448) from
# the master transparent crest so every surface shares the same artwork.
crest = Image.open(root / "crest.png").convert("RGBA")
crest.resize((448, 448), Image.Resampling.LANCZOS).save(root / "boot.png")

# Fit the crest comfortably inside the 3.35 m red faceoff circle (shaders/ice.gdshader
# samples seal across 6.22 m, so radius 490 px leaves clean ice all around the ring).
bbox = crest.getbbox()
trimmed = crest.crop(bbox)
tw, th = trimmed.size
# Measure maximum distance from the trimmed crest's center across all visible pixels.
cx, cy = tw / 2.0, th / 2.0
alpha = trimmed.getchannel("A").load()
max_r = 1.0
for y in range(th):
    for x in range(tw):
        if alpha[x, y] > 16:
            r = hypot(x - cx, y - cy)
            if r > max_r:
                max_r = r
scale = 490.0 / max_r
scaled = trimmed.resize((round(tw * scale), round(th * scale)), Image.Resampling.LANCZOS)
seal = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
seal.alpha_composite(scaled, ((1024 - scaled.width) // 2, (1024 - scaled.height) // 2))
seal.save(root / "seal.png")
