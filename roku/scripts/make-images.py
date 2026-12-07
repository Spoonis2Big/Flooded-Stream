"""Draws the shapes the Roku interface tints at run time: rounded cards, capsules, focus rings, poster corner
masks (9-patch .9.png, which Poster nodes stretch without distorting the corners) and the fades over artwork.
SceneGraph has no rounded rectangles, so these stand in for them. Run: python3 scripts/make-images.py"""
from PIL import Image, ImageDraw
import os

OUT = os.path.join(os.path.dirname(__file__), "..", "images", "ui")
os.makedirs(OUT, exist_ok=True)
SS = 4  # supersampling for smooth edges


def rounded(radius, ring=0, inverse=False):
    """White rounded rectangle (or a ring of width `ring`, or the area *outside* the shape) as a 9-patch."""
    size = radius * 2 + 2
    big = Image.new("L", (size * SS, size * SS), 0)
    d = ImageDraw.Draw(big)
    d.rounded_rectangle([0, 0, size * SS - 1, size * SS - 1], radius * SS, fill=255)
    if ring:
        d.rounded_rectangle([ring * SS, ring * SS, (size - ring) * SS - 1, (size - ring) * SS - 1], max(radius - ring, 1) * SS, fill=0)
    alpha = big.resize((size, size), Image.LANCZOS)
    if inverse:
        alpha = alpha.point(lambda a: 255 - a)
    shape = Image.new("RGBA", (size, size), (255, 255, 255, 0))
    shape.putalpha(alpha)
    # 9-patch: a 1 px border; black marks on the top and left edges say which row and column stretch.
    nine = Image.new("RGBA", (size + 2, size + 2), (0, 0, 0, 0))
    nine.paste(shape, (1, 1))
    mid = radius + 1
    for i in (mid, mid + 1):
        nine.putpixel((i, 0), (0, 0, 0, 255))
        nine.putpixel((0, i), (0, 0, 0, 255))
    return nine


def save(img, name):
    img.save(os.path.join(OUT, name), optimize=True)


save(rounded(12), "round12.9.png")
save(rounded(18), "round18.9.png")
save(rounded(30), "capsule.9.png")        # pills 60-80 px tall
save(rounded(20), "capsule40.9.png")      # small pills, badges
save(rounded(22, ring=5), "ring18.9.png")  # focus ring around posters (drawn 4 px outside them)
save(rounded(14, inverse=True), "mask14.9.png")  # rounds a poster's corners against a solid background

# Fades into the black background over full-bleed artwork.
w, h = 64, 512
bottom = Image.new("RGBA", (w, h), (0, 0, 0, 0))
for y in range(h):
    a = int(255 * min(1, max(0, (y / h - 0.0)) ** 1.6))
    for x in range(w):
        bottom.putpixel((x, y), (0, 0, 0, a))
save(bottom, "fade_bottom.png")
left = Image.new("RGBA", (512, 64), (0, 0, 0, 0))
for x in range(512):
    a = int(255 * (1 - x / 511) ** 1.3)
    for y in range(64):
        left.putpixel((x, y), (0, 0, 0, a))
save(left, "fade_left.png")
print(sorted(os.listdir(OUT)))

# A small white dot (the guide's "now" marker).
dot = Image.new("L", (64, 64), 0)
ImageDraw.Draw(dot).ellipse([0, 0, 63, 63], fill=255)
circle = Image.new("RGBA", (16, 16), (255, 255, 255, 0))
circle.putalpha(dot.resize((16, 16), Image.LANCZOS))
save(circle, "dot.png")
