"""The AutoPVP icon: two crossed swords in a ring.

Run from the addon folder: python -B .dev/make_icon.py media/AutoPVP-Icon.tga [preview folder]
(Pillow). It writes a 64x64 32-bit TGA, as the 1.12 client reads; with a
preview folder, two enlarged PNGs to look at. The look is the family's
(ActionBars' first): a dark round backdrop, the addons' orange, the part that
matters lit."""
import math
import sys
from PIL import Image, ImageDraw, ImageFilter

S = 256
ORANGE, ORANGE_HI, ORANGE_LO = (255, 158, 56), (255, 214, 150), (178, 110, 39)
DIM, DIM_HI, DIM_LO = (120, 92, 66), (170, 140, 110), (84, 64, 46)
BLACK = (0, 0, 0, 255)


def arena(d, g):  # two crossed swords inside the arena's ring
    d.ellipse((30, 30, 226, 226), outline=DIM_LO, width=10)
    for sign in (1, -1):
        cx = 128
        # blade from bottom corner to top corner
        a = math.radians(45 if sign == 1 else 135)
        ux, uy = math.cos(a), -math.sin(a)
        px, py = -uy, ux
        def pt(t, w):
            return (cx + ux * t + px * w, 128 + uy * t + py * w)
        blade = [pt(-50, -16), pt(70, -16), pt(96, 0), pt(70, 16), pt(-50, 16)]
        d.polygon([pt(-52, -21), pt(72, -21), pt(103, 0), pt(72, 21), pt(-52, 21)], fill=BLACK)
        d.polygon(blade, fill=ORANGE)
        d.line([pt(-46, -6), pt(78, -2)], fill=ORANGE_HI, width=8)
        g.polygon(blade, fill=(255, 158, 56, 120))
        # guard and grip
        d.polygon([pt(-52, -36), pt(-36, -36), pt(-36, 36), pt(-52, 36)], fill=BLACK)
        d.polygon([pt(-49, -32), pt(-39, -32), pt(-39, 32), pt(-49, 32)], fill=DIM_HI)
        d.polygon([pt(-88, -12), pt(-50, -12), pt(-50, 12), pt(-88, 12)], fill=BLACK)
        d.polygon([pt(-85, -8), pt(-50, -8), pt(-50, 8), pt(-85, 8)], fill=DIM)


def render(draw):
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(img).ellipse((6, 6, S - 6, S - 6), fill=(12, 10, 8, 235))
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    draw(ImageDraw.Draw(layer), ImageDraw.Draw(glow))
    out = Image.alpha_composite(img, glow.filter(ImageFilter.GaussianBlur(10)))
    out = Image.alpha_composite(out, layer)
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).ellipse((6, 6, S - 6, S - 6), fill=255)
    out.putalpha(Image.composite(out.getchannel("A"), Image.new("L", (S, S), 0), mask))
    return out.resize((64, 64), Image.LANCZOS)


small = render(arena)
small.save(sys.argv[1])
if len(sys.argv) < 3:
    sys.exit()
from pathlib import Path
out_dir = Path(sys.argv[2])
small.resize((256, 256), Image.NEAREST).save(out_dir / "preview_big.png")
# What the minimap shows: 20x20 on a green map.
bg = Image.new("RGBA", (40, 40), (90, 110, 80, 255))
bg.alpha_composite(small.resize((20, 20), Image.LANCZOS), (10, 10))
bg.resize((160, 160), Image.NEAREST).save(out_dir / "preview_minimap.png")
