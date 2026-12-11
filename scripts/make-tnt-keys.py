from PIL import Image, ImageDraw, ImageFilter
import math, os

S = 256
OUT = os.path.join(os.path.dirname(__file__), '..', 'desktop', 'standalone-launcher',
                   'pad_launcher', 'src', 'main', 'resources', 'rawfile')

def radial_disc():
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    px = img.load()
    c = S / 2.0
    r = S / 2.0 - 1
    for y in range(S):
        for x in range(S):
            dx, dy = x - c, y - c
            d = math.hypot(dx, dy)
            if d > r:
                continue
            # top-left highlight -> deep bottom-right blue
            t = max(0.0, min(1.0, ((dx + dy) / (2 * r) + 1.0) / 2.0))
            t = t * t * (3 - 2 * t)
            top = (104, 156, 250)
            bot = (30, 71, 190)
            col = tuple(int(top[i] + (bot[i] - top[i]) * t) for i in range(3))
            # edge darkening + a soft inner rim highlight
            edge = d / r
            if edge > 0.94:
                k = 1.0 - (edge - 0.94) / 0.06
                col = tuple(int(20 + (col[i] - 20) * (0.55 + 0.45 * k)) for i in range(3))
            elif edge > 0.86:
                k = (edge - 0.86) / 0.08
                col = tuple(min(255, int(col[i] * (1 - 0.10 * k) + 18 * k)) for i in range(3))
            # top-left sheen
            sheen = max(0.0, 1.0 - math.hypot(x - c * 0.62, y - c * 0.5) / (r * 0.9))
            if sheen > 0:
                col = tuple(min(255, int(col[i] + 34 * sheen * sheen)) for i in range(3))
            a = 255 if d < r - 1.2 else int(255 * max(0.0, (r - d) / 1.2))
            px[x, y] = (col[0], col[1], col[2], a)
    # subtle outer shadow ring
    ring = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    rd = ImageDraw.Draw(ring)
    rd.ellipse((2, 4, S - 2, S - 2), outline=(10, 26, 80, 90), width=2)
    ring = ring.filter(ImageFilter.GaussianBlur(2))
    return Image.alpha_composite(img, ring)

def glyph_grid(draw):
    n, dot, gap = 3, 26, 19
    total = n * dot + (n - 1) * gap
    x0 = (S - total) / 2
    y0 = (S - total) / 2
    for r in range(n):
        for c in range(n):
            x = x0 + c * (dot + gap)
            y = y0 + r * (dot + gap)
            draw.rounded_rectangle((x, y, x + dot, y + dot), radius=7, fill=(255, 255, 255, 255))

def glyph_search(draw):
    cx, cy, rr = 116, 110, 46
    draw.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), outline=(255, 255, 255, 255), width=14)
    draw.line((148, 143, 190, 185), fill=(255, 255, 255, 255), width=18)
    for p in [(148, 143), (190, 185)]:
        draw.ellipse((p[0] - 9, p[1] - 9, p[0] + 9, p[1] + 9), fill=(255, 255, 255, 255))
    draw.ellipse((cx - rr - 7, cy - rr - 7, cx + rr + 7, cy + rr + 7), outline=(255, 255, 255, 40), width=3)

def glyph_folder(draw):
    # simple folder outline with a small tab, like the dock screenshot
    pts = [
        (66, 100), (108, 100), (124, 116), (186, 116),
        (200, 116), (200, 188), (66, 188), (66, 100)
    ]
    draw.line(pts, fill=(255, 255, 255, 255), width=13, joint='curve')
    for p in pts:
        draw.ellipse((p[0] - 6.5, p[1] - 6.5, p[0] + 6.5, p[1] + 6.5), fill=(255, 255, 255, 255))
    # crisp corners
    draw.rounded_rectangle((60, 94, 206, 194), radius=0, outline=None)

def compose(name, glyph, glow=9):
    base = radial_disc()
    g = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(g)
    glyph(d)
    halo = g.filter(ImageFilter.GaussianBlur(glow))
    out = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    out = Image.alpha_composite(out, base)
    out = Image.alpha_composite(out, halo)
    out = Image.alpha_composite(out, g)
    out.save(os.path.join(OUT, name))

compose('tnt-key-apps.png', glyph_grid)
compose('tnt-key-search.png', glyph_search)
compose('tnt-key-files.png', glyph_folder)
print('ok')