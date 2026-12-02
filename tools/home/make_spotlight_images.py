"""Draws the 6 template spotlight images (launch job 4): subject colour + a simple Algerian-themed scene, original
art (geometric shapes drawn here), NO text (the app draws all text). WebP ~40 KB, 1200x600.

  python tools/home/make_spotlight_images.py   -> tools/home/spotlight/<name>.webp

Upload: GitHub Actions "kl-home deploy" puts them on R2 at v1/home/img/<name>.webp (files.kampus-link.com).
"""
import math
import random
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

W, H, S = 1200, 600, 2  # drawn at 2x, then reduced (smooth edges)
OUT = Path(__file__).resolve().parent / 'spotlight'


def hexrgb(h):
    h = h.lstrip('#')
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def mix(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def canvas(top, bottom):
    img = Image.new('RGB', (W * S, H * S))
    d = ImageDraw.Draw(img)
    for y in range(H * S):
        d.line([(0, y), (W * S, y)], fill=mix(top, bottom, y / (H * S)))
    return img, ImageDraw.Draw(img, 'RGBA')


def save(img, name):
    img = img.resize((W, H), Image.LANCZOS).filter(ImageFilter.SMOOTH_MORE)
    OUT.mkdir(parents=True, exist_ok=True)
    for q in (80, 70, 60, 50):
        p = OUT / f'{name}.webp'
        img.save(p, 'WEBP', quality=q, method=6)
        if p.stat().st_size <= 45_000:
            break
    print(name, p.stat().st_size, 'bytes')


def star8(d, cx, cy, r, fill):
    pts = []
    for i in range(16):
        a = math.pi / 8 * i
        rr = r if i % 2 == 0 else r * 0.62
        pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    d.polygon(pts, fill=fill)


def zellige():  # maths: tile pattern of 8-point stars (Algerian zellige)
    img, d = canvas(hexrgb('#FF8A3D'), hexrgb('#B4501A'))
    step = 150 * S
    for gy in range(-1, H * S // step + 2):
        for gx in range(-1, W * S // step + 2):
            cx, cy = gx * step + (step // 2 if gy % 2 else 0), gy * step
            star8(d, cx, cy, 58 * S, (255, 255, 255, 46))
            star8(d, cx, cy, 30 * S, (255, 236, 210, 60))
    save(img, 'maths_zellige')


def sea():  # physics: sun over the Mediterranean (Algiers bay), waves
    img, d = canvas(hexrgb('#7FB2FF'), hexrgb('#2D5FC4'))
    d.ellipse([860 * S, 90 * S, 1040 * S, 270 * S], fill=(255, 225, 150, 230))
    for k in range(7):
        y0 = (330 + k * 42) * S
        pts = [(x, y0 + 14 * S * math.sin(x / (70 * S) + k)) for x in range(0, W * S + 20, 20)]
        d.line(pts, fill=(255, 255, 255, 70 + k * 12), width=7 * S)
    save(img, 'physics_sea')


def palm(d, x, base, h, c):
    d.line([(x, base), (x + 18 * S, base - h)], fill=c, width=14 * S)
    tx, ty = x + 18 * S, base - h
    for a in (-160, -125, -90, -55, -20):
        r = math.radians(a)
        d.line([(tx, ty), (tx + 110 * S * math.cos(r), ty + 110 * S * math.sin(r) + 30 * S)], fill=c, width=12 * S)


def oasis():  # natural sciences: palm grove and dunes
    img, d = canvas(hexrgb('#5FD39A'), hexrgb('#1E7F52'))
    d.pieslice([-200 * S, 380 * S, 900 * S, 900 * S], 180, 360, fill=(255, 255, 255, 50))
    d.pieslice([500 * S, 420 * S, 1500 * S, 940 * S], 180, 360, fill=(255, 255, 255, 35))
    for x, h in ((780, 300), (900, 360), (1020, 280)):
        palm(d, x * S, 560 * S, h * S, (14, 70, 44, 210))
    save(img, 'svt_oasis')


def dunes():  # chemistry: desert night, stars over dunes (Sahara)
    img, d = canvas(hexrgb('#8E6BFF'), hexrgb('#3B2580'))
    rnd = random.Random(7)
    for _ in range(90):
        x, y, r = rnd.randrange(W * S), rnd.randrange(330 * S), rnd.choice((2, 3, 4)) * S
        d.ellipse([x - r, y - r, x + r, y + r], fill=(255, 255, 255, rnd.randrange(90, 220)))
    for k, (y0, a) in enumerate(((430, 60), (480, 90), (540, 130))):
        pts = [(x, (y0 + 40 * math.sin(x / (210 * S) + k * 1.7)) * S) for x in range(0, W * S + 20, 20)]
        d.polygon(pts + [(W * S, H * S), (0, H * S)], fill=(20, 10, 60, a))
    save(img, 'chemistry_dunes')


def arches():  # general: Casbah horseshoe arches
    img, d = canvas(hexrgb('#5B86FF'), hexrgb('#2443A8'))
    for i in range(6):
        x0 = (60 + i * 190) * S
        w, top = 150 * S, 200 * S
        d.rectangle([x0, top + 75 * S, x0 + w, H * S], fill=(255, 255, 255, 40))
        d.ellipse([x0 - 8 * S, top, x0 + w + 8 * S, top + 160 * S], fill=(255, 255, 255, 40))
        d.ellipse([x0 + 22 * S, top + 40 * S, x0 + w - 22 * S, top + 170 * S], fill=(20, 40, 120, 90))
        d.rectangle([x0 + 22 * S, top + 105 * S, x0 + w - 22 * S, H * S], fill=(20, 40, 120, 90))
    save(img, 'general_arches')


def mountains():  # history-geography: Hoggar / Atlas peaks
    img, d = canvas(hexrgb('#D9A06E'), hexrgb('#8A5530'))
    d.ellipse([140 * S, 80 * S, 300 * S, 240 * S], fill=(255, 240, 210, 170))
    for a, peaks in ((70, [(0, 600), (180, 330), (330, 460), (520, 260), (700, 470), (900, 300), (1200, 600)]),
                     (130, [(0, 600), (120, 470), (300, 380), (460, 520), (640, 360), (860, 500), (1050, 400),
                            (1200, 480), (1200, 600)])):
        d.polygon([(x * S, y * S) for x, y in peaks], fill=(70, 35, 15, a))
    save(img, 'hg_mountains')


if __name__ == '__main__':
    for f in (zellige, sea, oasis, dunes, arches, mountains):
        f()
