"""Counts the characters of the Play listing and release notes (Play limits: title 30, short description 80,
full description 4000, release notes 500 per language). Exits 1 if one is too long.

    python tools/store/count_listing.py
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PLAY = ROOT / 'store' / 'play'
LIMITS = {'title': 30, 'short': 80, 'full': 4000}


def sections(text: str) -> dict[str, str]:
    out, key = {}, None
    for line in text.splitlines():
        m = re.fullmatch(r'\[(\w+)\]', line.strip())
        if m:
            key = m.group(1)
            out[key] = []
        elif key:
            out[key].append(line)
    return {k: '\n'.join(v).strip() for k, v in out.items()}


def main() -> int:
    bad = 0
    print(f'{"file":22} {"part":6} {"chars":>5} / limit')
    for lang in ('ar', 'fr', 'en'):
        s = sections((PLAY / 'listing' / f'{lang}.txt').read_text(encoding='utf-8'))
        for part, limit in LIMITS.items():
            n = len(s.get(part, ''))
            flag = 'OK' if 0 < n <= limit else 'TOO LONG' if n else 'MISSING'
            bad += flag != 'OK'
            print(f'listing/{lang}.txt{"":7} {part:6} {n:5} / {limit}  {flag}')
    tagged = []
    for lang in ('ar', 'fr', 'en'):
        notes = (PLAY / 'release_notes' / f'{lang}.txt').read_text(encoding='utf-8').strip()
        n = len(notes)
        flag = 'OK' if 0 < n <= 500 else 'TOO LONG'
        bad += flag != 'OK'
        print(f'release_notes/{lang}.txt notes  {n:5} / 500  {flag}')
        tagged.append(f'<{lang}>\n{notes}\n</{lang}>')
    # the one block Play Console takes in "Release notes" (all languages at once)
    (PLAY / 'release_notes' / 'ALL_FOR_PLAY_CONSOLE.txt').write_text('\n'.join(tagged) + '\n', encoding='utf-8')
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
