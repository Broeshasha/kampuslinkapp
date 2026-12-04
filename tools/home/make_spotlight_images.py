"""Draws the 6 template spotlight images (launch job 4) + 5 game slide images (--games only): subject colour + a simple Algerian-themed scene, original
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


# ---------------------------------------------------------------- game slides (founder 4 Dec)
# Original characters drawn here: the Fhemt robot (same shape as the app's FhemtRobot) and simple cartoon
# students (round heads, no faces of real people, no known characters). Figures sit on the right half; the app
# draws all text and a scrim on top.

def rr(d, box, r, fill):
    d.rounded_rectangle([v * S for v in box], radius=r * S, fill=fill)


def robot(d, cx, cy, s, body=(240, 244, 255), face=(30, 40, 70), eyes=(120, 230, 255)):
    """The Fhemt robot, size s (px at 1x), centred at cx, cy (1x)."""
    x0, y0 = cx - s / 2, cy - s / 2
    P = lambda fx, fy: ((x0 + fx * s) * S, (y0 + fy * s) * S)
    d.line([P(0.5, 0.22), P(0.5, 0.1)], fill=body, width=int(0.04 * s * S))
    ex, ey = P(0.5, 0.08)
    r = 0.05 * s * S
    d.ellipse([ex - r, ey - r, ex + r, ey + r], fill=(255, 200, 80))
    rr(d, (x0 + 0.06 * s, y0 + 0.38 * s, x0 + 0.16 * s, y0 + 0.58 * s), 0.04 * s, body)
    rr(d, (x0 + 0.84 * s, y0 + 0.38 * s, x0 + 0.94 * s, y0 + 0.58 * s), 0.04 * s, body)
    rr(d, (x0 + 0.14 * s, y0 + 0.2 * s, x0 + 0.86 * s, y0 + 0.76 * s), 0.16 * s, body)
    rr(d, (x0 + 0.22 * s, y0 + 0.3 * s, x0 + 0.78 * s, y0 + 0.66 * s), 0.11 * s, face)
    for fx in (0.38, 0.62):
        ex, ey = P(fx, 0.45)
        r = 0.055 * s * S
        d.ellipse([ex - r, ey - r, ex + r, ey + r], fill=eyes)
    sx0, sy0 = P(0.4, 0.47)
    sx1, sy1 = P(0.6, 0.59)
    d.arc([sx0, sy0, sx1, sy1], 20, 160, fill=eyes, width=int(0.035 * s * S))
    rr(d, (x0 + 0.3 * s, y0 + 0.78 * s, x0 + 0.7 * s, y0 + 0.98 * s), 0.06 * s, body)


def student(d, cx, base, s, skin, shirt, hair, scarf=None, cap=False):
    """A cartoon student from the waist up: base = bottom (1x), s = head size."""
    rr(d, (cx - 0.9 * s, base - 1.25 * s, cx + 0.9 * s, base + 0.3 * s), 0.45 * s, shirt)
    hx0, hy0, hx1, hy1 = cx - s / 2, base - 2.25 * s, cx + s / 2, base - 1.25 * s
    if scarf:
        d.ellipse([(hx0 - 0.14 * s) * S, (hy0 - 0.12 * s) * S, (hx1 + 0.14 * s) * S, (hy1 + 0.25 * s) * S], fill=scarf)
    d.ellipse([hx0 * S, hy0 * S, hx1 * S, hy1 * S], fill=skin)
    if scarf:
        d.chord([(hx0 - 0.14 * s) * S, (hy0 - 0.12 * s) * S, (hx1 + 0.14 * s) * S, (hy0 + 0.7 * s) * S], 180, 360,
                fill=scarf)
    elif hair:
        d.chord([hx0 * S, (hy0 - 0.04 * s) * S, hx1 * S, (hy0 + 0.7 * s) * S], 180, 360, fill=hair)
    ink = (40, 30, 30)
    for fx in (-0.17, 0.17):
        ex, ey = (cx + fx * s) * S, (hy0 + 0.55 * s) * S
        r = 0.06 * s * S
        d.ellipse([ex - r, ey - r, ex + r, ey + r], fill=ink)
    d.arc([(cx - 0.17 * s) * S, (hy0 + 0.58 * s) * S, (cx + 0.17 * s) * S, (hy0 + 0.82 * s) * S], 20, 160, fill=ink,
          width=max(2, int(0.05 * s * S)))
    if cap:  # graduation cap
        top = hy0 - 0.08 * s
        d.polygon([((cx - 0.75 * s) * S, top * S), (cx * S, (top - 0.3 * s) * S), ((cx + 0.75 * s) * S, top * S),
                   (cx * S, (top + 0.3 * s) * S)], fill=(25, 25, 35))


def bolt(d, cx, cy, s, fill):
    pts = [(0.1, -0.5), (-0.25, 0.05), (0.0, 0.05), (-0.1, 0.5), (0.25, -0.08), (0.0, -0.08)]
    d.polygon([((cx + x * s) * S, (cy + y * s) * S) for x, y in pts], fill=fill)


def star5(d, cx, cy, r, fill):
    pts = []
    for i in range(10):
        a = -math.pi / 2 + math.pi / 5 * i
        rr_ = r if i % 2 == 0 else r * 0.45
        pts.append(((cx + rr_ * math.cos(a)) * S, (cy + rr_ * math.sin(a)) * S))
    d.polygon(pts, fill=fill)


SKINS = [(241, 198, 160), (205, 150, 110), (160, 110, 75)]


def game_robot():  # play against the bot: student and robot face each other
    img, d = canvas(hexrgb('#5FA8FF'), hexrgb('#24408F'))
    for k in range(5):
        d.ellipse([(560 + k * 60) * S, (40 + k * 20) * S, (1260 - k * 30) * S, (740 - k * 10) * S],
                  outline=(255, 255, 255, 18 + k * 6), width=3 * S)
    student(d, 720, 600, 120, SKINS[1], (255, 138, 61), (40, 28, 22))
    bolt(d, 880, 300, 120, (255, 214, 90, 235))
    robot(d, 1040, 380, 260)
    save(img, 'game_robot')


def game_world():  # a new world: a winding path of levels with stars, a flag at the end
    img, d = canvas(hexrgb('#4CC38A'), hexrgb('#1C6B4C'))
    pts = [(560, 560), (660, 470), (800, 500), (900, 400), (1010, 430), (1080, 300), (1000, 200), (1110, 120)]
    d.line([(x * S, y * S) for x, y in pts], fill=(255, 255, 255, 90), width=26 * S, joint='curve')
    for i, (x, y) in enumerate(pts):
        r = 30 if i < len(pts) - 1 else 0
        if r:
            d.ellipse([(x - r) * S, (y - r) * S, (x + r) * S, (y + r) * S],
                      fill=(255, 255, 255, 230) if i < 3 else (255, 255, 255, 120))
        if i < 3:
            star5(d, x, y, 18, (255, 196, 60))
    fx, fy = pts[-1]
    d.line([(fx * S, (fy + 50) * S), (fx * S, (fy - 60) * S)], fill=(255, 255, 255), width=7 * S)
    d.polygon([(fx * S, (fy - 60) * S), ((fx + 70) * S, (fy - 40) * S), (fx * S, (fy - 18) * S)], fill=(255, 138, 61))
    student(d, 800, 470, 60, SKINS[0], (79, 140, 255), None, scarf=(166, 107, 255))
    save(img, 'game_world')


def night_sky(top, bottom, seed):
    img, d = canvas(hexrgb(top), hexrgb(bottom))
    rnd = random.Random(seed)
    for _ in range(80):
        x, y, r = rnd.randrange(W * S), rnd.randrange(380 * S), rnd.choice((2, 3, 4)) * S
        d.ellipse([x - r, y - r, x + r, y + r], fill=(255, 255, 255, rnd.randrange(80, 220)))
    return img, d


def game_night():  # Night Battle: students on a podium under the moon, the robot host
    img, d = night_sky('#6D3FE0', '#1E1148', 11)
    d.ellipse([1020 * S, 50 * S, 1150 * S, 180 * S], fill=(255, 236, 190))
    d.ellipse([1060 * S, 40 * S, 1170 * S, 160 * S], fill=mix(hexrgb('#6D3FE0'), hexrgb('#1E1148'), 100 / H))
    for x0, h, col in ((620, 120, (190, 170, 255, 120)), (760, 180, (255, 214, 90, 150)), (900, 90, (230, 150, 90, 120))):
        rr(d, (x0, 600 - h, x0 + 130, 620), 14, col)
    student(d, 685, 480, 62, SKINS[2], (79, 140, 255), (30, 22, 18))
    student(d, 825, 420, 66, SKINS[0], (255, 138, 61), None, scarf=(43, 182, 115))
    student(d, 965, 510, 60, SKINS[1], (240, 98, 146), (60, 40, 25))
    star5(d, 825, 120, 40, (255, 214, 90))
    save(img, 'game_night')


def game_bacnight():  # Thursday Bac Night: graduation caps, a big flame, stars
    img, d = night_sky('#7A2FD0', '#3A0F3E', 23)
    cx, cy = 900, 330
    for k, (sc, col) in enumerate(((1.0, (255, 110, 50, 200)), (0.72, (255, 170, 60, 220)), (0.45, (255, 230, 130, 240)))):
        pts = []
        for i in range(60):
            a = math.pi * 2 * i / 60
            r = 160 * sc * (1 + 0.18 * math.sin(a * 5 + k))
            y = math.sin(a) * r * 0.8
            if y < 0:
                y *= 1.7
            pts.append(((cx + math.cos(a) * r * 0.7) * S, (cy + 60 + y) * S))
        d.polygon(pts, fill=col)
    student(d, 690, 600, 64, SKINS[1], (79, 140, 255), (30, 22, 18), cap=True)
    student(d, 1100, 600, 64, SKINS[0], (43, 182, 115), None, scarf=(255, 138, 61), cap=True)
    save(img, 'game_bacnight')


def game_duel():  # challenge a friend: two students, same questions, a spark between them
    img, d = canvas(hexrgb('#FF9A45'), hexrgb('#B8471A'))
    for k in range(6):
        y = 80 + k * 90
        d.line([(560 * S, y * S), (1200 * S, (y - 60) * S)], fill=(255, 255, 255, 22), width=18 * S)
    student(d, 720, 610, 110, SKINS[0], (79, 140, 255), (40, 28, 22))
    student(d, 1060, 610, 110, SKINS[2], (166, 107, 255), None, scarf=(43, 182, 115))
    bolt(d, 890, 280, 150, (255, 240, 150, 240))
    save(img, 'game_duel')


GAME_IMAGES = (game_robot, game_world, game_night, game_bacnight, game_duel)

if __name__ == '__main__':
    import sys
    todo = GAME_IMAGES if '--games' in sys.argv else (zellige, sea, oasis, dunes, arches, mountains) + GAME_IMAGES
    for f in todo:
        f()
