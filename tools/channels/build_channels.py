"""In-app channels (launch job 5): builds the channel list and, per channel, a post queue on the CDN
(files.kampus-link.com), automatically, from published + reviewed content only (the Daily 5 duel pools and the
module manifests: same reviewed items, same checks).

  v1/channels/index.json          the channels (id, stream, subject, name, what it posts)
  v1/channels/<id>/feed.json      posts from 7 days ago to 30 days ahead; each post has its time ("at", Algiers)

A post is visible in the app from its time: nothing is "published" by a job. Every day, per subject channel:
  13:00 poll       a reviewed lesson question (quiz item, 3-4 options), "question of the day"
  17:00 lesson     "lesson of the day", in school-year order (the chapter allowed for the month), opens the lesson
  20:00 simple     "card of the day": a reviewed flashcard (front, then back)
  21:30 reveal     the 13:00 question's answer + explanation
No mistake / session posts: no real data for them yet (never invented). Official + countdown channels: posts only
from the founder-approved file tools/channels/data/manual.json (made by make_founder_posts.py; "pinned" posts stay).
Subjects: only maths, physics (+ chemistry), natural sciences (the shared mix_only subjects stay out, as on Telegram).
Deterministic: same input = same posts (fixed order per channel, no repeat until the pool has gone round).

  python tools/channels/build_channels.py --out _channels_out            (Supabase daily5_sources via env)
  python tools/channels/build_channels.py --sources-json s.json --local-cdn cdn --out o --start 2026-12-14
"""
from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import random
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'daily5'))
import pick_daily5 as d5  # noqa: E402  (same pools, resolve + checks)

SCHEMA = 1
BACK_DAYS, AHEAD_DAYS = 7, 30
POLL_KINDS = ('concept', 'short_calc', 'recall')
# daily5 subject key -> app subject (FSubject name)
SUBJECTS = {'math': 'maths', 'phys': 'physics', 'svt': 'svt'}
STREAMS = ('se', 'm', 'mtm')  # mtm (founder 5 Dec): its own modules' subjects only (physics today)
SLOTS = {'poll': (13, 0), 'lesson': (17, 0), 'simple': (20, 0), 'reveal': (21, 30)}

# Channel names (ar meaning in English; logged in docs/claude/ARABIC_GLOSSARY.md, needs native check).
SUBJECT_NAME = {
    'maths': {'ar': 'الرياضيات', 'fr': 'Mathématiques', 'en': 'Mathematics'},
    'physics': {'ar': 'العلوم الفيزيائية', 'fr': 'Sciences physiques', 'en': 'Physical sciences'},
    'svt': {'ar': 'علوم الطبيعة والحياة', 'fr': 'Sciences de la nature et de la vie', 'en': 'Natural and life sciences'},
}
STREAM_NAME = {
    'se': {'ar': 'علوم تجريبية', 'fr': 'Sciences expérimentales', 'en': 'Experimental sciences'},
    'm': {'ar': 'رياضيات', 'fr': 'Mathématiques', 'en': 'Mathematics'},
    # "Technical mathematics" (same words as the app's streamTM)
    'mtm': {'ar': 'تقني رياضي', 'fr': 'Techniques mathématiques', 'en': 'Technical mathematics'},
}
# "A question a day, the lesson of the day, a card every evening"
SUBJECT_POSTS = {'ar': 'سؤال كل يوم، درس اليوم، وبطاقة كل مساء',
                 'fr': 'Une question par jour, la leçon du jour, une carte chaque soir',
                 'en': 'A question a day, the lesson of the day, a card every evening'}
FIXED_CHANNELS = [
    {'id': 'official', 'kind': 'official', 'subject': 'general',
     # "Fhemt · official" / "News from the Fhemt team"
     'name': {'ar': 'فهمت · رسمي', 'fr': 'Fhemt · Officiel', 'en': 'Fhemt · Official'},
     'posts': {'ar': 'أخبار فريق فهمت', 'fr': "Les nouvelles de l'équipe Fhemt", 'en': 'News from the Fhemt team'}},
    {'id': 'countdown', 'kind': 'countdown', 'subject': 'general',
     # "Countdown · bac 2027" / "The days to the bac, and how to use them"
     'name': {'ar': 'العد التنازلي · بكالوريا 2027', 'fr': 'Compte à rebours · Bac 2027', 'en': 'Countdown · Bac 2027'},
     'posts': {'ar': 'الأيام المتبقية للبكالوريا وكيف تستغلها', 'fr': 'Les jours avant le bac, et comment les utiliser',
               'en': 'The days to the bac, and how to use them'}},
]


def algiers(day: dt.date, hm: tuple[int, int]) -> str:
    return dt.datetime(day.year, day.month, day.day, hm[0], hm[1],
                       tzinfo=dt.timezone(dt.timedelta(hours=1))).isoformat()


def text(t: dict) -> dict:
    return {k: v for k, v in (t or {}).items() if k in ('ar', 'fr', 'en') and isinstance(v, str) and v.strip()}


def chapter_of(entry: dict) -> int:
    return d5.chapter_no(entry.get('chapter_ref')) or 1


# ---------------------------------------------------------------- eligible items


def polls(picker: d5.Picker, subj: str) -> list[dict]:
    """Stand-alone reviewed lesson questions (cards borrow other cards' answers; set slides need the slides before)."""
    out = []
    for e in sorted(picker.pool.get(subj, []), key=lambda x: x['id']):
        if e['kind'] not in POLL_KINDS or e.get('src') != 'quiz':
            continue
        q = d5.resolve(e, picker.manifests[e['module_id']], picker.fetch)
        if not q or d5.check(d5.clean(q)):
            continue
        n = len(q['ar']['options'])
        if not (3 <= n <= 4):
            continue
        expl = q['ar']['solution']
        if len(expl) < 12 or re.search(r'\b[A-Z]\d+-[A-Z]?\d+\b', expl):
            continue  # an explanation must explain (not a reference like "E2-D15")
        out.append({'entry': e, 'q': q})
    return out


def cards(picker: d5.Picker, subj: str) -> list[dict]:
    out, seen = [], set()
    for e in sorted(picker.pool.get(subj, []), key=lambda x: x['id']):
        if e.get('src') != 'card' or e.get('card_id') in seen:
            continue
        seen.add(e.get('card_id'))
        q = d5.resolve(e, picker.manifests[e['module_id']], picker.fetch)
        if not q or d5.check(d5.clean(q)):
            continue
        front, back = q['ar']['prompt'], q['ar']['solution']
        if len(front) < 8 or len(front) > 220 or len(back) > 700:
            continue
        out.append({'entry': e, 'q': q})
    return out


def lessons(picker: d5.Picker, subj: str) -> list[dict]:
    out = []
    for mid, man in sorted(picker.manifests.items()):
        if not any(e['module_id'] == mid for e in picker.pool.get(subj, [])):
            continue
        for l in man.get('lessons') or []:
            unit = l.get('unit') or {}
            if not text(l.get('titles') if isinstance(l.get('titles'), dict) else {}) and not unit:
                continue
            out.append({'module_id': mid, 'lesson': l, 'chapter': unit.get('number') or 1})
    return sorted(out, key=lambda x: (x['chapter'], x['lesson'].get('position') or 0, x['lesson']['id']))


def lesson_titles(picker: d5.Picker, item: dict) -> dict:
    """Lesson titles live in the lesson file (the manifest lists only the languages)."""
    l = item['lesson']
    if isinstance(l.get('titles'), dict):
        return text(l['titles'])
    blob = picker.fetch.json(l['path'])
    t = blob.get('titles') or blob.get('title') or (blob.get('lesson') or {}).get('titles') or {}
    return text(t) if isinstance(t, dict) else {}


# ---------------------------------------------------------------- picking


def nth(items: list, salt: str, n: int):
    """Fixed shuffled order per channel; day n takes item n (round and round: no repeat until all were used)."""
    order = list(range(len(items)))
    random.Random(salt).shuffle(order)
    return items[order[n % len(items)]]


def options_for(item: dict, day: dt.date, channel: str) -> tuple[list[dict], int]:
    """The day's option order (pools often keep the right one first); en only when it has the same options."""
    q = item['q']
    ar = q['ar']['options']
    en = (q.get('en') or {}).get('options') or []
    idx = list(range(len(ar)))
    random.Random(int(hashlib.sha256(f'ch:{channel}:{day}'.encode()).hexdigest()[:12], 16)).shuffle(idx)
    opts = [text({'ar': ar[i], 'en': en[i] if len(en) == len(ar) else None}) for i in idx]
    return opts, idx.index(q['correct'])


def channel_posts(picker: d5.Picker, channel: str, subj: str, days: list[dt.date]) -> list[dict]:
    p_items, c_items, l_items = polls(picker, subj), cards(picker, subj), lessons(picker, subj)
    posts = []
    for day in days:
        n = day.toordinal()
        if p_items:
            it = nth(p_items, f'poll:{channel}', n)
            q, e = it['q'], it['entry']
            opts, correct = options_for(it, day, channel)
            poll_id = f'{channel}:{day}:poll'
            poll = {'id': poll_id, 'type': 'poll', 'at': algiers(day, SLOTS['poll']), 'chapter': chapter_of(e),
                    'question': text({'ar': q['ar']['prompt'], 'en': q['en'].get('prompt')}),
                    'options': opts, 'correct': correct, 'source': e['id']}
            if isinstance(e.get('bac'), int):
                poll['year'] = e['bac']
            posts.append(poll)
            posts.append({'id': f'{channel}:{day}:reveal', 'type': 'reveal', 'at': algiers(day, SLOTS['reveal']),
                          'poll_id': poll_id, 'question': poll['question'], 'answer': opts[correct],
                          'explanation': text({'ar': q['ar']['solution'], 'en': q['en'].get('solution')}),
                          'source': e['id']})
        if l_items:
            # school-year order: the lessons of the chapters allowed for this month, round and round
            n_ch = max(x['chapter'] for x in l_items)
            allowed = [x for x in l_items if x['chapter'] <= d5.allowed_chapter(day, n_ch)] or l_items
            it = allowed[n % len(allowed)]
            title = lesson_titles(picker, it) or text((it['lesson'].get('unit') or {}).get('title') or {})
            if title:
                posts.append({'id': f'{channel}:{day}:lesson', 'type': 'lesson', 'at': algiers(day, SLOTS['lesson']),
                              'chapter': it['chapter'], 'title': title, 'module_id': it['module_id'],
                              'lesson_id': it['lesson']['id']})
        if c_items:
            it = nth(c_items, f'card:{channel}', n)
            q, e = it['q'], it['entry']
            posts.append({'id': f'{channel}:{day}:card', 'type': 'simple', 'at': algiers(day, SLOTS['simple']),
                          'chapter': chapter_of(e),
                          'concept': text({'ar': q['ar']['prompt'], 'en': q['en'].get('prompt')}),
                          'text': text({'ar': q['ar']['solution'], 'en': q['en'].get('solution')}),
                          'source': e['id']})
    return sorted(posts, key=lambda p: p['at'])


def manual_posts(raw: object, channel: str, first: dt.date, last: dt.date) -> list[dict]:
    """Founder posts (official / countdown / any channel) from manual.json: kept as written, inside the window,
    only known post types. "pinned": true = also kept after the 7 days back (e.g. the welcome note)."""
    out = []
    for p in (raw or {}).get('posts', []) if isinstance(raw, dict) else []:
        if not isinstance(p, dict) or p.get('channel') != channel or p.get('type') not in (
                'simple', 'lesson', 'poll', 'reveal', 'mistake', 'session', 'note'):
            continue
        try:
            at = dt.datetime.fromisoformat(p['at'])
        except (KeyError, ValueError, TypeError):
            continue
        if (first <= at.date() or p.get('pinned') is True) and at.date() <= last and p.get('id'):
            out.append({k: v for k, v in p.items() if k != 'channel'})
    return out


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--sources-json')
    ap.add_argument('--local-cdn')
    ap.add_argument('--manual-json', help='founder posts (default: tools/channels/data/manual.json in the repo, '
                                          'else v1/channels/manual.json on the CDN; optional)')
    ap.add_argument('--out', required=True)
    ap.add_argument('--start', help='today (YYYY-MM-DD), default today in Algiers')
    args = ap.parse_args(argv)

    today = dt.date.fromisoformat(args.start) if args.start else (
        dt.datetime.now(dt.timezone.utc) + dt.timedelta(hours=1)).date()
    days = [today + dt.timedelta(days=i) for i in range(-BACK_DAYS, AHEAD_DAYS + 1)]
    fetch = d5.Fetcher(args.local_cdn)
    sources = d5.load_sources(args)
    repo_manual = Path(__file__).resolve().parent / 'data' / 'manual.json'
    manual_path = Path(args.manual_json) if args.manual_json else (repo_manual if repo_manual.exists() else None)
    manual = (json.loads(manual_path.read_text(encoding='utf-8')) if manual_path
              else fetch.json('v1/channels/manual.json', optional=True)) or {}
    out = Path(args.out)
    index = {'schema': SCHEMA, 'generated_at': dt.datetime.now(dt.timezone.utc).isoformat(), 'channels': []}
    report = []

    for ch in FIXED_CHANNELS:
        index['channels'].append(ch)
        posts = manual_posts(manual, ch['id'], days[0], days[-1])
        write(out, ch['id'], posts)
        report.append(f'- {ch["id"]}: {len(posts)} founder posts')

    for stream in STREAMS:
        mods = [m for m in (sources.get('streams') or {}).get(stream, []) if not m.get('mix_only')]
        if not mods:
            continue
        picker = d5.Picker(stream, mods, fetch, {})
        for subj, app_subj in SUBJECTS.items():
            if subj not in picker.pool:
                continue
            cid = f'{stream}-{app_subj}'
            posts = channel_posts(picker, cid, subj, days) + manual_posts(manual, cid, days[0], days[-1])
            posts.sort(key=lambda p: p['at'])
            index['channels'].append({
                'id': cid, 'kind': 'subject', 'stream': stream, 'subject': app_subj,
                'name': {lang: f'{SUBJECT_NAME[app_subj][lang]} · {STREAM_NAME[stream][lang]}' for lang in ('ar', 'fr', 'en')},
                'posts': SUBJECT_POSTS,
            })
            write(out, cid, posts)
            kinds = {}
            for p in posts:
                kinds[p['type']] = kinds.get(p['type'], 0) + 1
            report.append(f'- {cid}: {len(posts)} posts {kinds}')

    p = out / 'v1/channels/index.json'
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(index, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
    (out / 'channels_report.md').write_text('## Channels\n\n' + '\n'.join(report) + '\n', encoding='utf-8')
    print('\n'.join(report))
    return 0


def write(out: Path, cid: str, posts: list[dict]) -> None:
    p = out / f'v1/channels/{cid}/feed.json'
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps({'schema': SCHEMA, 'channel': cid, 'posts': posts}, ensure_ascii=False,
                            separators=(',', ':')), encoding='utf-8')


if __name__ == '__main__':
    sys.exit(main())
