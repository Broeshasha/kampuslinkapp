#!/usr/bin/env python3
"""One-time tool (run by a person, not by the weekly job): freezes the weekly articles in queue.json.

  python tools/site/make_queue.py C:/kampuslink-content

Texts: ONLY the public lesson files every phone downloads (files.kampus-link.com/v2/brain/: skill ideas, worked examples,
common mistakes, all written and checked for the app). Which skills belong to which open module: the content folder,
read only. Never exam papers, never 3028, never literary texts, only modules of the open streams (SE, M, TM).
An example that names a bac session is left out. A text that cannot be shown correctly drops that skill.
"""
import json
import re
import sys
import urllib.request
from itertools import zip_longest
from pathlib import Path

from mathtext import MathError, fmt

HERE = Path(__file__).resolve().parent
CDN = 'https://files.kampus-link.com/v2/brain/'
LANGS = ('ar', 'fr')
# subject -> (module, chapter, streams that study it). Not here: the 3 chapters used by hand-written articles.
PLAN = {
    'math': [(3004, 1, 'SE M TM'), (3004, 2, 'SE M TM'), (3014, 7, 'M TM'), (3004, 3, 'SE M TM'), (3004, 5, 'SE M TM'),
             (3014, 8, 'M TM'), (3004, 6, 'SE M TM')],
    'svt': [(3001, 1, 'SE'), (3001, 2, 'SE M'), (3001, 3, 'SE'), (3001, 4, 'SE'), (3001, 5, 'SE'), (3001, 6, 'SE'), (3001, 7, 'SE'),
            (3001, 9, 'SE')],
    'phy': [(3002, 1, 'SE M TM'), (3002, 3, 'SE M TM'), (3002, 4, 'SE M TM'), (3002, 5, 'SE')],
    'chem': [(3003, 1, 'SE M TM'), (3003, 2, 'SE M TM'), (3003, 3, 'SE M TM'), (3013, 4, 'M TM')],
    'philo': [(3006, 5, 'SE M TM'), (3006, 7, 'SE M'), (3006, 8, 'SE M'), (3006, 9, 'SE M')],
}
YEAR = re.compile(r'(?<!\d)20[012]\d(?!\d)|onefd|onec|بكالوريا|\bbac\b', re.I)


def get(path):
    with urllib.request.urlopen(urllib.request.Request(CDN + path, headers={'user-agent': 'fhemt-site'}), timeout=60) as r:
        return json.loads(r.read().decode('utf-8'))


def two(d):
    """{ar, fr} of a text, checked: both languages there and both can be shown."""
    out = {}
    for lang in LANGS:
        t = (d or {}).get(lang) if isinstance(d, dict) else None
        if not t or not t.strip():
            raise MathError('text missing')
        fmt(t, lang)
        out[lang] = t.strip()
    return out


def skill(sid, s, mistakes):
    w = s['worked_example']
    ex = {'problem': two(w['problem']), 'steps': [two(x) for x in w['steps']], 'answer': two(w['answer'])}
    out = {'id': sid, 'title': two(s['short_title']), 'idea': two(s['key_idea']), 'hint': two(s['hint']),
           'example': None if YEAR.search(json.dumps(ex, ensure_ascii=False)) else ex, 'mistakes': []}
    for m in mistakes:
        try:
            if m['skill_id'] == sid and not YEAR.search(json.dumps([m['text'], m['fix']], ensure_ascii=False)):
                out['mistakes'].append({'wrong': two(m['text']), 'fix': two(m['fix'])})
        except MathError:
            pass
    return out


def main(content):
    ladders = {s: get(f'{s}/ladder.json')['skills'] for s in PLAN}
    lists = {}
    for s, chapters in PLAN.items():
        mistakes = get(f'misconceptions/{s}.json')['misconceptions']
        lists[s] = []
        for module, ch, streams in chapters:
            f = Path(content) / f'v2/skills/{module}/chapter_{ch:02d}.json'
            d = json.loads(f.read_text(encoding='utf-8'))
            good = []
            for x in d['skills']:
                try:
                    good.append(skill(x['skill_id'], ladders[s][x['skill_id']], mistakes))
                except (MathError, KeyError) as err:
                    print(f'left out {x["skill_id"]}: {err}')
            cut = (len(good) + 1) // 2 if len(good) >= 10 else len(good)
            parts = [p for p in (good[:cut], good[cut:]) if p]
            for i, part in enumerate(parts, 1):
                if sum(1 for x in part if x['example']) < 4 or sum(len(x['mistakes']) for x in part) < 3:
                    print(f'chapter left out: {module} {ch} part {i}')
                    continue
                lists[s].append({'id': f'{s}-{module}-{ch:02d}' + (f'-{i}' if len(parts) > 1 else ''), 'subject': s,
                                 'streams': streams.split(), 'part': i if len(parts) > 1 else 0,
                                 'title': two(d['chapter_short_title']), 'skills': part})
    queue = [x for row in zip_longest(*lists.values()) for x in row if x]  # subjects take turns
    freq = {}
    for key, s, module in [('SE-svt', 'svt', 3001), ('M-svt', 'svt', 3011), ('SE-math', 'math', 3004), ('M-math', 'math', 3014),
                           ('TM-math', 'math', 3014), ('phy', 'phy', 3012), ('chem', 'chem', 3013)]:
        name = {x['skill_id']: x['name'] for f in sorted((Path(content) / f'v2/skills/{module}').glob('*.json'))
                for x in json.loads(f.read_text(encoding='utf-8')).get('skills', [])}
        rows = [(len(v['years']), v['count'], k) for k, v in get(f'{s}/bac_frequency.json')['skills'].items()
                if k in name and v.get('years') and max(v['years']) >= 2024]
        freq[key] = [{'id': k, 'years': n, 'name': two(name[k])} for n, _, k in sorted(rows, reverse=True)[:7]]
    (HERE / 'queue.json').write_text(json.dumps({'note': 'Made by make_queue.py from the public lesson files. Do not edit by hand.',
                                                 'freq': freq, 'articles': queue}, ensure_ascii=False, indent=1) + '\n',
                                     encoding='utf-8', newline='\n')
    print(len(queue), 'articles:', *[a['id'] for a in queue])


if __name__ == '__main__':
    main(sys.argv[1])
