"""Autopilot early check (founder 4 Dec, part 1 item 3). Run by .github/workflows/autopilot_check.yml at 09:00
Algiers (kl-push re-starts it every hour until it passes).

Checks the DAY AFTER TOMORROW and TOMORROW on the public CDN, exactly as phones will read them:
  - Daily 5 for every stream that has an index (se, m, mtm...): 5 questions, prompts, options, a valid answer
  - Home config (v1/home/config.json) parses and has its lists
  - channel feeds have a post for the day (only when Home says channels_enabled)
  - Telegram: the poll and the card of the day can be built (same code as the real post)
  - Night Battle: the game file of the day exists (only once nb is switched on in v1/nb/schedule.json)
Writes <out>/v1/autopilot/check.json {day, ok, checked, problems, streams, backups, at}.
With --backup: a broken / missing Daily 5 file of TOMORROW gets backup questions (the newest good file of that stream
from the last 14 days, marked "backup": true) in <out>/v1/daily5/<stream>/<day>.json - uploaded with a short cache
so the real pick can still replace it.

  python tools/autopilot/check_days.py --out _check            # public CDN, today = Algiers today
  python tools/autopilot/check_days.py --out _check --backup --local-cdn ../cdn_copy --today 2026-12-07
Exit code 0 even when problems are found (the workflow decides); 2 only when the check itself cannot run.
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import sys
import urllib.error
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import day_sim  # noqa: E402  (Night Battle season check, Notifications V2 decision 7)

CDN = 'https://files.kampus-link.com'
STREAMS = ['se', 'm', 'mtm']
LANGS = ('ar', 'fr', 'en')
BACKUP_LOOKBACK = 14

for s in (sys.stdout, sys.stderr):  # Windows console
    try:
        s.reconfigure(encoding='utf-8')
    except Exception:
        pass


def algiers_today() -> dt.date:
    return (dt.datetime.now(dt.timezone.utc) + dt.timedelta(hours=1)).date()


class Cdn:
    def __init__(self, local: str | None = None):
        self.local = Path(local) if local else None

    def json(self, path: str):
        """None when missing (404); raises on other errors."""
        if self.local:
            p = self.local / path
            return json.loads(p.read_text(encoding='utf-8')) if p.is_file() else None
        req = urllib.request.Request(f'{CDN}/{path}?check={dt.datetime.now().timestamp():.0f}',
                                     headers={'user-agent': 'fhemt-autopilot-check'})
        try:
            with urllib.request.urlopen(req, timeout=20) as r:
                return json.loads(r.read().decode('utf-8'))
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return None
            raise
        except json.JSONDecodeError:
            return {'_invalid_json': True}


# ------------------------------------------------------------------ checks (pure, unit-tested)
def daily5_problems(doc, stream: str, day: str) -> list[str]:
    where = f'Daily 5 {stream} {day}'
    if doc is None:
        return [f'{where}: file missing']
    if not isinstance(doc, dict) or doc.get('_invalid_json'):
        return [f'{where}: file is not valid JSON']
    qs = doc.get('questions')
    if not isinstance(qs, list) or len(qs) < 5:
        return [f'{where}: {len(qs) if isinstance(qs, list) else 0} questions (needs 5)']
    out = []
    for i, q in enumerate(qs[:5], 1):
        texts = [q.get(l) for l in LANGS if isinstance(q.get(l), dict)]
        if not texts:
            out.append(f'{where}: question {i} has no text')
            continue
        for t in texts:
            opts = t.get('options')
            if not str(t.get('prompt') or '').strip():
                out.append(f'{where}: question {i} has an empty prompt')
            if not isinstance(opts, list) or len(opts) < 2 or any(not str(o).strip() for o in opts):
                out.append(f'{where}: question {i} has bad options')
            elif not isinstance(q.get('correct'), int) or not 0 <= q['correct'] < len(opts):
                out.append(f'{where}: question {i} has no valid right answer')
            elif len(set(map(str, opts))) != len(opts):
                out.append(f'{where}: question {i} has the same option twice')
    return sorted(set(out))


def home_problems(cfg) -> list[str]:
    if cfg is None:
        return ['Home config missing (v1/home/config.json)']
    if not isinstance(cfg, dict) or cfg.get('_invalid_json'):
        return ['Home config is not valid JSON']
    if not isinstance(cfg.get('spotlight', []), list) or not isinstance(cfg.get('shelves', []), list):
        return ['Home config: spotlight / shelves must be lists']
    return []


def channel_problems(index, feeds: dict, day: str) -> list[str]:
    if index is None:
        return ['Channels are switched on but v1/channels/index.json is missing']
    out = []
    for ch in index.get('channels', []) if isinstance(index, dict) else []:
        cid = ch.get('id') if isinstance(ch, dict) else ch
        feed = feeds.get(cid)
        posts = feed.get('posts', []) if isinstance(feed, dict) else []
        if not any(str(p.get('day', p.get('date', ''))).startswith(day) for p in posts if isinstance(p, dict)):
            out.append(f'Channel {cid}: no post for {day}')
    return out


def nb_problems(schedule, game, day: str) -> list[str]:
    """schedule = v1/nb/schedule.json; game = v1/nb/<day>.json. Nothing to check while Night Battle is off."""
    if not isinstance(schedule, dict) or not schedule.get('enabled'):
        return []
    weekday = dt.date.fromisoformat(day).weekday()  # Friday = 4
    if weekday == 4 or day in (schedule.get('off_days') or []):
        return []
    if game is None:
        return [f'Night Battle {day}: game file missing']
    if not game.get('games'):
        return [f'Night Battle {day}: no game in the file']
    # the public day file has no questions (answers stay private): 'n' = number of questions of the game
    return [f'Night Battle {day}: game {g.get("id")} has {int(g.get("n") or 0)} questions'
            for g in game['games'] if int(g.get('n') or 0) < int(g.get('min_questions', 10))]


def telegram_problems(day: dt.date, sources_json: str | None, local_cdn: str | None) -> list[str]:
    try:
        sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'social'))
        import telegram_post as tg  # noqa: E402
    except Exception as e:  # the check must not die because Telegram code moved
        return [f'Telegram check could not start: {type(e).__name__}']
    args = argparse.Namespace(sources_json=sources_json, local_cdn=local_cdn, dry_run=True)
    out = []
    for name, build in (('poll', lambda: tg.build_poll(args, day, '@check')),
                        ('card', lambda: tg.build_card(args, day, '@check'))):
        try:
            build()
        except Exception as e:
            out.append(f'Telegram {name} {day}: cannot be built ({str(e)[:80]})')
    return out


def backup_for(cdn: Cdn, stream: str, day: str):
    """The newest GOOD Daily 5 file of the stream from the last 14 days, re-dated and marked as backup."""
    d = dt.date.fromisoformat(day)
    for k in range(1, BACKUP_LOOKBACK + 1):
        old = (d - dt.timedelta(days=k)).isoformat()
        doc = cdn.json(f'v1/daily5/{stream}/{old}.json')
        if doc is not None and not daily5_problems(doc, stream, old):
            return {**doc, 'day': day, 'backup': True, 'backup_from': old}
    return None


# ------------------------------------------------------------------ run
def run(cdn: Cdn, today: dt.date, out: Path, backup: bool, sources_json=None, local_cdn=None, telegram=True) -> dict:
    days = [(today + dt.timedelta(days=n)).isoformat() for n in (1, 2)]
    streams = [s for s in STREAMS if cdn.json(f'v1/daily5/{s}/index.json') is not None]
    cfg = cdn.json('v1/home/config.json')
    nb_schedule = cdn.json('v1/nb/schedule.json')
    problems: dict[str, list[str]] = {d: [] for d in days}
    backups = []
    for d in days:
        for s in streams:
            problems[d] += daily5_problems(cdn.json(f'v1/daily5/{s}/{d}.json'), s, d)
        problems[d] += nb_problems(nb_schedule, cdn.json(f'v1/nb/{d}.json'), d)
        if d in day_sim.MAGHRIB['days']:
            problems[d] += day_sim.nb_season_problems([dt.date.fromisoformat(d)])
        if isinstance(cfg, dict) and cfg.get('channels_enabled'):
            index = cdn.json('v1/channels/index.json')
            feeds = {}
            for ch in (index or {}).get('channels', []):
                cid = ch.get('id') if isinstance(ch, dict) else ch
                feeds[cid] = cdn.json(f'v1/channels/{cid}/feed.json')
            problems[d] += channel_problems(index, feeds, d)
        if telegram:
            problems[d] += telegram_problems(dt.date.fromisoformat(d), sources_json, local_cdn)
    home = home_problems(cfg)
    problems[days[0]] += home
    if backup:  # TOMORROW only: a broken Daily 5 gets backup questions now
        tomorrow = days[0]
        for s in streams:
            if daily5_problems(cdn.json(f'v1/daily5/{s}/{tomorrow}.json'), s, tomorrow):
                doc = backup_for(cdn, s, tomorrow)
                if doc:
                    p = out / f'v1/daily5/{s}/{tomorrow}.json'
                    p.parent.mkdir(parents=True, exist_ok=True)
                    p.write_text(json.dumps(doc, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
                    backups.append(f'Daily 5 {s} {tomorrow}: backup questions from {doc["backup_from"]}')
                    problems[tomorrow] = [x for x in problems[tomorrow] if not x.startswith(f'Daily 5 {s} {tomorrow}')]
        if home and isinstance(cfg, (dict, type(None))):  # broken Home config -> the default from the repo
            default = Path(__file__).resolve().parents[1] / 'home' / 'config.json'
            if default.is_file():
                p = out / 'v1/home/config.json'
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_text(default.read_text(encoding='utf-8'), encoding='utf-8')
                backups.append('Home config: default config restored')
                problems[tomorrow] = [x for x in problems[tomorrow] if x not in home]
    flat = [x for d in days for x in problems[d]]
    result = {'day': today.isoformat(), 'ok': not flat, 'checked': days, 'problems': flat,
              'problems_by_day': problems, 'streams': streams, 'backups': backups,
              'at': dt.datetime.now(dt.timezone.utc).isoformat(timespec='seconds')}
    p = out / 'v1/autopilot/check.json'
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(result, ensure_ascii=False, indent=1), encoding='utf-8')
    return result


def report(r: dict) -> str:
    lines = [f'### Autopilot check {r["day"]}: ' + ('ALL READY ✅' if r['ok'] else f'{len(r["problems"])} problem(s)')]
    for d in r['checked']:
        lines.append(f'- {d}: ' + ('ready' if not r['problems_by_day'][d] else '; '.join(r['problems_by_day'][d])))
    for b in r['backups']:
        lines.append(f'- backup used: {b}')
    return '\n'.join(lines)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', required=True)
    ap.add_argument('--today', help='YYYY-MM-DD (default: Algiers today)')
    ap.add_argument('--backup', action='store_true', help='write backup content for tomorrow when broken')
    ap.add_argument('--local-cdn')
    ap.add_argument('--sources-json')
    ap.add_argument('--no-telegram', action='store_true')
    a = ap.parse_args(argv)
    today = dt.date.fromisoformat(a.today) if a.today else algiers_today()
    try:
        r = run(Cdn(a.local_cdn), today, Path(a.out), a.backup, a.sources_json, a.local_cdn, not a.no_telegram)
    except Exception as e:
        print(f'CHECK COULD NOT RUN: {type(e).__name__}: {str(e)[:200]}')
        return 2
    print(report(r))
    return 0


if __name__ == '__main__':
    sys.exit(main())
