#!/usr/bin/env python3
"""Question pools of new-type (V2) subjects for the Daily 5 picker (founder, 26 Dec 2026: Daily 5 = every subject of the stream).

V2 lessons are not on the CDN in the old format, so TM maths, TM philosophy and technology were never picked. This makes, from
saved chapter files (one <module>_<chapter>.json.gz per chapter, the answer of _content_v2_chapter), a small set per module:
  v1/daily5/pools/<module>/manifest.json   lessons + pool, same keys as a module manifest
  v1/daily5/pools/<module>/<hash>.json     the texts (questions + cards) and the pool entries
Only texts every student of the stream already gets. No database access here.
  python tools/daily5/make_v2_pools.py --chapters DIR --duel-pool C:/kampuslink-content/tools --out _pools 3015 3020
"""
import argparse, glob, gzip, hashlib, json, os, sys


HIDDEN = {3028}  # Islamic sciences (founder, 26 Dec 2026): pool files are public, so none before the founder opens it


def langs_of(i18n):
    """ar + en; the French subject has no Arabic text: fr + en."""
    return ('fr', 'en') if (i18n or {}).get('fr') and not i18n.get('ar') else ('ar', 'en')


def slim(i18n, keys):
    langs = langs_of(i18n)
    return {l: {k: t[k] for k in keys if t.get(k)} for l, t in (i18n or {}).items() if l in langs and isinstance(t, dict)}


def build(module, folder, build_pools):
    files = sorted(glob.glob(os.path.join(folder, f'{module}_chapter_*.json.gz')))
    lessons = []
    for f in files:
        with gzip.open(f, 'rt', encoding='utf-8') as h:
            lessons += [l for l in json.load(h).get('lessons') or [] if l.get('state', 'v2') == 'v2']
    if not lessons:
        raise SystemExit(f'{module}: no chapter files')
    pools = build_pools({'lessons': [dict(l) for l in lessons]})
    entries = [e for ch in sorted(pools) for e in pools[ch]]
    blob = {'questions': [{'id': q['id'], 'correct_index': q['correct_index'], 'figure': q.get('figure'), 'option_figures': q.get('option_figures'),
                           'i18n': slim(q['i18n'], ('prompt', 'options', 'explanation'))} for l in lessons for q in l.get('questions') or []],
            'cards': [{'id': c['id'], 'lesson_id': l['id'], 'figure': c.get('figure'), 'i18n': slim(c['i18n'], ('front', 'back'))}
                      for l in lessons for c in l.get('cards') or []],
            'entries': entries}
    text = json.dumps(blob, ensure_ascii=False, separators=(',', ':'), sort_keys=True)
    path = f'v1/daily5/pools/{module}/{hashlib.sha256(text.encode()).hexdigest()[:16]}.json'
    man = {'lessons': [{'id': l['id'], 'path': path, 'titles': {g: t.get('title') for g, t in l['i18n'].items() if g in langs_of(l['i18n'])}} for l in lessons],
           'duels': [{'chapter_ref': ch, 'path': path} for ch in sorted(pools)]}
    return path, text, man, entries


def main():
    a = argparse.ArgumentParser(); a.add_argument('modules', nargs='+', type=int)
    for k in ('--chapters', '--duel-pool', '--out'): a.add_argument(k, required=True)
    a = a.parse_args(); sys.path.insert(0, a.duel_pool)
    if HIDDEN & set(a.modules):
        raise SystemExit(f'REFUSED: {sorted(HIDDEN & set(a.modules))} is hidden, its questions must not become public')
    from duel_pool import build_pools
    for m in a.modules:
        path, text, man, entries = build(m, a.chapters, build_pools)
        for p, t in ((path, text), (f'v1/daily5/pools/{m}/manifest.json', json.dumps(man, ensure_ascii=False))):
            f = os.path.join(a.out, p); os.makedirs(os.path.dirname(f), exist_ok=True); open(f, 'w', encoding='utf-8', newline='\n').write(t)
        kinds = {}
        for e in entries:
            if e.get('duel_ok'): kinds[e['kind']] = kinds.get(e['kind'], 0) + 1
        print(m, 'lessons', len(man['lessons']), 'usable', kinds, 'KB', len(text.encode()) // 1024)


if __name__ == '__main__':
    main()
