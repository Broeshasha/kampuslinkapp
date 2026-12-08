"""Makes the store pictures Play-ready and checks them.

- Every PNG under store/play/screenshots/<lang>/ and store/play/feature_graphic/ is saved again as a 24-bit PNG
  with NO alpha (Play rule for screenshots and the feature graphic); transparent pixels become navy #14213D.
- Checks: screenshots 1080x1920, 8 per language (ar, fr, en); feature graphics 1024x500, one per language.
- Prints a table and exits 1 if anything is wrong.

    python tools/store/finish_images.py
"""
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
PLAY = ROOT / 'store' / 'play'
NAVY = (0x14, 0x21, 0x3D)
LANGS = ('ar', 'fr', 'en')


def flatten(p: Path) -> Image.Image:
    im = Image.open(p)
    if im.mode != 'RGB':
        im = im.convert('RGBA')
        bg = Image.new('RGB', im.size, NAVY)
        bg.paste(im, mask=im.getchannel('A'))
        im = bg
        im.save(p, 'PNG', optimize=True)
    return Image.open(p)


def main() -> int:
    bad = []
    rows = []
    for lang in LANGS:
        files = sorted((PLAY / 'screenshots' / lang).glob('*.png'))
        if len(files) != 8:
            bad.append(f'screenshots/{lang}: {len(files)} files, want 8')
        for f in files:
            im = flatten(f)
            ok = im.size == (1080, 1920) and im.mode == 'RGB'
            rows.append((f.relative_to(PLAY).as_posix(), im.size, im.mode, f.stat().st_size, ok))
            if not ok:
                bad.append(f'{f.name}: {im.size} {im.mode}')
    graphics = sorted((PLAY / 'feature_graphic').glob('*.png'))
    if len(graphics) != 3:
        bad.append(f'feature_graphic: {len(graphics)} files, want 3')
    for f in graphics:
        im = flatten(f)
        ok = im.size == (1024, 500) and im.mode == 'RGB'
        rows.append((f.relative_to(PLAY).as_posix(), im.size, im.mode, f.stat().st_size, ok))
        if not ok:
            bad.append(f'{f.name}: {im.size} {im.mode}')
    for name, size, mode, n, ok in rows:
        print(f'{"OK " if ok else "BAD"} {name:45} {size[0]}x{size[1]} {mode} {n // 1024} KB')
    if bad:
        print('PROBLEMS:\n  ' + '\n  '.join(bad))
        return 1
    print(f'All {len(rows)} pictures OK (no alpha, right sizes).')
    return 0


if __name__ == '__main__':
    sys.exit(main())
