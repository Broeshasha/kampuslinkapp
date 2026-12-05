#!/usr/bin/env python3
"""Loads (arms) the Night Battle games of the next 36 hours into kl-live. Only when the switch "enabled" in
tools/autopilot/data/nb_schedule.json is true. A game already armed is left alone (arming again would reset it),
EXCEPT when kl-live says it is armed for another start time (Ramadan dates moved: build_nb.py re-timed the day):
then it is armed again with the schedule's time. A game less than 15 minutes from its start is never touched (the
lobby opens 10 minutes before). The start time always comes from schedule.json (sent in the arm call).
Needs KL_LIVE_ADMIN_TOKEN (GitHub secret). Never prints the token.

  python tools/nb/arm_nb.py --out _nb            # reads _nb/private/live/schedule.json (written by build_nb.py)
"""
from __future__ import annotations

import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASE = 'https://kl-live.chidafarai06.workers.dev'
AHEAD_MS = 36 * 3600 * 1000
TOO_LATE_MS = 15 * 60 * 1000


def due(games: list[dict], now_ms: int) -> list[dict]:
    return [g for g in games if now_ms < g['starts_at'] - TOO_LATE_MS and g['starts_at'] < now_ms + AHEAD_MS]


def needs_arm(status: dict, game: dict) -> bool:
    """Not armed, or armed for another start time (kl-live status has starts_at since the Ramadan change; an older
    kl-live without it is never re-armed)."""
    if status.get('id') != game['id'] or not status.get('steps'):
        return True
    armed = status.get('starts_at')
    return isinstance(armed, int) and armed != game['starts_at'] and not status.get('step')


def call(method: str, path: str, token: str, body: dict | None = None) -> dict:
    req = urllib.request.Request(BASE + path, method=method, data=json.dumps(body).encode() if body is not None else None,
                                 headers={'authorization': 'Bearer ' + token, 'content-type': 'application/json',
                                          'user-agent': 'fhemt-nb'})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return json.loads(r.read().decode('utf-8'))
    except urllib.error.HTTPError as e:
        return {'error': f'http {e.code}', 'body': e.read().decode('utf-8', 'replace')[:200]}


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', required=True)
    ap.add_argument('--schedule', default=str(ROOT / 'tools/autopilot/data/nb_schedule.json'))
    a = ap.parse_args(argv)
    nb = json.loads(Path(a.schedule).read_text(encoding='utf-8'))
    if not nb.get('enabled'):
        print('Night Battle is switched off: nothing armed')
        return 0
    token = os.environ.get('KL_LIVE_ADMIN_TOKEN', '').strip()
    if not token:
        print('KL_LIVE_ADMIN_TOKEN missing')
        return 1
    sched = json.loads((Path(a.out) / 'private/live/schedule.json').read_text(encoding='utf-8'))
    failed = 0
    for g in due(sched.get('games') or [], int(time.time() * 1000)):
        st = call('GET', f'/live/admin/status/{g["id"]}', token)
        if not needs_arm(st, g):
            print(f'{g["id"]}: already armed')
            continue
        r = call('POST', f'/live/admin/arm/{g["id"]}', token, {'starts_at': g['starts_at']})
        ok = bool(r.get('ok'))
        failed += not ok
        print(f'{g["id"]}: ' + ('armed' if ok else f'NOT armed {r}'))
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
