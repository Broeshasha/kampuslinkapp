"""The "Building Fhemt - Week N" chart: public numbers only (the snapshot's history), Fhemt colours (navy + amber Spark).
SVG always (stdlib); PNG too when Pillow is installed (the workflow installs it; LinkedIn and Telegram need PNG).
Up to 3 numbers, one panel each, last 12 weeks. No number is invented: bars are exactly the snapshot's values."""
from __future__ import annotations

import html
from pathlib import Path

NAVY, SPARK, WHITE, SOFT = '#14213D', '#FFB703', '#FFFFFF', '#A2B6F2'
W, H = 1200, 628  # LinkedIn / Open Graph size


def series(snap: dict, max_numbers: int = 3, weeks: int = 12) -> list[dict]:
    out = []
    for n in snap['numbers'][:max_numbers]:
        pts = sorted({h['week_start']: h['value'] for h in snap['history'] if h['id'] == n['id']}.items())
        if snap.get('week_start'):
            pts = [p for p in pts if p[0] != snap['week_start']] + [(snap['week_start'], n['value'])]
        out.append({'label': n['label'], 'unit': n['unit'], 'points': pts[-weeks:]})
    return [s for s in out if s['points']]


def _fmt(v, unit='') -> str:
    if not isinstance(v, (int, float)):
        return str(v) + unit  # "<10": Eagle Eye never gives small exact counts
    v = int(v) if float(v).is_integer() else round(v, 1)
    return f'{v:,}'.replace(',', ' ') + unit


def _layout(n_panels: int):
    pad, top = 40, 120
    pw = (W - pad * (n_panels + 1)) / max(1, n_panels)
    return [(pad + i * (pw + pad), top, pw, H - top - 70) for i in range(n_panels)]


def svg(snap: dict, week: int) -> str:
    ss = series(snap)
    e = html.escape
    parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">',
             f'<rect width="{W}" height="{H}" fill="{NAVY}"/>',
             f'<path d="M60,30C61.6,48 66,52.4 84,54C66,55.6 61.6,60 60,78C58.4,60 54,55.6 36,54C54,52.4 58.4,48 60,30Z" fill="{SPARK}"/>',
             f'<text x="100" y="66" font-family="DejaVu Sans,Arial,sans-serif" font-size="36" font-weight="700" fill="{WHITE}">'
             f'Building Fhemt · Week {week}</text>']
    for (x, y, w, h), s in zip(_layout(len(ss)), ss):
        vals = [v for _, v in s['points']]
        top = max([v for v in vals if isinstance(v, (int, float))] or [1]) or 1
        bw = w / len(vals)
        parts.append(f'<text x="{x:.0f}" y="{y - 14:.0f}" font-family="DejaVu Sans,Arial,sans-serif" font-size="22" '
                     f'fill="{SOFT}">{e(s["label"][:40])}</text>')
        for i, (wk, v) in enumerate(s['points']):
            bh = (h - 40) * v / top if isinstance(v, (int, float)) and top > 0 else 0
            last = i == len(vals) - 1
            parts.append(f'<rect x="{x + i * bw + bw * 0.15:.1f}" y="{y + h - 30 - bh:.1f}" width="{bw * 0.7:.1f}" '
                         f'height="{max(bh, 1):.1f}" rx="4" fill="{SPARK if last else SOFT}" opacity="{1 if last else 0.55}"/>')
        parts.append(f'<text x="{x + w:.0f}" y="{y + h + 20:.0f}" text-anchor="end" font-family="DejaVu Sans,Arial,sans-serif" '
                     f'font-size="30" font-weight="700" fill="{SPARK}">{e(_fmt(vals[-1], s["unit"]))}</text>')
    if not ss:
        parts.append(f'<text x="100" y="330" font-family="DejaVu Sans,Arial,sans-serif" font-size="28" fill="{SOFT}">'
                     'No public numbers this week.</text>')
    parts.append(f'<text x="{W - 40}" y="{H - 24}" text-anchor="end" font-family="DejaVu Sans,Arial,sans-serif" '
                 f'font-size="20" fill="{SOFT}">fhemt · فهمت</text></svg>')
    return '\n'.join(parts) + '\n'


def png(snap: dict, week: int) -> bytes | None:
    try:
        from PIL import Image, ImageDraw, ImageFont
    except ImportError:
        return None
    import io

    def font(size, bold=False):
        for p in (f'/usr/share/fonts/truetype/dejavu/DejaVuSans{"-Bold" if bold else ""}.ttf',
                  f'C:/Windows/Fonts/{"arialbd" if bold else "arial"}.ttf'):
            if Path(p).exists():
                return ImageFont.truetype(p, size)
        return ImageFont.load_default()

    img = Image.new('RGB', (W, H), NAVY)
    d = ImageDraw.Draw(img)
    star = [(60, 30), (64, 50), (84, 54), (64, 58), (60, 78), (56, 58), (36, 54), (56, 50)]
    d.polygon(star, fill=SPARK)
    d.text((100, 34), f'Building Fhemt · Week {week}', font=font(36, True), fill=WHITE)
    ss = series(snap)
    for (x, y, w, h), s in zip(_layout(len(ss)), ss):
        vals = [v for _, v in s['points']]
        top = max([v for v in vals if isinstance(v, (int, float))] or [1]) or 1
        bw = w / len(vals)
        d.text((x, y - 40), s['label'][:40], font=font(22), fill=SOFT)
        for i, v in enumerate(vals):
            bh = (h - 40) * v / top if isinstance(v, (int, float)) and top > 0 else 0
            last = i == len(vals) - 1
            x0 = x + i * bw + bw * 0.15
            d.rounded_rectangle([x0, y + h - 30 - max(bh, 1), x0 + bw * 0.7, y + h - 30], radius=4,
                                fill=SPARK if last else '#4A5A86')
        txt = _fmt(vals[-1], s['unit'])
        f = font(30, True)
        d.text((x + w - d.textlength(txt, font=f), y + h - 12), txt, font=f, fill=SPARK)
    if not ss:
        d.text((100, 300), 'No public numbers this week.', font=font(28), fill=SOFT)
    f = font(20)
    d.text((W - 40 - d.textlength('fhemt', font=f), H - 44), 'fhemt', font=f, fill=SOFT)
    buf = io.BytesIO()
    img.save(buf, 'PNG', optimize=True)
    return buf.getvalue()
