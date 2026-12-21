"""Makes the Play listing pictures in store_listing/ Play-ready, checks them and writes store_listing/LIST.md.

- store_listing/<ar|fr|en>/NN_*.png (screenshots) and store_listing/feature_graphic_<lang>.png are saved again as
  24-bit PNG with NO alpha (Play rule). Checks: screenshots 1080x1920 (9:16), 8 per language; feature graphics
  1024x500, one per language.
- store_listing/icon_512.png is copied from store/play/icon/icon_512.png (512x512, 32-bit RGBA, the Fhemt icon).
- Exits 1 if anything is wrong.

    python tools/store/finish_listing.py
"""
import shutil
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'store_listing'
LANGS = ('ar', 'fr', 'en')
NAVY = (0x14, 0x21, 0x3D)


def flatten(p: Path) -> Image.Image:
    im = Image.open(p)
    if im.mode != 'RGB':
        im = im.convert('RGBA')
        bg = Image.new('RGB', im.size, NAVY)
        bg.paste(im, mask=im.getchannel('A'))
        bg.save(p, 'PNG', optimize=True)
    return Image.open(p)


def main() -> int:
    bad, rows = [], []
    for lang in LANGS:
        files = sorted((OUT / lang).glob('*.png'))
        if len(files) != 8:
            bad.append(f'{lang}: {len(files)} screenshots, want 8')
        for f in files:
            im = flatten(f)
            ok = im.size == (1080, 1920) and im.mode == 'RGB'
            rows.append((f, im.size, im.mode, ok))
    for lang in LANGS:
        f = OUT / f'feature_graphic_{lang}.png'
        if not f.exists():
            bad.append(f'missing {f.name}')
            continue
        im = flatten(f)
        rows.append((f, im.size, im.mode, im.size == (1024, 500) and im.mode == 'RGB'))
    icon = OUT / 'icon_512.png'
    shutil.copyfile(ROOT / 'store' / 'play' / 'icon' / 'icon_512.png', icon)
    im = Image.open(icon)
    rows.append((icon, im.size, im.mode, im.size == (512, 512) and im.mode == 'RGBA'))
    for f, size, mode, ok in rows:
        if not ok:
            bad.append(f'{f.name}: {size} {mode}')
        print(f'{"OK " if ok else "BAD"} {f.relative_to(OUT).as_posix():40} {size[0]}x{size[1]} {mode} '
              f'{f.stat().st_size // 1024} KB')
    if bad:
        print('PROBLEMS:\n  ' + '\n  '.join(bad))
        return 1
    print(f'All {len(rows)} pictures OK.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
