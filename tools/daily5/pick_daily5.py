#!/usr/bin/env python3
"""Daily 5 picker: writes /v1/daily5/<stream>/<YYYY-MM-DD>.json for the next
60 days from the reviewed duel pools in each module's CDN manifest, and the
first match file /v1/starter/<stream>.json (5 easy questions, PLAN_1.5.0).

Run weekly by GitHub Actions (.github/workflows/daily5.yml) and by hand:

  # dry run on the content repo's local CDN copy (no network):
  python tools/daily5/pick_daily5.py --sources-json tools/daily5/sources_local.json \
      --local-cdn C:/kampuslink-content/_cdn_out --out _daily5_out
  # real run (CI): sources from Supabase (anon key), files from the CDN:
  python tools/daily5/pick_daily5.py --out _daily5_out

Rules (founder, 1 Dec 2026):
- same 5 questions for everyone in a stream on a day; a day already
  published is never rewritten;
- subjects weighted by bac coefficient; at most 2 questions per subject a day;
- mix 2 recall + 2 short_calc + 1 concept; Friday and Saturday: 1 boss
  instead of the concept (fallback: a level-3 short_calc, then a concept);
- no repeat within 42 days; if a pool runs out, the oldest used first;
- follow the yearly progression (chapter order by month) when chapters are
  tagged; deterministic seed (stream + day);
- automatic checks; a failing question is swapped from the pool and logged.
Output text: ar + en (bac modules carry these two); "bac" year only when
the item really has a source exam year.
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import math
import os
import random
import re
import sys
import urllib.request
from pathlib import Path

CDN = 'https://files.kampus-link.com/'
SCHEMA = 1
DAYS = 60
NO_REPEAT_DAYS = 42
KINDS = ('recall', 'short_calc', 'concept', 'boss')
MAX_PROMPT = 320
MAX_OPTION = 120
MAX_SOLUTION = 600
MAX_TOTAL = 1100  # prompt + options + solution: fits the 360x780 game screen
WEEKEND = (4, 5)  # Friday, Saturday (Monday = 0)


# ----------------------------------------------------------------- I/O


class Fetcher:
    """Reads v1/... files from a local CDN copy or from the public CDN."""

    def __init__(self, local: str | None, base: str = CDN):
        self.local = Path(local) if local else None
        self.base = base
        self.cache: dict[str, object] = {}

    def prefetch(self, paths) -> None:
        """Fetches many files in parallel (the CDN is far from GitHub and
        from Algeria; one by one takes minutes)."""
        from concurrent.futures import ThreadPoolExecutor
        todo = [p for p in dict.fromkeys(paths) if p and p not in self.cache]
        if not todo or self.local:
            return
        with ThreadPoolExecutor(max_workers=12) as ex:
            list(ex.map(lambda p: self.json(p, optional=True), todo))

    def json(self, path: str, optional: bool = False):
        if path in self.cache:
            return self.cache[path]
        try:
            if self.local:
                p = self.local / path
                if not p.exists():
                    if optional:
                        return None
                    raise FileNotFoundError(p)
                data = json.loads(p.read_text(encoding='utf-8'))
            else:
                req = urllib.request.Request(self.base + path, headers={'User-Agent': 'fhemt-daily5'})
                with urllib.request.urlopen(req, timeout=30) as r:
                    data = json.loads(r.read().decode('utf-8'))
        except Exception:
            if optional:
                return None
            raise
        self.cache[path] = data
        return data


def supabase_headers(key: str) -> dict:
    """Supabase key migration (9 Dec): the new keys (sb_publishable_ / sb_secret_) are not JWTs, so they go in
    `apikey` only. A legacy JWT key (starts with eyJ) is also sent as Bearer, as before."""
    h = {'apikey': key, 'Content-Type': 'application/json'}
    if key.startswith('eyJ'):
        h['Authorization'] = 'Bearer ' + key
    return h


def load_sources(args) -> dict:
    if args.sources_json:
        return json.loads(Path(args.sources_json).read_text(encoding='utf-8'))
    url = os.environ['SUPABASE_URL'].rstrip('/') + '/rest/v1/rpc/daily5_sources'
    key = os.environ['SUPABASE_ANON_KEY']
    req = urllib.request.Request(
        url, data=b'{}', method='POST',
        headers=supabase_headers(key))
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.loads(r.read().decode('utf-8'))


def add_extra(sources: dict, extra: dict) -> dict:
    """The answer of daily5_sources() + extra_sources.json: missing subjects, and one stream per TM technology option."""
    streams = {s: [dict(m) for m in ms] for s, ms in {**(extra.get('streams') or {}), **(sources.get('streams') or {})}.items()}
    known = {m['module_id']: m['cdn_path'] for ms in streams.values() for m in ms if m.get('cdn_path')}

    def ready(m: dict) -> dict | None:
        path = m.get('cdn_path') or known.get(m['module_id'])
        return dict(m, cdn_path=path) if path else None

    for s, ms in (extra.get('add') or {}).items():
        if s in streams:
            have = {m['module_id'] for m in streams[s]}
            streams[s] += [x for x in map(ready, ms) if x and x['module_id'] not in have]
    for s, coefs in (extra.get('coef') or {}).items():
        for m in streams.get(s, []):
            m['coef'] = coefs.get(m['subject'], m.get('coef'))
    for s, ms in (extra.get('variants') or {}).items():
        for m in ms:
            if s in streams and ready(m):
                streams[f"{s}-{m['module_id']}"] = [dict(x) for x in streams[s]] + [ready(m)]
    return dict(sources, streams=streams)


# ----------------------------------------------------------------- pool


def chapter_no(ref: str | None) -> int | None:
    m = re.search(r'(\d+)$', ref or '')
    return int(m.group(1)) if m else None


def langs_of(i18n: dict | None) -> tuple[str, str]:
    """The two texts of a question: ar + en; the French subject has no Arabic text: fr + en (the app falls back to fr)."""
    return ('fr', 'en') if (i18n or {}).get('fr') and not (i18n or {}).get('ar') else ('ar', 'en')


def card_answer(back: str) -> str:
    """A card back is 'answer\\nexplanation': the option is the first line."""
    return (back or '').split('\n', 1)[0].strip()


def resolve(entry: dict, manifest: dict, fetch: Fetcher, allow_figure=None) -> dict | None:
    """Turns a pool entry (ids only) into a full question with ar + en text.
    allow_figure(figure) -> bool: when given (Night Battle, games), a question whose figure passes it keeps the
    figure in out['figure']; the Daily 5 passes nothing and keeps skipping every figure question."""
    src = entry.get('src')
    out = {'ar': {}, 'en': {}}
    if src == 'quiz':
        lesson = next((l for l in manifest['lessons'] if l['id'] == entry.get('lesson_id')), None)
        if not lesson:
            return None
        blob = fetch.json(lesson['path'])
        q = next((x for x in blob.get('questions', []) if x['id'] == entry.get('question_id')), None)
        if not q:
            return None
        if q.get('option_figures') or (q.get('figure') and not (allow_figure and allow_figure(q['figure']))):
            return {'skip': 'figure'}
        out = {l: {} for l in langs_of(q.get('i18n'))}
        if q.get('figure'):
            out['figure'] = q['figure']
        for lang in langs_of(q.get('i18n')):
            t = (q.get('i18n') or {}).get(lang) or {}
            out[lang] = {'prompt': t.get('prompt', ''), 'options': t.get('options') or [], 'solution': t.get('explanation', '')}
        out['correct'] = q.get('correct_index', entry.get('correct'))
        out['lesson_id'] = lesson['id']
        out['lesson_title'] = (lesson.get('titles') or {})
        return out
    if src == 'set':
        extras = fetch.json(manifest['extras']['path'])
        st = next((s for s in extras.get('sets', []) if s['id'] == entry.get('set_id')), None)
        sl = next((x for x in (st or {}).get('slides', []) if x['id'] == entry.get('slide_id')), None)
        if not sl:
            return None
        if sl.get('figure') and not (allow_figure and allow_figure(sl['figure'])):
            return {'skip': 'figure'}
        if sl.get('figure'):
            out['figure'] = sl['figure']
        for lang in ('ar', 'en'):
            out[lang] = {
                'prompt': (sl.get('prompt') or {}).get(lang, ''),
                'options': [(o or {}).get(lang, '') for o in sl.get('options') or []],
                'solution': (sl.get('explanation') or {}).get(lang, ''),
            }
        out['correct'] = sl.get('correct_index', entry.get('correct'))
        out['lesson_id'] = st.get('lesson_id')
        return out
    if src == 'card':
        cards = {}
        by_id = {l['id']: l for l in manifest['lessons']}
        for path, l in {l['path']: l for l in manifest['lessons']}.items():
            for c in fetch.json(path).get('cards', []):
                cards[c['id']] = (c, by_id.get(c.get('lesson_id'), l))  # V2 pools: one file for many lessons
        main = cards.get(entry.get('card_id'))
        opts = [cards.get(i) for i in entry.get('option_cards') or []]
        if not main or any(o is None for o in opts):
            return None
        if main[0].get('figure') and not (allow_figure and allow_figure(main[0]['figure'])):
            return {'skip': 'figure'}
        out = {l: {} for l in langs_of(main[0].get('i18n'))}
        if main[0].get('figure'):
            out['figure'] = main[0]['figure']
        for lang in langs_of(main[0].get('i18n')):
            t = (main[0].get('i18n') or {}).get(lang) or {}
            out[lang] = {
                'prompt': t.get('front', ''),
                'options': [card_answer(((o[0].get('i18n') or {}).get(lang) or {}).get('back', '')) for o in opts],
                'solution': t.get('back', ''),
            }
        out['correct'] = entry.get('correct')
        out['lesson_id'] = main[1]['id']
        out['lesson_title'] = main[1].get('titles') or {}
        return out
    return None


_ZW = re.compile('[\u0640\u200b\u200c\u200d\u2060\ufeff]')


def check(q: dict) -> str | None:
    """None = OK, else the reason it fails (it is then swapped and logged)."""
    if q.get('skip'):
        return q['skip']
    ar = q.get('ar') or q.get('fr') or {}
    opts = ar.get('options') or []
    c = q.get('correct')
    if not (2 <= len(opts) <= 6):
        return 'options_count'
    if not isinstance(c, int) or not (0 <= c < len(opts)):
        return 'correct_missing'
    if any(not (o or '').strip() for o in opts) or len({o.strip() for o in opts}) != len(opts):
        return 'options_invalid'
    if not (ar.get('prompt') or '').strip():
        return 'prompt_missing'
    if not (ar.get('solution') or '').strip():
        return 'solution_missing'
    if len(ar['prompt']) > MAX_PROMPT or any(len(o) > MAX_OPTION for o in opts) or len(ar['solution']) > MAX_SOLUTION:
        return 'too_long'
    if len(ar['prompt']) + sum(len(o) for o in opts) + len(ar['solution']) > MAX_TOTAL:
        return 'too_long'
    for text in [ar['prompt'], ar['solution'], *opts]:
        if text.count('\\(') != text.count('\\)') or text.count('\\[') != text.count('\\]'):
            return 'math_unbalanced'
        for seg in re.findall(r'\\\((.*?)\\\)', text, flags=re.S):
            if seg.count('{') != seg.count('}'):
                return 'math_braces'
    return None


def clean(q: dict) -> dict:
    """Strips tatweel and zero-width characters (PHASE2_PLAN renderer rule 5)
    from every text before the checks."""
    for lang in ('ar', 'fr', 'en'):
        t = q.get(lang) or {}
        for k in ('prompt', 'solution'):
            if isinstance(t.get(k), str):
                t[k] = _ZW.sub('', t[k]).strip()
        if isinstance(t.get('options'), list):
            t['options'] = [_ZW.sub('', o or '').strip() for o in t['options']]
    return q


def shuffle_options(item: dict, rnd: random.Random) -> None:
    """Pools often keep the right answer first: shuffle (same order in every
    language, from the day's seed, so a re-run gives the same file)."""
    n = len((item.get('ar') or item['fr'])['options'])
    order = list(range(n))
    rnd.shuffle(order)
    for lang in [l for l in ('ar', 'fr', 'en') if l in item]:
        opts = item[lang].get('options') or []
        if len(opts) == n:
            item[lang]['options'] = [opts[i] for i in order]
    item['correct'] = order.index(item['correct'])
    # shown option i = the source's option option_order[i]: the app maps the student's choice back for the
    # normal "answer" op (the server checks the source's correct_index)
    item['option_order'] = order


# ----------------------------------------------------------------- picking


def school_month_index(day: dt.date) -> int:
    """September = 0 ... May = 8 (June-August -> 8: revision of everything)."""
    return min((day.month - 9) % 12, 8)


def allowed_chapter(day: dt.date, n_chapters: int) -> int:
    return max(1, math.ceil((school_month_index(day) + 1) / 9 * n_chapters))


class Picker:
    def __init__(self, stream: str, modules: list[dict], fetch: Fetcher, history: dict[str, list[str]]):
        self.stream = stream
        self.fetch = fetch
        # pool: subject -> list of entries (with module + manifest)
        self.pool: dict[str, list[dict]] = {}
        self.coef: dict[str, float] = {}
        self.chapters: dict[str, int] = {}
        self.manifests: dict[int, dict] = {}
        self.log: list[str] = []
        self.bad: set[str] = set()  # failed a check once: never tried again
        # SQL 99: shared subjects only for the Daily 5 mix (not in the first match)
        self.mix_only: set[str] = {m['subject'] for m in modules if m.get('mix_only')}
        seen: set[str] = set()
        fetch.prefetch(m['cdn_path'] for m in modules)
        mans = [fetch.json(m['cdn_path']) for m in modules]
        fetch.prefetch([d['path'] for man in mans for d in man.get('duels') or []]
                       + [l['path'] for man in mans for l in man.get('lessons') or []]
                       + [(man.get('extras') or {}).get('path') for man in mans])
        for m in modules:
            man = fetch.json(m['cdn_path'])
            self.manifests[m['module_id']] = man
            subj = m['subject']
            self.coef[subj] = float(m.get('coef') or 1)
            for d in man.get('duels') or []:
                pool = fetch.json(d['path'])
                for e in pool.get('entries', []):
                    if e.get('duel_ok') and e.get('kind') in KINDS and e.get('id') not in seen:
                        seen.add(e.get('id'))
                        e = dict(e, module_id=m['module_id'], subject=subj)
                        self.pool.setdefault(subj, []).append(e)
            n = len(man.get('duels') or []) or 1
            self.chapters[subj] = max(self.chapters.get(subj, 0), n)
        # id -> last day used
        self.last_used: dict[str, str] = {}
        for day in sorted(history):
            for qid in history[day]:
                self.last_used[qid] = day

    def _candidates(self, subj: str, kind: str, day: dt.date, level3=False) -> list[dict]:
        cut = (day - dt.timedelta(days=NO_REPEAT_DAYS)).isoformat()
        pool = [e for e in self.pool.get(subj, []) if e['kind'] == kind and (not level3 or e.get('level') == 3)]
        fresh = [e for e in pool if self.last_used.get(e['id'], '0000') < cut]
        limit = allowed_chapter(day, self.chapters.get(subj, 1))
        in_progress = [e for e in fresh if (chapter_no(e.get('chapter_ref')) or 1) <= limit]
        if in_progress:
            return in_progress
        if fresh:
            return fresh
        # pool ran out: repeats older than 42 days are gone too -> oldest first
        return sorted(pool, key=lambda e: self.last_used.get(e['id'], '0000'))[:5]

    def _pick_one(self, rnd: random.Random, kinds: list[tuple[str, bool]], day: dt.date,
                  subjects_used: dict[str, int], taken: set[str]) -> dict | None:
        subjects = [s for s in self.pool if subjects_used.get(s, 0) < 2]
        while subjects:
            weights = [self.coef.get(s, 1) for s in subjects]
            subj = rnd.choices(subjects, weights=weights, k=1)[0]
            for kind, level3 in kinds:
                cands = [e for e in self._candidates(subj, kind, day, level3)
                         if e['id'] not in taken and e['id'] not in self.bad]
                rnd.shuffle(cands)
                for e in cands:
                    q = resolve(e, self.manifests[e['module_id']], self.fetch)
                    why = check(clean(q)) if q else 'not_found'
                    if why:
                        self.log.append(f'{self.stream} {day} swap {e["id"]} ({subj}, {kind}): {why}')
                        self.bad.add(e['id'])
                        continue
                    subjects_used[subj] = subjects_used.get(subj, 0) + 1
                    return self._item(e, q)
            subjects.remove(subj)
        return None

    def _item(self, e: dict, q: dict) -> dict:
        item = {
            'id': e['id'],
            'module_id': e['module_id'],
            'subject': e['subject'],
            'chapter_ref': e.get('chapter_ref'),
            'kind': e['kind'],
            'level': e.get('level', 2),
            'timer': e.get('timer'),
            'correct': q['correct'],
            **{lang: q[lang] for lang in ('ar', 'fr', 'en') if lang in q},
            'lesson_id': q.get('lesson_id'),
        }
        if e.get('src') == 'quiz' and isinstance(e.get('question_id'), int):
            item['question_id'] = e['question_id']  # the app sends a normal "answer" op for it
        if q.get('lesson_title'):
            item['lesson_title'] = q['lesson_title']
        if isinstance(e.get('bac'), int):  # only a real source exam year
            item['bac_year'] = e['bac']
        return item

    def day(self, day: dt.date) -> list[dict]:
        seed = int(hashlib.sha256(f'{self.stream}:{day.isoformat()}'.encode()).hexdigest()[:16], 16)
        rnd = random.Random(seed)
        last = [('concept', False)]
        if day.weekday() in WEEKEND:
            last = [('boss', False), ('short_calc', True), ('concept', False)]
        slots = [[('recall', False)], [('recall', False)], [('short_calc', False)], [('short_calc', False)], last]
        used: dict[str, int] = {}
        taken: set[str] = set()
        items: list[dict] = []
        for kinds in slots:
            item = self._pick_one(rnd, kinds, day, used, taken)
            if item is None:
                # any kind, any subject (never fewer than 5 if the pool allows)
                item = self._pick_one(rnd, [(k, False) for k in KINDS], day, {}, taken)
            if item:
                shuffle_options(item, rnd)
                items.append(item)
                taken.add(item['id'])
                self.last_used[item['id']] = day.isoformat()
        return sorted(items, key=lambda q: q['level'])  # easy first (founder, 26 Dec: a new student must not start with the hardest)


    def starter(self) -> list[dict]:
        """The first match of a new student (PLAN_1.5.0): 5 easy questions, one per subject first (highest bac
        coefficient first), recall or concept, level 1-2, chapter 1 when tagged. Fixed seed per stream."""
        rnd = random.Random(int(hashlib.sha256(f'starter:{self.stream}'.encode()).hexdigest()[:16], 16))
        subjects = sorted((s for s in self.pool if s not in self.mix_only),
                          key=lambda s: (-self.coef.get(s, 1), s))
        order = subjects + subjects  # a second round if the stream has fewer than 5 subjects
        items, taken = [], set()
        for subj in order:
            if len(items) == 5:
                break
            cands = [e for e in self.pool.get(subj, [])
                     if e['kind'] in ('recall', 'concept') and (e.get('level') or 2) <= 2
                     and e['id'] not in taken and e['id'] not in self.bad]
            cands.sort(key=lambda e: (chapter_no(e.get('chapter_ref')) or 1, e['id']))
            first = [e for e in cands if (chapter_no(e.get('chapter_ref')) or 1) == 1] or cands
            rnd.shuffle(first)
            for e in first:
                q = resolve(e, self.manifests[e['module_id']], self.fetch)
                why = check(clean(q)) if q else 'not_found'
                if why:
                    self.log.append(f'{self.stream} starter swap {e["id"]} ({subj}): {why}')
                    self.bad.add(e['id'])
                    continue
                item = self._item(e, q)
                shuffle_options(item, rnd)
                items.append(item)
                taken.add(e['id'])
                break
        return items


# ----------------------------------------------------------------- main


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--sources-json', help='daily5_sources() result saved as a file (else Supabase via env)')
    ap.add_argument('--local-cdn', help='read v1/... from this folder instead of the public CDN')
    ap.add_argument('--out', required=True, help='folder to write v1/daily5/... into')
    ap.add_argument('--start', help='first day (YYYY-MM-DD), default today in Algiers')
    ap.add_argument('--days', type=int, default=DAYS)
    ap.add_argument('--stream', action='append', help='only these streams (default: all)')
    ap.add_argument('--extra', default=str(Path(__file__).with_name('extra_sources.json')), help="more subjects ('' = none)")
    ap.add_argument('--refresh-from', help='write published days again from this day on (YYYY-MM-DD); must be more than a week '
                                           'ahead, because phones keep the next 7 days')
    args = ap.parse_args(argv)

    today = (dt.datetime.now(dt.timezone.utc) + dt.timedelta(hours=1)).date()
    refresh = dt.date.fromisoformat(args.refresh_from) if args.refresh_from else None
    if refresh and refresh < today + dt.timedelta(days=8):
        ap.error('--refresh-from must be at least 8 days ahead')
    start = dt.date.fromisoformat(args.start) if args.start else (
        dt.datetime.now(dt.timezone.utc) + dt.timedelta(hours=1)).date()
    fetch = Fetcher(args.local_cdn)
    missing: list[str] = []
    sources = load_sources(args)
    if args.extra and Path(args.extra).exists():
        base = {(s, m['module_id']) for s, ms in sources['streams'].items() for m in ms}
        sources = add_extra(sources, json.loads(Path(args.extra).read_text(encoding='utf-8')))
        # an extra subject whose file is missing is left out: it must never stop the other subjects
        for s, ms in list(sources['streams'].items()):
            keep = [m for m in ms if (s, m['module_id']) in base or fetch.json(m['cdn_path'], optional=True)]
            missing += [f"- LEFT OUT {s}: module {m['module_id']} ({m['cdn_path']}) could not be read" for m in ms if m not in keep]
            sources['streams'][s] = keep
            if not keep:
                del sources['streams'][s]
    out = Path(args.out)
    report = [f'# Daily 5 picker report ({start.isoformat()} + {args.days} days)', '', *missing]
    written_total = 0
    for stream, modules in sorted((sources.get('streams') or {}).items()):
        if args.stream and stream not in args.stream:
            continue
        idx_path = f'v1/daily5/{stream}/index.json'
        index = fetch.json(idx_path, optional=True) or {'schema': SCHEMA, 'stream': stream, 'days': {}}
        local_idx = out / idx_path
        if local_idx.exists():  # earlier run into the same folder
            index = json.loads(local_idx.read_text(encoding='utf-8'))
        if refresh:
            index['days'] = {k: v for k, v in index['days'].items() if k < refresh.isoformat()}
        picker = Picker(stream, modules, fetch, index['days'])
        sizes = {s: len(v) for s, v in picker.pool.items()}
        written, kept = [], []
        for i in range(args.days):
            day = start + dt.timedelta(days=i)
            key = day.isoformat()
            if key in index['days']:  # published days never change
                kept.append(key)
                continue
            items = picker.day(day)
            if len(items) < 5:
                picker.log.append(f'{stream} {key}: only {len(items)} questions (pool too small)')
                if not items:
                    continue
            doc = {'schema': SCHEMA, 'stream': stream, 'day': key,
                   'generated_at': dt.datetime.now(dt.timezone.utc).isoformat(timespec='seconds'),
                   'questions': items}
            p = out / f'v1/daily5/{stream}/{key}.json'
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(json.dumps(doc, ensure_ascii=False, separators=(',', ':'), sort_keys=True), encoding='utf-8')
            index['days'][key] = [q['id'] for q in items]
            written.append(key)
        # keep the index small: the last 120 days are enough for the 42-day rule
        cut = (start - dt.timedelta(days=120)).isoformat()
        index['days'] = {k: v for k, v in sorted(index['days'].items()) if k >= cut}
        local_idx.parent.mkdir(parents=True, exist_ok=True)
        local_idx.write_text(json.dumps(index, ensure_ascii=False, sort_keys=True), encoding='utf-8')
        written_total += len(written)
        starter = picker.starter()  # the first match file (rewritten each run; same seed = same picks)
        if starter:
            sp = out / f'v1/starter/{stream}.json'
            sp.parent.mkdir(parents=True, exist_ok=True)
            sp.write_text(json.dumps({'schema': SCHEMA, 'stream': stream, 'kind': 'first_match',
                                      'generated_at': dt.datetime.now(dt.timezone.utc).isoformat(timespec='seconds'),
                                      'questions': starter}, ensure_ascii=False, separators=(',', ':'), sort_keys=True),
                          encoding='utf-8')
            starter_line = (f'- first match file v1/starter/{stream}.json: {len(starter)} questions '
                            f'({", ".join(q["subject"] for q in starter)})')
        else:
            starter_line = f'- first match file: NOT written (no easy question found)'
        report += [f'## Stream {stream}', '',
                   f'- pool (checked entries per subject): {sizes}',
                   f'- files written: {len(written)}' + (f' ({written[0]} .. {written[-1]})' if written else ''),
                   f'- days already published (kept): {len(kept)}',
                   f'- swaps / problems: {len(picker.log)}', starter_line, '']
        report += [f'  - {line}' for line in picker.log[:200]] + ['']
    (out / 'report.md').parent.mkdir(parents=True, exist_ok=True)
    (out / 'report.md').write_text('\n'.join(report), encoding='utf-8')
    print('\n'.join(report))
    print(f'written {written_total} files')
    return 0


if __name__ == '__main__':
    sys.exit(main())
