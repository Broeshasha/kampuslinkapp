"""Copies a little REAL content (physics 3002, as the CDN ships it) into test_store/fixtures/ for the store
screenshots: the 23 lesson titles of the module (lessons 500 + 501 in full, the others title only) and the first
exercise of mock exam 73 (a real bac 2025 exercise with its solution steps).

Source: the content pipeline's CDN output (C:\\kampuslink-content\\_cdn_out). Run once; the fixtures are committed,
so make_screenshots.ps1 does not need the content folder.

    python tools/store/make_fixtures.py [--cdn C:/kampuslink-content/_cdn_out/v1]
"""
import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'test_store' / 'fixtures'


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument('--cdn', default='C:/kampuslink-content/_cdn_out/v1')
    a = ap.parse_args()
    cdn = Path(a.cdn)
    mdir = sorted(p for p in (cdn / 'm' / '3002').iterdir() if p.is_dir())[-1]
    m = json.loads((mdir / 'manifest.json').read_text(encoding='utf-8'))

    def blob(path: str) -> dict:
        return json.loads((cdn / path.removeprefix('v1/')).read_text(encoding='utf-8'))

    lessons = []
    for l in m['lessons']:
        if l['id'] in (500, 501):
            full = blob(l['path'])
            lessons.append({k: full[k] for k in ('id', 'position', 'source_lang', 'unit', 'i18n', 'cards',
                                                  'questions') if k in full})
        else:
            lessons.append({'id': l['id'], 'position': l['position'], 'source_lang': 'ar', 'unit': l['unit'],
                            'i18n': {lg: {'title': t, 'blocks': []} for lg, t in l['titles'].items()},
                            'cards': [], 'questions': []})
    bundle = {'module': {'id': 3002, 'name': 'العلوم الفيزيائية', 'academic_year': '3AS'}, 'version': 1,
              'languages': ['ar', 'en'], 'lessons': lessons, 'sets': [], 'resources': [], 'glossary': []}
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / 'physics_3002_bundle.json').write_text(json.dumps(bundle, ensure_ascii=False), encoding='utf-8')

    ex = next(e for e in m['exams'] if e['id'] == 73)
    paper = blob(ex['path'])
    paper['exercises'] = paper['exercises'][:1]
    header = {k: ex[k] for k in ('id', 'rev', 'title', 'duration_min', 'position', 'total_points')}
    (OUT / 'physics_exam_73.json').write_text(json.dumps({'header': header, 'paper': paper}, ensure_ascii=False),
                                              encoding='utf-8')
    e = paper['exercises'][0]
    print(f'{len(lessons)} lessons; exam {paper["title"]["en"]}: {e["title"]["en"]} parts '
          f'{[p["id"] for p in e["parts"]]}')


if __name__ == '__main__':
    main()
