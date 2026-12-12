"""Draws the PartCut icon: a film frame cut into three parts by diagonal gaps -> AppIcon-1024.png."""
import os
from PIL import Image, ImageDraw, ImageFilter

OUT = os.path.join(os.path.dirname(__file__), "..", "PartCut", "Assets.xcassets", "AppIcon.appiconset", "AppIcon-1024.png")
S = 2048
top, bot = (14, 18, 30), (30, 24, 60)
grad = Image.linear_gradient("L").resize((S, S))
img = Image.composite(Image.new("RGB", (S, S), bot), Image.new("RGB", (S, S), top), grad).convert("RGBA")

# three clip slabs, slanted
colors = [(51, 217, 166), (255, 168, 64), (96, 148, 255)]
slab_w, gap, slant = S * 0.205, S * 0.045, S * 0.10
total = 3 * slab_w + 2 * gap
x0 = (S - total) / 2
y0, y1 = S * 0.24, S * 0.76
layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(layer)
for i, c in enumerate(colors):
    x = x0 + i * (slab_w + gap)
    poly = [(x + slant, y0), (x + slab_w + slant, y0), (x + slab_w - slant, y1), (x - slant, y1)]
    d.polygon(poly, fill=c + (255,))
shadow = layer.filter(ImageFilter.GaussianBlur(40))
sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
sh.paste(Image.new("RGBA", (S, S), (0, 0, 0, 140)), mask=shadow.split()[3])
img = Image.alpha_composite(img, sh)
img = Image.alpha_composite(img, layer)

# play triangle on the middle slab
d = ImageDraw.Draw(img)
cx, cy, r = S / 2, S / 2, S * 0.07
d.polygon([(cx - r * 0.7, cy - r), (cx - r * 0.7, cy + r), (cx + r * 1.05, cy)], fill=(14, 18, 30, 255))

os.makedirs(os.path.dirname(OUT), exist_ok=True)
img.convert("RGB").resize((1024, 1024), Image.LANCZOS).save(OUT)
print("wrote", OUT)
