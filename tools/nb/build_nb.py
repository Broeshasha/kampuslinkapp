#!/usr/bin/env python3
"""NIGHT BATTLE game builder (founder 4 Dec). Builds the nightly games for the next 60 days from the reviewed duel
pools (the same pools as the Daily 5), following tools/autopilot/data/nb_schedule.json (rotation, question counts,
exam weeks, bac week, subjects without content skipped).

Writes into --out:
  private/live/games/<game id>.json   game WITH answers -> R2 bucket kl-live-private (never public)
  private/live/schedule.json          the next 14 days of games, for kl-live /live/next
  public/v1/nb/<day>.json             what the app and the checks see: game ids, subject, time, number of
                                      questions. NO questions, NO answers.
  public/v1/nb/index.json             day -> question ids (no repeats within 60 days)
  public/v1/nb/schedule.json          a copy of nb_schedule.json (the switch + rotation the app reads)
  report.md

A day already published (in v1/nb/index.json) is never rebuilt: players may have seen its prep. Deterministic:
the same day gives the same game. Game id: nb-<day>-<stream> (nb-<day>-all for the shared night).

Start time: nb_schedule.json "start" (20:30); in Ramadan the app_config 'ramadan' "nb_start" (21:45, SQL 121), read
from Supabase (public anon read) so new Ramadan dates need no code change; without Supabase:
tools/autopilot/data/ramadan.json. A published day whose start time no longer matches (Ramadan dates moved after
the moon sighting) is RE-TIMED: same questions, new starts_at / replay_until in its public day file (kl-live gets
the new time through schedule.json; arm_nb.py passes it when arming).

  python tools/nb/build_nb.py --out _nb_out                       # CI: sources from Supabase, files from the CDN
  python tools/nb/build_nb.py --sources-json s.json --out _nb_out --days 7
"""
from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import os
import random
import sys
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tools' / 'daily5'))
sys.path.insert(0, str(ROOT / 'tools' / 'autopilot'))
import pick_daily5 as d5  # noqa: E402
import day_sim  # noqa: E402
sys.path.insert(0, str(ROOT / 'tools' / 'nb'))
import figures  # noqa: E402

SCHEMA = 1
DAYS = 60
NO_REPEAT_DAYS = 60
SCHEDULE_DAYS = 14
LIVE_KIND = {'recall': 'recall', 'concept': 'concept', 'short_calc': 'calc', 'boss': 'boss'}
ALGIERS = dt.timezone(dt.timedelta(hours=1))  # no summer time in Algeria

for s in (sys.stdout, sys.stderr):
    try:
        s.reconfigure(encoding='utf-8')
    except Exception:
        pass


def starts_at_ms(day: dt.date, hhmm: str) -> int:
    h, m = (int(x) for x in hhmm.split(':'))
    return int(dt.datetime(day.year, day.month, day.day, h, m, tzinfo=ALGIERS).timestamp() * 1000)


def day_start_ms(day: dt.date) -> int:
    """The Night Battle start of [day]: 20:30, Ramadan 21:45 (day_sim.nb_start = the ONE rule)."""
    return starts_at_ms(day, day_sim.fmt(day_sim.nb_start(day)))


def supabase_headers(key: str) -> dict:
    """Supabase key migration (9 Dec): new sb_ keys are not JWTs -> `apikey` only; a legacy JWT (eyJ...) also as
    Bearer, as before."""
    h = {'apikey': key}
    if key.startswith('eyJ'):
        h['authorization'] = f'Bearer {key}'
    return h


def load_ramadan(log: list[str]) -> None:
    """app_config 'ramadan' (live dates, SQL 121) when Supabase answers, else data/ramadan.json. Sets day_sim.RAMADAN
    so every time below follows it."""
    url, key = os.environ.get('SUPABASE_URL', '').rstrip('/'), os.environ.get('SUPABASE_ANON_KEY', '')
    if not url or not key:
        log.append('Ramadan: tools/autopilot/data/ramadan.json (no Supabase settings)')
        return
    try:
        req = urllib.request.Request(f'{url}/rest/v1/app_config?key=eq.ramadan&select=value',
                                     headers=supabase_headers(key))
        with urllib.request.urlopen(req, timeout=30) as r:
            rows = json.loads(r.read().decode('utf-8'))
        if rows and isinstance(rows[0].get('value'), dict):
            day_sim.RAMADAN = rows[0]['value']
            log.append(f'Ramadan: app_config ({day_sim.RAMADAN.get("from")} .. {day_sim.RAMADAN.get("to")})')
        else:
            log.append('Ramadan: app_config has no ramadan row (SQL 121 not run): data/ramadan.json')
    except Exception as e:  # never stops the builder: the file has the same estimate
        log.append(f'Ramadan: app_config not readable ({type(e).__name__}): data/ramadan.json')


def retime(doc: dict, day: dt.date, nb: dict, now_ms: int) -> list[str]:
    """A published day file whose start time is not the expected one any more (Ramadan dates moved): new starts_at
    and replay_until, same games. Never a game that starts within 15 minutes or already started. Returns the ids."""
    want = day_start_ms(day)
    moved = []
    for g in doc.get('games') or []:
        old = g.get('starts_at')
        if not isinstance(old, int) or old == want or old - 15 * 60000 <= now_ms or want - 15 * 60000 <= now_ms:
            continue
        g['starts_at'] = want
        g['replay_until'] = want + int(nb.get('replay_hours', 24)) * 3600000
        moved.append(g['id'])
    return moved


def plan_day(day: dt.date, nb: dict, has_subject) -> tuple[list[dict], list[str]]:
    """The games of one day: [{'id', 'streams', 'subject', 'n', 'bac_night', 'shared'}], notes.
    has_subject(stream_or_None, subject) -> bool tells whether a pool exists."""
    key = day_sim.WEEKDAYS[day.weekday()]
    rot = nb['rotation'].get(key)
    notes: list[str] = []
    if rot is None:
        return [], ['Friday: no Night Battle']
    if day_sim.bac_week(day) and nb.get('bac_week') == 'none':
        return [], ['bac week: no Night Battle']
    if day.isoformat() in (nb.get('off_days') or []):
        return [], ['day off in the schedule']
    n = nb['questions']['bac_night'] if rot.get('bac_night') else nb['questions']['normal']
    if day_sim.exam_week(day) and nb.get('exam_week') == 'lighter':
        n = nb['questions']['exam_week']
        notes.append(f'exam week ({day_sim.exam_week(day)}): {n} questions')
    if day_sim.ramadan(day):
        notes.append(f'Ramadan: starts at {day_sim.fmt(day_sim.nb_start(day))} (after tarawih)')
    d = day.isoformat()
    if rot.get('shared'):
        cycle = rot['shared_cycle']
        first = cycle.index(day_sim.shared_subject(day, rot))
        for k in range(len(cycle)):
            subj = cycle[(first + k) % len(cycle)]
            if has_subject(None, subj):
                if k:
                    notes.append(f'shared night: {cycle[first]} has no content yet, {subj} instead')
                return [{'id': f'nb-{d}-all', 'streams': list(nb['streams']), 'subject': subj, 'n': n,
                         'bac_night': False, 'shared': True}], notes
        return [], notes + ['shared night: no shared subject has content yet']
    games = []
    for stream in nb['streams']:
        subj = rot['games'].get(stream)
        tried = [subj]
        fb = (rot.get('fallback') or {}).get(subj)
        if subj != 'mixed' and not has_subject(stream, subj) and fb:
            notes.append(f'{stream}: {subj} has no content yet, {fb} instead')
            subj = fb
            tried.append(fb)
        if subj == 'mixed' and not has_subject(stream, 'mixed') or subj != 'mixed' and not has_subject(stream, subj):
            notes.append(f'{stream}: no content for {" / ".join(tried)}: no game')
            continue
        games.append({'id': f'nb-{d}-{stream}', 'streams': [stream], 'subject': subj, 'n': n,
                      'bac_night': bool(rot.get('bac_night')), 'shared': False})
    return games, notes


class Pools:
    """All pools, per stream, built once from the Daily 5 sources (pick_daily5.Picker loads + checks them)."""

    def __init__(self, sources: dict, fetch: d5.Fetcher, nb: dict):
        self.nb = nb
        self.fetch = fetch
        self.pickers: dict[str, d5.Picker] = {}
        for stream, modules in (sources.get('streams') or {}).items():
            self.pickers[stream] = d5.Picker(stream, modules, fetch, {})
        self.bad: set[str] = set()

    def entries(self, stream: str | None, subject: str) -> list[tuple[d5.Picker, dict]]:
        """(picker, entry) for a Night Battle subject; stream None = any stream (shared night, deduplicated)."""
        pickers = [self.pickers[stream]] if stream else list(self.pickers.values())
        pickers = [p for p in pickers if p]
        out, seen = [], set()
        for p in pickers:
            if subject == 'mixed':
                subjects = [s for s in p.pool if s not in p.mix_only]
                spec_mods = None
            else:
                spec = (self.nb.get('subjects') or {}).get(subject) or {'src': subject}
                subjects = [spec['src']]
                spec_mods = set(spec.get('modules') or []) or None
            for s in subjects:
                for e in p.pool.get(s, []):
                    if spec_mods and e['module_id'] not in spec_mods:
                        continue
                    if e['id'] in seen:
                        continue
                    seen.add(e['id'])
                    out.append((p, e))
        return out

    def has(self, stream: str | None, subject: str) -> bool:
        if stream and stream not in self.pickers:
            return False
        return len(self.entries(stream, subject)) >= int(self.nb['questions'].get('min', 10))


def _round_ok(rnd_name: str, e: dict) -> bool:
    kind, level = e.get('kind'), e.get('level') or 2
    if rnd_name == 'warmup':
        return kind in ('recall', 'concept') and level <= 2
    if rnd_name == 'mid':
        return kind != 'boss'
    if rnd_name == 'final':
        return kind in ('short_calc', 'boss') or level >= 3
    if rnd_name == 'golden':
        return kind == 'boss' or level >= 3
    return True


def build_game(g: dict, day: dt.date, pools: Pools, exclude: set[str], log: list[str]) -> dict | None:
    rnd = random.Random(int(hashlib.sha256(g['id'].encode()).hexdigest()[:16], 16))
    stream = None if g['shared'] else g['streams'][0]
    cands = pools.entries(stream, g['subject'])
    counts = pools.nb['rounds'].get(str(g['n'])) or [5, 6, 3, 1]
    taken: set[str] = set()
    questions: list[dict] = []

    def chapter_ok(p, e):
        return (d5.chapter_no(e.get('chapter_ref')) or 1) <= d5.allowed_chapter(day, p.chapters.get(e['subject'], 1))

    def pick(rnd_name: str) -> dict | None:
        tiers = [
            [c for c in cands if _round_ok(rnd_name, c[1]) and chapter_ok(*c)],
            [c for c in cands if _round_ok(rnd_name, c[1])],
            list(cands),  # any question rather than a short game
        ]
        if rnd_name == 'mid':  # real bac questions first
            tiers.insert(0, [c for c in tiers[0] if isinstance(c[1].get('bac'), int)])
        for tier in tiers:
            fresh = [c for c in tier if c[1]['id'] not in taken and c[1]['id'] not in exclude
                     and c[1]['id'] not in pools.bad]
            if g['subject'] == 'mixed':  # mixed night: spread the subjects
                used = {}
                for q in questions:
                    used[q['subject']] = used.get(q['subject'], 0) + 1
                fresh.sort(key=lambda c: used.get(c[1]['subject'], 0))
                low = used.get(fresh[0][1]['subject'], 0) if fresh else 0
                fresh = [c for c in fresh if used.get(c[1]['subject'], 0) == low]
            rnd.shuffle(fresh)
            for p, e in fresh:
                # figures allowed when readable on a 360x640 phone (figures.py); 3 or 4 options
                q = d5.resolve(e, p.manifests[e['module_id']], p.fetch, allow_figure=figures.readable)
                why = d5.check(d5.clean(q)) if q else 'not_found'
                if not why and len(q['ar']['options']) not in (3, 4):
                    why = 'not_3_or_4_options'
                if why:
                    log.append(f'{g["id"]} swap {e["id"]}: {why}')
                    pools.bad.add(e['id'])
                    continue
                taken.add(e['id'])
                item = p._item(e, q)
                if q.get('figure'):
                    item['figure'] = q['figure']
                d5.shuffle_options(item, rnd)
                return item
        return None

    names = ['warmup', 'mid', 'final', 'golden']
    for name, k in zip(names, counts):
        for _ in range(k):
            item = pick(name)
            if item is None:
                log.append(f'{g["id"]}: pool too small for the {name} round')
                break
            item['_round'] = name
            questions.append(item)
    if len(questions) < int(pools.nb['questions'].get('min', 10)):
        log.append(f'{g["id"]}: only {len(questions)} questions: no game')
        return None
    mid = [q for q in questions if q['_round'] == 'mid']
    mid_name = 'bac' if mid and all(isinstance(q.get('bac_year'), int) for q in mid) else 'core'
    out_q = []
    for i, it in enumerate(questions):
        r = mid_name if it['_round'] == 'mid' else it['_round']
        q = {'id': f'{g["id"]}-{i + 1}', 'src_id': it['id'], 'round': r, 'kind': LIVE_KIND.get(it['kind'], 'concept'),
             'text': it['ar']['prompt'], 'opts': it['ar']['options'], 'correct': it['correct'],
             'sol': it['ar'].get('solution', ''), 'subject': it['subject'], 'chapter_ref': it.get('chapter_ref'),
             'lesson_id': it.get('lesson_id'),
             'en': {'text': it['en'].get('prompt', ''), 'opts': it['en'].get('options') or [],
                    'sol': it['en'].get('solution', '')}}
        if isinstance(it.get('bac_year'), int):  # only a real source exam year (shown with the bac badge)
            q['bac_year'] = it['bac_year']
        if it.get('figure'):  # inline SVG asset (same shape as in the lessons); the app preloads it in the lobby
            q['fig'] = it['figure']
        out_q.append(q)
    return {'schema': SCHEMA, 'id': g['id'], 'day': day.isoformat(), 'streams': g['streams'], 'subject': g['subject'],
            'bac_night': g['bac_night'], 'shared': g['shared'], 'grand': g['bac_night'],
            'starts_at': day_start_ms(day), 'questions': out_q, 'golden_teaser': None,
            'figs': [i for i, q in enumerate(out_q) if q.get('fig')]}


def public_game(game: dict, nb: dict) -> dict:
    rounds: dict[str, int] = {}
    for q in game['questions']:
        rounds[q['round']] = rounds.get(q['round'], 0) + 1
    return {'id': game['id'], 'streams': game['streams'], 'subject': game['subject'], 'bac_night': game['bac_night'],
            'shared': game['shared'], 'starts_at': game['starts_at'], 'n': len(game['questions']), 'rounds': rounds,
            'min_questions': int(nb['questions'].get('min', 10)),
            'replay_until': game['starts_at'] + int(nb.get('replay_hours', 24)) * 3600000}


def write(path: Path, doc) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(doc, ensure_ascii=False, separators=(',', ':'), sort_keys=True), encoding='utf-8')


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--sources-json')
    ap.add_argument('--local-cdn')
    ap.add_argument('--out', required=True)
    ap.add_argument('--start', help='first day, default today in Algiers')
    ap.add_argument('--days', type=int, default=DAYS)
    ap.add_argument('--schedule', default=str(ROOT / 'tools/autopilot/data/nb_schedule.json'))
    ap.add_argument('--now-ms', type=int, help=argparse.SUPPRESS)  # tests
    a = ap.parse_args(argv)

    nb = json.loads(Path(a.schedule).read_text(encoding='utf-8'))
    start = dt.date.fromisoformat(a.start) if a.start else dt.datetime.now(ALGIERS).date()
    fetch = d5.Fetcher(a.local_cdn)
    sources = d5.load_sources(a)
    out = Path(a.out)
    pools = Pools(sources, fetch, nb)

    index = fetch.json('v1/nb/index.json', optional=True) or {'schema': SCHEMA, 'days': {}}
    # Daily 5 of the same days: never the same question in the Daily 5 and that night's game
    d5_days: dict[str, dict[str, list[str]]] = {}
    for stream in pools.pickers:
        d5_days[stream] = (fetch.json(f'v1/daily5/{stream}/index.json', optional=True) or {}).get('days') or {}

    log: list[str] = []
    ram: list[str] = []
    load_ramadan(ram)
    # Season time check (Notifications V2 decision 7): a push time in quiet time fails the build loudly
    if nb.get('enabled'):
        bad = day_sim.nb_season_problems([start + dt.timedelta(days=i) for i in range(a.days)
                                          if (start + dt.timedelta(days=i)).isoformat() in day_sim.MAGHRIB['days']])
        if bad:
            print('NIGHT BATTLE SEASON CHECK FAILED:\n' + '\n'.join(bad[:10]), file=sys.stderr)
            return 1
    report = [f'# Night Battle builder ({start} + {a.days} days, switch {"ON" if nb.get("enabled") else "OFF"})',
              *ram, '']
    built, kept, empty, retimed = [], [], [], []
    now_ms = a.now_ms if a.now_ms is not None else int(time.time() * 1000)
    for i in range(a.days):
        day = start + dt.timedelta(days=i)
        d = day.isoformat()
        if d in index['days']:
            kept.append(d)
            doc = fetch.json(f'v1/nb/{d}.json', optional=True)
            moved = retime(doc, day, nb, now_ms) if isinstance(doc, dict) else []
            if moved:
                write(out / f'public/v1/nb/{d}.json', doc)
                retimed.append(f'{d}: {", ".join(moved)} -> {day_sim.fmt(day_sim.nb_start(day))}')
            continue
        games, notes = plan_day(day, nb, pools.has)
        cut = (day - dt.timedelta(days=NO_REPEAT_DAYS)).isoformat()
        used_nb = {qid for k, ids in index['days'].items() if cut <= k < d for qid in ids}
        lo, hi = (day - dt.timedelta(days=14)).isoformat(), (day + dt.timedelta(days=3)).isoformat()
        pub, ids = [], []
        for g in games:
            streams = g['streams'] if not g['shared'] else list(pools.pickers)
            used_d5 = {qid for s in streams for k, v in d5_days.get(s, {}).items() if lo <= k <= hi for qid in v}
            game = build_game(g, day, pools, used_nb | used_d5 | set(ids), log)
            if game is None:
                notes.append(f'{g["id"]}: not enough questions, no game')
                continue
            write(out / f'private/live/games/{game["id"]}.json', game)
            pub.append(public_game(game, nb))
            ids += [q['src_id'] for q in game['questions']]
        write(out / f'public/v1/nb/{d}.json', {'schema': SCHEMA, 'day': d, 'games': pub, 'notes': notes,
                                               'generated_at': dt.datetime.now(dt.timezone.utc).isoformat(timespec='seconds')})
        index['days'][d] = ids
        (built if pub else empty).append(d)
        report.append(f'- {d} {day:%a}: ' + (', '.join(f'{p["id"]} {p["subject"]} {p["n"]}q {p["rounds"]}' for p in pub)
                                            or 'no game') + (f'  ({"; ".join(notes)})' if notes else ''))
    keep_from = (start - dt.timedelta(days=120)).isoformat()
    index['days'] = {k: v for k, v in sorted(index['days'].items()) if k >= keep_from}
    write(out / 'public/v1/nb/index.json', index)
    write(out / 'public/v1/nb/schedule.json', nb)

    # kl-live /live/next: the next 14 days (new files here, published ones from the CDN)
    sched = []
    for i in range(SCHEDULE_DAYS):
        d = (start + dt.timedelta(days=i)).isoformat()
        local = out / f'public/v1/nb/{d}.json'
        doc = json.loads(local.read_text(encoding='utf-8')) if local.exists() else fetch.json(f'v1/nb/{d}.json', optional=True)
        for g in (doc or {}).get('games') or []:
            sched.append({'id': g['id'], 'starts_at': g['starts_at'], 'subject': g['subject'], 'streams': g['streams'],
                          'chapters': [], 'grand': g['bac_night'], 'n': g['n']})
    write(out / 'private/live/schedule.json', {'schema': SCHEMA, 'games': sched})

    report += ['', f'built {len(built)} days, no game {len(empty)} days, kept (already published) {len(kept)} days',
               f're-timed (start time changed, same questions): {len(retimed)}'] + [f'  - {x}' for x in retimed] + [
               f'swaps / problems: {len(log)}'] + [f'  - {x}' for x in log[:200]]
    (out / 'report.md').write_text('\n'.join(report), encoding='utf-8')
    print('\n'.join(report))
    return 0


if __name__ == '__main__':
    sys.exit(main())
