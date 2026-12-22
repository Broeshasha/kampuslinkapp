"""Build-in-public journey: reads ONLY Eagle Eye's public snapshot (founder-ticked items), never anything else.

Contract (proposed to the Eagle Eye session 21 Dec; Eagle Eye owns the tables and functions):
  POST {SUPABASE_URL}/rest/v1/rpc/god_journey_public   key = SUPABASE_SECRET_KEY, body {"p_key": JOURNEY_KEY}
  The 3 functions are service_role ONLY (advisor 21 Dec: anon / authenticated cannot execute them); JOURNEY_KEY is
  checked inside as a second lock. Headers as the brain nightly job and kl-push: apikey always, plus
  "authorization: Bearer" only for a legacy JWT key (eyJ...); a new sb_secret_ key is not a JWT. Keys are never printed.
  -> {"ok": true, "week_start", "week_number", "numbers": [{id,label,value,prev,unit}], "history": [{week_start,id,value}],
      "milestones": [{date,title}], "decisions": [{date,title,why,outcome}], "problems_fixed": [{date,title}],
      "switches_changed": [{date,title}]}
  POST .../rpc/god_decision_propose  body {"p_key", "p_week", "p_questions": [{question, options, why}]} -> {"ok", "ids"}

A missing key / function / bad answer -> None (the pack skips the journey parts with a note; never a failure).
Only whitelisted fields are kept (clean()), so a future extra field in the snapshot can never reach the AI.
"""
from __future__ import annotations

import json
import os
import urllib.request

NUM_KEYS = ('id', 'label', 'value', 'prev', 'unit')
ITEM_KEYS = ('date', 'title', 'why', 'outcome')
LISTS = ('milestones', 'decisions', 'problems_fixed', 'switches_changed')
SINGULAR = {'milestones': 'Milestone', 'decisions': 'Decision', 'problems_fixed': 'Problem fixed',
            'switches_changed': 'Switch changed'}


class JourneyError(Exception):
    pass


def _s(v, n=300):
    return str(v).strip()[:n] if isinstance(v, (str, int, float)) and not isinstance(v, bool) else ''


def _num(v):
    return v if isinstance(v, (int, float)) and not isinstance(v, bool) else None


SMALL = '<10'  # Eagle Eye returns any count 1-9 as this text (never the exact small number)


def _val(v):
    """A shown value: a number, or the text "<10". Anything else -> None."""
    if isinstance(v, str) and v.strip() == SMALL:
        return SMALL
    return _num(v)


def clean(raw) -> dict | None:
    """Keep only the contract fields, as plain short strings / numbers. Anything else is dropped."""
    if not isinstance(raw, dict) or raw.get('ok') is not True:
        return None
    out = {'week_start': _s(raw.get('week_start'), 10), 'week_number': _num(raw.get('week_number')),
           'numbers': [], 'history': []}
    for n in raw.get('numbers') or []:
        if isinstance(n, dict) and _s(n.get('id')) and _val(n.get('value')) is not None:
            out['numbers'].append({'id': _s(n['id'], 60), 'label': _s(n.get('label'), 120) or _s(n['id'], 60),
                                   'value': _val(n['value']), 'prev': _val(n.get('prev')), 'unit': _s(n.get('unit'), 12)})
    ids = {n['id'] for n in out['numbers']}
    for h in raw.get('history') or []:
        if isinstance(h, dict) and _s(h.get('id')) in ids and _val(h.get('value')) is not None:
            out['history'].append({'week_start': _s(h.get('week_start'), 10), 'id': _s(h['id'], 60),
                                   'value': _val(h['value'])})
    for k in LISTS:
        out[k] = [{f: _s(x.get(f)) for f in ITEM_KEYS if _s(x.get(f))}
                  for x in (raw.get(k) or []) if isinstance(x, dict) and _s(x.get('title'))]
    return out


class GodMode:
    def __init__(self, env=os.environ, opener=urllib.request.urlopen):
        self.url = env.get('SUPABASE_URL', '').strip().rstrip('/')
        self.secret = env.get('SUPABASE_SECRET_KEY', '').strip()
        self.key = env.get('JOURNEY_KEY', '').strip()
        self.opener = opener

    @property
    def ready(self) -> bool:
        return bool(self.url and self.secret and self.key)

    def _rpc(self, fn: str, body: dict):
        headers = {'apikey': self.secret, 'content-type': 'application/json', 'user-agent': 'fhemt-marketing'}
        if self.secret.startswith('eyJ'):  # legacy service_role JWT: also as Bearer (same rule as brain nightly)
            headers['authorization'] = f'Bearer {self.secret}'
        try:
            req = urllib.request.Request(f'{self.url}/rest/v1/rpc/{fn}', data=json.dumps(body).encode(), method='POST',
                                         headers=headers)
            with self.opener(req, timeout=30) as r:
                return json.loads(r.read().decode('utf-8'))
        except Exception as e:  # never print the request (it carries the keys)
            raise JourneyError(f'{fn}: {type(e).__name__}{" " + str(e.code) if hasattr(e, "code") else ""}') from None

    def snapshot(self) -> tuple[dict | None, str]:
        """(clean snapshot or None, reason when None)."""
        if not self.ready:
            return None, 'JOURNEY_KEY or SUPABASE_SECRET_KEY not set'
        raw = self._rpc('god_journey_public', {'p_key': self.key})
        snap = clean(raw)
        if snap is None:
            return None, 'switched off in Eagle Eye' if isinstance(raw, dict) and raw.get('error') == 'off' \
                else 'Eagle Eye gave no snapshot'
        return snap, ''

    def answer(self, qid: str, option: int, from_id: int) -> bool:
        ans = self._rpc('god_decision_answer', {'p_key': self.key, 'p_id': qid, 'p_option': option,
                                                'p_from_id': from_id})
        return isinstance(ans, dict) and ans.get('ok') is True

    def propose(self, week: str, questions: list[dict]) -> list[str]:
        ans = self._rpc('god_decision_propose', {'p_key': self.key, 'p_week': week, 'p_questions': questions})
        ids = ans.get('ids') if isinstance(ans, dict) and ans.get('ok') else None
        if not isinstance(ids, list) or len(ids) != len(questions):
            raise JourneyError('god_decision_propose: no ids')
        return [str(i) for i in ids]


def facts(snap: dict) -> dict:
    """The snapshot as source-id facts (same shape as the CDN facts; the rule checker demands citations)."""
    f: dict[str, str] = {}
    for n in snap['numbers']:
        prev = f' (last week: {n["prev"]}{n["unit"]})' if n['prev'] is not None else ''
        f[f'journey#number:{n["id"]}'] = f'Public number: {n["label"]} = {n["value"]}{n["unit"]}{prev}.'
    for k in LISTS:
        for i, x in enumerate(snap[k]):
            line = f'{SINGULAR[k]} ({x.get("date", "")}): {x["title"]}'
            if x.get('why'):
                line += f'. Why: {x["why"]}'
            if x.get('outcome'):
                line += f'. Outcome: {x["outcome"]}'
            f[f'journey#{k}:{i}'] = line
    return f


def week_number(snap: dict, monday, start: str) -> int:
    import datetime as dt
    if isinstance(snap.get('week_number'), (int, float)) and snap['week_number'] > 0:
        return int(snap['week_number'])
    return max(1, (monday - dt.date.fromisoformat(start)).days // 7 + 1)
