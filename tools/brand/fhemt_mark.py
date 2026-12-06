"""Fhemt mark geometry: the letter fa (ف) + an amber 4-point sparkle as its dot.

Original vector drawing (not a font outline): a calligraphic head loop with an
open counter, a broad-nib bowl drawn along a centre line (thick when the pen
moves sideways, thin when it moves up/down) and a sparkle in place of the dot.

All coordinates are in "glyph units" (y grows down). `place()` maps them into
any canvas. Every path is plain absolute M/L/C/Z so the same strings work in
SVG, Android VectorDrawable pathData and the generated Dart painter.
"""

from __future__ import annotations

import math

NAVY = "#14213D"
AMBER = "#FFB703"
WHITE = "#FFFFFF"

# ---------------------------------------------------------------- helpers


def _cubic(p0, p1, p2, p3, t):
    u = 1 - t
    return (
        u * u * u * p0[0] + 3 * u * u * t * p1[0] + 3 * u * t * t * p2[0] + t * t * t * p3[0],
        u * u * u * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t * t * t * p3[1],
    )


def _ellipse_cubics(cx, cy, rx, ry, rot_deg, reverse=False):
    """Ellipse as 4 cubic arcs: list of (p0, c1, c2, p3)."""
    k = 0.5522847498
    a = math.radians(rot_deg)
    ca, sa = math.cos(a), math.sin(a)

    def tr(x, y):
        return (cx + x * ca - y * sa, cy + x * sa + y * ca)

    pts = [(rx, 0), (0, ry), (-rx, 0), (0, -ry)]
    segs = []
    for i in range(4):
        x0, y0 = pts[i]
        x3, y3 = pts[(i + 1) % 4]
        if i == 0:
            c1, c2 = (rx, k * ry), (k * rx, ry)
        elif i == 1:
            c1, c2 = (-k * rx, ry), (-rx, k * ry)
        elif i == 2:
            c1, c2 = (-rx, -k * ry), (-k * rx, -ry)
        else:
            c1, c2 = (k * rx, -ry), (rx, -k * ry)
        segs.append((tr(x0, y0), tr(*c1), tr(*c2), tr(x3, y3)))
    if reverse:
        segs = [(s[3], s[2], s[1], s[0]) for s in reversed(segs)]
    return segs


# ---------------------------------------------------------------- the glyph

# Head loop (ellipse ring with an open counter).
HEAD = dict(cx=668, cy=522, rx=104, ry=92, rot=-14)
COUNTER = dict(cx=676, cy=515, rx=46, ry=33, rot=-14)

# Bowl centre line: from the right side of the head, down along the
# baseline to the left, then up into a short tail.
BOWL = [
    ((730, 556), (768, 622), (722, 668), (636, 672)),
    ((636, 672), (520, 676), (396, 682), (322, 644)),
    ((322, 644), (262, 612), (238, 548), (252, 470)),
]
W_MAX = 104  # pen width for sideways strokes
W_MIN = 44  # pen width for up/down strokes

# Sparkle (the dot of ف).
SPARK = dict(cx=664, cy=322, r=80, waist=0.17)


def _bowl_outline(samples_per_seg=48):
    pts = []
    for seg in BOWL:
        for i in range(samples_per_seg + (1 if seg is BOWL[-1] else 0)):
            pts.append(_cubic(*seg, i / samples_per_seg))
    # arc length
    s = [0.0]
    for a, b in zip(pts, pts[1:]):
        s.append(s[-1] + math.dist(a, b))
    total = s[-1]
    left, right = [], []
    for i, p in enumerate(pts):
        a = pts[max(i - 1, 0)]
        b = pts[min(i + 1, len(pts) - 1)]
        dx, dy = b[0] - a[0], b[1] - a[1]
        ln = math.hypot(dx, dy) or 1
        dx, dy = dx / ln, dy / ln
        u = s[i] / total
        horiz = abs(dx)  # 1 = sideways stroke, 0 = vertical
        w = W_MIN + (W_MAX - W_MIN) * horiz**1.6
        if u > 0.80:  # tail tapers
            w *= 1 - 0.42 * ((u - 0.80) / 0.20) ** 1.3
        nx, ny = -dy, dx
        left.append((p[0] + nx * w / 2, p[1] + ny * w / 2))
        right.append((p[0] - nx * w / 2, p[1] - ny * w / 2))
    tail = _round_cap(pts[-1], pts[-2], left[-1], right[-1])
    head = _round_cap(pts[0], pts[1], right[0], left[0])
    return left + tail + list(reversed(right)) + head


def _round_cap(tip, prev, from_pt, to_pt, steps=12):
    """Half circle from from_pt to to_pt around tip, bulging away from prev."""
    r = math.dist(from_pt, to_pt) / 2
    a0 = math.atan2(from_pt[1] - tip[1], from_pt[0] - tip[0])
    for sign in (-1, 1):
        cap = [
            (tip[0] + r * math.cos(a0 + sign * math.pi * k / steps), tip[1] + r * math.sin(a0 + sign * math.pi * k / steps))
            for k in range(1, steps)
        ]
        mid = cap[len(cap) // 2]
        if (mid[0] - tip[0]) * (tip[0] - prev[0]) + (mid[1] - tip[1]) * (tip[1] - prev[1]) > 0:
            return cap
    return cap


def _sparkle_points(cx, cy, r, waist):
    """4-point star: list of cubic segments (concave sides)."""
    tips = [(cx, cy - r), (cx + r, cy), (cx, cy + r), (cx - r, cy)]
    w = r * waist
    segs = []
    for i in range(4):
        a = tips[i]
        b = tips[(i + 1) % 4]
        # control points pulled toward the centre for a pinched waist
        c1 = (cx + (a[0] - cx) * 0.25 + (b[0] - cx) * 0.0 + _sgn(b[0] - cx) * w * 0.4,
              cy + (a[1] - cy) * 0.25 + _sgn(b[1] - cy) * w * 0.4)
        c2 = (cx + (b[0] - cx) * 0.25 + _sgn(a[0] - cx) * w * 0.4,
              cy + (b[1] - cy) * 0.25 + _sgn(a[1] - cy) * w * 0.4)
        segs.append((a, c1, c2, b))
    return segs


def _sgn(v):
    return (v > 0) - (v < 0)


# ---------------------------------------------------------------- placement


class Xf:
    """glyph units -> canvas units."""

    def __init__(self, scale, dx, dy):
        self.s, self.dx, self.dy = scale, dx, dy

    def __call__(self, p):
        return (p[0] * self.s + self.dx, p[1] * self.s + self.dy)


def glyph_bounds():
    pts = _bowl_outline()
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    for e in (HEAD,):
        xs += [e["cx"] - e["rx"] - 4, e["cx"] + e["rx"] + 4]
        ys += [e["cy"] - e["ry"] - 4, e["cy"] + e["ry"] + 4]
    xs += [SPARK["cx"] - SPARK["r"], SPARK["cx"] + SPARK["r"]]
    ys += [SPARK["cy"] - SPARK["r"]]
    return min(xs), min(ys), max(xs), max(ys)


def place(box_cx, box_cy, box_size):
    """Xf that fits the whole mark (letter + sparkle) in a square box."""
    x0, y0, x1, y1 = glyph_bounds()
    s = box_size / max(x1 - x0, y1 - y0)
    return Xf(s, box_cx - (x0 + x1) / 2 * s, box_cy - (y0 + y1) / 2 * s)


def _f(v):
    t = f"{v:.2f}".rstrip("0").rstrip(".")
    return "0" if t in ("-0", "") else t


def _pt(p):
    return f"{_f(p[0])},{_f(p[1])}"


def _cubics_d(segs, xf):
    d = [f"M{_pt(xf(segs[0][0]))}"]
    for _, c1, c2, p3 in segs:
        d.append(f"C{_pt(xf(c1))} {_pt(xf(c2))} {_pt(xf(p3))}")
    d.append("Z")
    return "".join(d)


def letter_d(xf):
    """Path data of the letter (head ring + bowl). Use fill-rule evenodd."""
    head = _cubics_d(_ellipse_cubics(**{k: HEAD[k] for k in ("cx", "cy", "rx", "ry")}, rot_deg=HEAD["rot"]), xf)
    counter = _cubics_d(
        _ellipse_cubics(**{k: COUNTER[k] for k in ("cx", "cy", "rx", "ry")}, rot_deg=COUNTER["rot"], reverse=True), xf
    )
    pts = [xf(p) for p in _bowl_outline()]
    bowl = f"M{_pt(pts[0])}" + "".join(f"L{_pt(p)}" for p in pts[1:]) + "Z"
    return head + counter, bowl


def sparkle_d(xf, scale=1.0):
    s = SPARK
    return _cubics_d(_sparkle_points(s["cx"], s["cy"], s["r"] * scale, s["waist"]), xf)


def sparkle_center(xf):
    return xf((SPARK["cx"], SPARK["cy"]))


def rounded_rect_d(x, y, w, h, r):
    k = 0.5522847498 * r
    return (
        f"M{_pt((x + r, y))}L{_pt((x + w - r, y))}"
        f"C{_pt((x + w - r + k, y))} {_pt((x + w, y + r - k))} {_pt((x + w, y + r))}"
        f"L{_pt((x + w, y + h - r))}"
        f"C{_pt((x + w, y + h - r + k))} {_pt((x + w - r + k, y + h))} {_pt((x + w - r, y + h))}"
        f"L{_pt((x + r, y + h))}"
        f"C{_pt((x + r - k, y + h))} {_pt((x, y + h - r + k))} {_pt((x, y + h - r))}"
        f"L{_pt((x, y + r))}"
        f"C{_pt((x, y + r - k))} {_pt((x + r - k, y))} {_pt((x + r, y))}Z"
    )


def frame_ring_d(x, y, w, h, r, t):
    """Rounded-square ring of thickness t (outer box given). evenodd."""
    return rounded_rect_d(x, y, w, h, r) + rounded_rect_d(x + t, y + t, w - 2 * t, h - 2 * t, max(r - t, 0))
