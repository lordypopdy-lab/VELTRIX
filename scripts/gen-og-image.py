"""
Generates public/og-image.png  (1200×630)
Run from project root:  python3 scripts/gen-og-image.py
Requires Pillow:        pip install Pillow
"""
import os, math
from PIL import Image, ImageDraw, ImageFont

W, H = 1200, 630
OUT = os.path.join(os.path.dirname(__file__), "..", "public", "og-image.png")

# ── colours ──────────────────────────────────────────────────────────────────
BG_TOP       = (13,  17,  23)
BG_BOT       = (15,  23,  36)
INDIGO       = (99,  102, 241)   # #6366f1
INDIGO_MID   = (165, 180, 252)   # #a5b4fc
VIOLET       = (139,  92, 246)   # #8b5cf6
TEXT_HI      = (241, 245, 249)   # #f1f5f9
TEXT_MID     = (148, 163, 184)   # #94a3b8
TEXT_LO      = (71,   85, 105)   # #475569

# ── helpers ───────────────────────────────────────────────────────────────────
def lerp_color(c1, c2, t):
    return tuple(int(c1[i] + (c2[i] - c1[i]) * t) for i in range(3))

def radial_blob(draw, cx, cy, rx, ry, color, steps=60):
    """Soft radial glow painted as concentric ellipses."""
    for i in range(steps, 0, -1):
        t = i / steps
        alpha = int(60 * (1 - t) * t * 4)   # gaussian-ish fade
        r = int(color[0] * alpha // 255)
        g = int(color[1] * alpha // 255)
        b = int(color[2] * alpha // 255)
        x0 = int(cx - rx * t)
        y0 = int(cy - ry * t)
        x1 = int(cx + rx * t)
        y1 = int(cy + ry * t)
        if x1 > x0 and y1 > y0:
            draw.ellipse([x0, y0, x1, y1], fill=(r, g, b))

def centered_text(draw, text, y, font, color):
    bbox = draw.textbbox((0, 0), text, font=font)
    tw = bbox[2] - bbox[0]
    draw.text(((W - tw) // 2, y), text, font=font, fill=color)

# ── background gradient ───────────────────────────────────────────────────────
img = Image.new("RGB", (W, H))
draw = ImageDraw.Draw(img)
for y in range(H):
    t = y / H
    c = lerp_color(BG_TOP, BG_BOT, t)
    draw.line([(0, y), (W, y)], fill=c)

# ── ambient glows ─────────────────────────────────────────────────────────────
radial_blob(draw, 200, 160, 380, 320, INDIGO)
radial_blob(draw, 1050, 510, 360, 300, VIOLET)

# ── subtle grid ───────────────────────────────────────────────────────────────
grid_color = (255, 255, 255, 8)
grid_img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
gd = ImageDraw.Draw(grid_img)
for x in range(0, W, 200):
    gd.line([(x, 0), (x, H)], fill=grid_color)
for y in range(0, H, 105):
    gd.line([(0, y), (W, y)], fill=grid_color)
img = Image.alpha_composite(img.convert("RGBA"), grid_img).convert("RGB")
draw = ImageDraw.Draw(img)

# ── fonts (system fallbacks) ──────────────────────────────────────────────────
def load_font(size, bold=False):
    candidates = []
    if bold:
        candidates = [
            "/System/Library/Fonts/Helvetica.ttc",
            "/System/Library/Fonts/SFPro-Bold.ttf",
            "/Library/Fonts/Arial Bold.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        ]
    else:
        candidates = [
            "/System/Library/Fonts/Helvetica.ttc",
            "/System/Library/Fonts/SFPro-Regular.ttf",
            "/Library/Fonts/Arial.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
        ]
    for path in candidates:
        try:
            return ImageFont.truetype(path, size)
        except Exception:
            pass
    return ImageFont.load_default()

font_lg  = load_font(76, bold=True)
font_md  = load_font(28)
font_sm  = load_font(18)
font_ico = load_font(72, bold=True)

# ── shield icon ───────────────────────────────────────────────────────────────
# Draw a simple shield polygon
sx, sy = 600, 165   # center
sw, sh = 80, 90     # half-width, height
pts = [
    (sx,       sy - sh),          # top centre
    (sx + sw,  sy - sh + 20),     # top-right
    (sx + sw,  sy + 10),          # mid-right
    (sx,       sy + sh),          # bottom point
    (sx - sw,  sy + 10),          # mid-left
    (sx - sw,  sy - sh + 20),     # top-left
]
# shield fill
draw.polygon(pts, fill=(99, 102, 241, 0))   # transparent fill via main draw
shield_img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
sd = ImageDraw.Draw(shield_img)
sd.polygon(pts, fill=(99, 102, 241, 30))
sd.polygon(pts, outline=(99, 102, 241, 220), width=3)
# V glyph
vbb = sd.textbbox((0, 0), "V", font=font_ico)
vw = vbb[2] - vbb[0]
sd.text((sx - vw // 2, sy - 44), "V", font=font_ico, fill=(165, 180, 252, 240))
img = Image.alpha_composite(img.convert("RGBA"), shield_img).convert("RGB")
draw = ImageDraw.Draw(img)

# ── wordmark ──────────────────────────────────────────────────────────────────
centered_text(draw, "Vaultline", 390, font_lg, TEXT_HI)

# ── tagline ───────────────────────────────────────────────────────────────────
centered_text(draw,
              "Banking that shows you exactly where your money stands.",
              480, font_md, TEXT_MID)

# ── accent underline ─────────────────────────────────────────────────────────
draw.rectangle([510, 522, 690, 524], fill=INDIGO)

# ── domain ────────────────────────────────────────────────────────────────────
centered_text(draw, "veltrix-x.vercel.app", 572, font_sm, TEXT_LO)

# ── save ─────────────────────────────────────────────────────────────────────
img.save(OUT, "PNG", optimize=True)
size_kb = os.path.getsize(OUT) // 1024
print(f"Saved {OUT}  ({size_kb} KB)")
