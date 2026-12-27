#!/usr/bin/env python3
"""Once a day, for the founder (Telegram): 1) which keys end soon or do not work, 2) the next step of the release.
Founder, 27 Dec 2026: "Telegram alert 7 days before any key expires" and "Telegram line for each step".

It only READS (GET requests; Google's own key renewal call for YouTube) and writes its memory, one small private file. It never
switches anything: latest_build, GE and LP are opened by the founder with the SQL that this message names.
PUBLIC REPO: the log shows totals only. No key, no date and no name of a broken key is printed.

  python tools/watch/watch.py            # what the job runs
  python tools/watch/watch.py --all      # Telegram gets the whole list and the present step again
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE.parent / 'marketing'), str(HERE.parent / 'autopilot')]
import r2  # noqa: E402

ALGIERS = dt.timezone(dt.timedelta(hours=1))
MEMORY = 'social_state/watch.json'
CDN = 'https://files.kampus-link.com/'
PLAY = 'https://play.google.com/store/apps/details?id=com.kampuslink.kampuslink&hl=en'
SOON = 7
STEP_AGAIN = 3  # days between two reminders of the same release step
DEAD, OK, UNKNOWN = 'does not work any more', 'ok', 'could not be checked today'
GE_NEW, LP_NEW = (3021, 3022, 3023, 3024), (3025, 3026, 3027, 3029, 3030, 3031)


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **k):  # a key must never follow a redirect
        return None


def http(url, headers=None, body=None, redirect=False):
    """(code, headers, text). code 0 = no answer. Never raises, never prints."""
    req = urllib.request.Request(url, data=body, headers={'user-agent': 'fhemt-watch', **(headers or {})})
    op = urllib.request.build_opener() if redirect else urllib.request.build_opener(_NoRedirect)
    for _ in range(3):
        try:
            with op.open(req, timeout=30) as r:
                return r.status, {k.lower(): v for k, v in r.headers.items()}, r.read(6_000_000).decode('utf-8', 'replace')
        except urllib.error.HTTPError as e:
            return e.code, {k.lower(): v for k, v in (e.headers or {}).items()}, (e.read(4000) if e.fp else b'').decode('utf-8', 'replace')
        except (OSError, ValueError):
            continue
    return 0, {}, ''


def js(text):
    try:
        return json.loads(text)
    except ValueError:
        return None


def day_of(text) -> dt.date | None:
    m = re.match(r'(\d{4})-(\d{2})-(\d{2})', str(text or ''))
    try:
        return dt.date(*map(int, m.groups())) if m else None
    except ValueError:
        return None


# ------------------------------------------------------------------------------------------------------------------- 1) keys
# each check returns (state, end day or None); state = OK, DEAD or UNKNOWN

def github_key(token, get=http):
    code, h, _ = get('https://api.github.com/repos/Broeshasha/kampus-site', {'authorization': f'Bearer {token}', 'accept': 'application/vnd.github+json'})
    if code == 401:
        return DEAD, None
    return (OK if code in (200, 403, 404) else UNKNOWN), day_of(h.get('github-authentication-token-expiration'))


def cloudflare_key(token, get=http, account=''):
    head = {'authorization': f'Bearer {token}'}
    code, _, text = get('https://api.cloudflare.com/client/v4/user/tokens/verify', head)
    if code in (400, 401, 403) and account:  # a key that belongs to the account, not to the person, is checked at another address
        code, _, text = get(f'https://api.cloudflare.com/client/v4/accounts/{account}/tokens/verify', head)
    r = (js(text) or {}).get('result') or {}
    if code in (400, 401, 403) or r.get('status') in ('disabled', 'expired'):
        return DEAD, None
    return (OK if code == 200 else UNKNOWN), day_of(r.get('expires_on'))


def r2_key(env, key_id, secret, bucket, make=r2.Bucket):
    b = make(env.get('CLOUDFLARE_ACCOUNT_ID', ''), env.get(key_id, ''), env.get(secret, ''), bucket, read_only=True)
    try:
        b.get('social/watch-key-check')  # not there on purpose: "not found" proves that the key opens the bucket
        return OK, None
    except r2.R2Error as e:
        return (DEAD if re.search(r'HTTP 40[013]', str(e)) else UNKNOWN), None


def meta_key(token, get=http, today=None):
    code, _, text = get('https://graph.facebook.com/v27.0/debug_token?' + urllib.parse.urlencode({'input_token': token}),
                        {'authorization': f'Bearer {token}'})
    d = (js(text) or {}).get('data') or {}
    if d.get('is_valid') is False:
        return DEAD, None
    if d.get('is_valid'):
        ends = [dt.datetime.fromtimestamp(t, ALGIERS).date() for t in (d.get('expires_at'), d.get('data_access_expires_at'))
                if isinstance(t, int) and t > 0]
        return OK, min(ends, default=None)
    code, _, text = get('https://graph.facebook.com/v27.0/me?fields=id', {'authorization': f'Bearer {token}'})
    err = (js(text) or {}).get('error') or {}
    return (OK if code == 200 else DEAD if err.get('code') == 190 else UNKNOWN), None


def youtube_key(env, get=http):
    body = urllib.parse.urlencode({'client_id': env['YT_CLIENT_ID'].strip(), 'client_secret': env['YT_CLIENT_SECRET'].strip(),
                                   'refresh_token': env['YT_REFRESH_TOKEN'].strip(), 'grant_type': 'refresh_token'}).encode()
    code, _, text = get('https://oauth2.googleapis.com/token', {'content-type': 'application/x-www-form-urlencoded'}, body)
    j = js(text) or {}
    if code == 200:
        left = j.get('refresh_token_expires_in')
        return OK, (dt.datetime.now(ALGIERS) + dt.timedelta(seconds=left)).date() if isinstance(left, int) else None
    return (DEAD if j.get('error') in ('invalid_grant', 'invalid_client', 'unauthorized_client') else UNKNOWN), None


def gemini_key(key, get=http):
    code, _, text = get('https://generativelanguage.googleapis.com/v1beta/models?pageSize=1', {'x-goog-api-key': key})
    return (OK if code == 200 else DEAD if code in (401, 403) or 'API_KEY_INVALID' in text or 'expired' in text.lower() else UNKNOWN), None


def supabase_key(env, name, get=http):
    k = env[name].strip()
    h = {'apikey': k, **({'authorization': f'Bearer {k}'} if k.startswith('eyJ') else {})}
    code, _, _ = get(env['SUPABASE_URL'].strip().rstrip('/') + '/rest/v1/app_config?select=key&limit=1', h)
    return (OK if code in (200, 206) else DEAD if code == 401 else UNKNOWN), None


def domain(name='kampus-link.com', get=http):
    code, _, text = get(f'https://rdap.verisign.com/com/v1/domain/{name}')
    ends = [day_of(e.get('eventDate')) for e in (js(text) or {}).get('events', []) if e.get('eventAction') == 'expiration']
    return (OK, ends[0]) if code == 200 and ends and ends[0] else (UNKNOWN, None)


def by_hand(text) -> dict:
    """KEY_DATES = 'BRAIN_R2=2027-12-19, VIDEO_R2=2027-12-24': dates that only the founder can read."""
    out = {}
    for part in re.split(r'[,;\n]', text or ''):
        name, _, d = part.partition('=')
        if name.strip() and day_of(d.strip()):
            out[name.strip().upper()] = day_of(d.strip())
    return out


# name: (what stops, how to renew = part of KEYS_RENEW.md)
STOPS = {
    'DOMAIN': ('kampus-link.com. Without it the app loses its lessons and the website stops', 'part 1'),
    'KAMPUS_SITE_TOKEN': ('the weekly marketing pack', 'part 3'),
    'CLOUDFLARE_API_TOKEN': ('the backup, the database autopilot and new Daily 5 files', 'part 4'),
    'BACKUP_R2': ('the database backup', 'part 5'), 'BRAIN_R2': ('the Brain night job and the memory of the posting', 'part 5'),
    'VIDEO_R2': ('the social videos', 'part 5'), 'META': ('the Instagram posts', 'part 6'), 'YOUTUBE': ('the YouTube posts', 'part 7'),
    'GEMINI_API_KEY': ('the texts of the weekly marketing pack', 'part 8'),
    'SUPABASE_SECRET_KEY': ('the night jobs', 'part 9'), 'SUPABASE_ANON_KEY': ('Daily 5 and the Telegram posts', 'part 9'),
}


def keys(env, get=http, make=r2.Bucket) -> dict:
    has = lambda *n: all((env.get(x) or '').strip() for x in n)  # noqa: E731
    jobs = {'DOMAIN': lambda: domain(get=get)}
    if has('KAMPUS_SITE_TOKEN'):
        jobs['KAMPUS_SITE_TOKEN'] = lambda: github_key(env['KAMPUS_SITE_TOKEN'].strip(), get)
    if has('CLOUDFLARE_API_TOKEN'):
        jobs['CLOUDFLARE_API_TOKEN'] = lambda: cloudflare_key(env['CLOUDFLARE_API_TOKEN'].strip(), get, (env.get('CLOUDFLARE_ACCOUNT_ID') or '').strip())
    for n, a, b, bucket in (('BACKUP_R2', 'BACKUP_R2_ACCESS_KEY_ID', 'BACKUP_R2_SECRET', 'kl-db-backup'),
                            ('BRAIN_R2', 'BRAIN_R2_ACCESS_KEY_ID', 'BRAIN_R2_SECRET', 'kl-brain-private'),
                            ('VIDEO_R2', 'VIDEO_R2_KEY_ID', 'VIDEO_R2_SECRET', 'fhemt-video-masters')):
        if has(a, b, 'CLOUDFLARE_ACCOUNT_ID'):
            jobs[n] = lambda a=a, b=b, bucket=bucket: r2_key(env, a, b, bucket, make)
    if has('FB_PAGE_TOKEN'):
        jobs['META'] = lambda: meta_key(env['FB_PAGE_TOKEN'].strip(), get)
    if has('YT_CLIENT_ID', 'YT_CLIENT_SECRET', 'YT_REFRESH_TOKEN'):
        jobs['YOUTUBE'] = lambda: youtube_key(env, get)
    if has('GEMINI_API_KEY'):
        jobs['GEMINI_API_KEY'] = lambda: gemini_key(env['GEMINI_API_KEY'].strip(), get)
    for n in ('SUPABASE_SECRET_KEY', 'SUPABASE_ANON_KEY'):
        if has(n, 'SUPABASE_URL'):
            jobs[n] = lambda n=n: supabase_key(env, n, get)
    hand, out = by_hand(env.get('KEY_DATES')), {}
    for n, f in jobs.items():
        try:
            state, end = f()
        except Exception:
            state, end = UNKNOWN, None
        known = [d for d in (end, hand.pop(n, None)) if d]
        out[n] = {'state': state, 'end': min(known, default=None)}
    for n, d in hand.items():  # a key only he knows about
        out[n] = {'state': OK, 'end': d}
    return out


def key_lines(found: dict, today: dt.date) -> list[str]:
    out = []
    for n, x in found.items():
        what, part = STOPS.get(n, ('the job that uses it', ''))
        guide = f' How: KEYS_RENEW.md, {part}.' if part else ' How: KEYS_RENEW.md.'
        label = 'The domain' if n == 'DOMAIN' else f'The key {n}'
        left = (x['end'] - today).days if x['end'] else None
        if x['state'] == DEAD:
            out.append(f'{label} {DEAD}. It stops: {what}.{guide}')
        elif left is not None and (left <= SOON or n == 'DOMAIN' and left <= 45 and left % 7 == 0):
            when = f'ended on {x["end"]:%d %B %Y}' if left < 0 else f'ends in {left} days ({x["end"]:%d %B %Y})'
            note = ' If automatic renewal is on and the card works, you have nothing to do.' if n == 'DOMAIN' else ''
            out.append(f'{label} {when}. It stops: {what}.{note}{guide}')
    return out


def key_list(found: dict) -> str:
    rows = [f'{n}: {x["state"]}' + (f', ends {x["end"]:%d %B %Y}' if x['end'] else ', no end date known') for n, x in found.items()]
    return ('Your keys today:\n' + '\n'.join(rows) + '\n"no end date known": read the date on the page of the key and write it in KEY_DATES (KEYS_RENEW.md, part 10). '
            'GH_DISPATCH_TOKEN is checked by kl-push every night at 04:15.')


# ---------------------------------------------------------------------------------------------------------------- 2) release

def copy(name):
    return f'PowerShell: Get-Content -Raw -Encoding UTF8 C:\\kampuslink\\backend\\sql\\{name}.sql | Set-Clipboard'


def facts(env, today, get=http) -> dict | None:
    """What is true now. None = the database did not answer (then nothing is said)."""
    k, base = env['SUPABASE_SECRET_KEY'].strip(), env['SUPABASE_URL'].strip().rstrip('/') + '/rest/v1/'
    h = {'apikey': k, **({'authorization': f'Bearer {k}'} if k.startswith('eyJ') else {})}

    def rows(path):
        code, _, text = get(base + path, h)
        r = js(text)
        if code not in (200, 206) or not isinstance(r, list):
            raise LookupError
        return r
    try:
        conf = {r['key']: r['value'] for r in rows('app_config?select=key,value&key=in.(latest_build,daily5_only_subjects,social_notes)')}
        offers = {int(r['speciality_id']) for r in rows('kl_offers?select=speciality_id,year,enabled') if r.get('enabled') and r.get('year') == '3AS'}
        links = {(int(r['speciality_id']), int(r['module_id'])) for r in rows('kl_module_links?select=speciality_id,module_id&speciality_id=in.(77,78)')}
        rel = {int(r['module_id']): r for r in rows('content_v2_releases?select=module_id,state,rev,cdn_rev&module_id=gte.3021&module_id=lte.3031')}
    except (LookupError, KeyError, TypeError, ValueError):
        return None
    only = conf.get('daily5_only_subjects') if isinstance(conf.get('daily5_only_subjects'), dict) else {}
    _, _, page = get(PLAY, redirect=True)
    m = re.search(r'\[\[\["(\d+(?:\.\d+)+)"\]\]', page)
    d5 = lambda s: get(f'{CDN}v1/daily5/{s}/{(today + dt.timedelta(days=1)).isoformat()}.json')[0] == 200  # noqa: E731
    live = lambda i: (rel.get(i) or {}).get('state') == 'live' and rel[i].get('cdn_rev') == rel[i].get('rev')  # noqa: E731
    return {'play': m[1] if m else None, 'latest_build': conf.get('latest_build') if isinstance(conf.get('latest_build'), int) else 0,
            'notes_on': conf.get('social_notes') not in (False, None),
            'ge_open': 77 in offers, 'lp_open': 78 in offers,
            'ge': {'Daily 5 file of tomorrow': d5('ge'), 'five shared subjects': {(77, i) for i in (3005, 3007, 3008, 3009, 3020)} <= links},
            'ge_after': {'Daily 5 list': 'ge' in only},
            'lp': {'six subjects live on Cloudflare': all(map(live, LP_NEW)), 'Islamic sciences hidden': not live(3028) and (rel.get(3028) or {}).get('state') != 'live',
                   'Daily 5 file of tomorrow': d5('lp'), 'three shared subjects': {(78, i) for i in (3005, 3007, 3009)} <= links},
            'lp_after': {'Daily 5 list': 'lp' in only}}


def checks(d: dict) -> str:
    return ', '.join(f'{k}: {"yes" if v else "NO"}' for k, v in d.items())


def release_step(f: dict, code: int, name: str) -> tuple[str, str]:
    """(step id, message). The id changes when a step is done."""
    up = lambda v: [int(x) for x in v.split('.')]  # noqa: E731
    if f['latest_build'] < code and not (f['play'] and up(f['play']) >= up(name)):
        return 'wait', f'Release {name}: Play does not show it to everybody yet. Nothing to do.'
    if f['latest_build'] < code:
        return 'card', (f'Release {name}, STEP 1 of 3. The Play page shows {name}. Look in Play Console > Production: is the rollout at 100 %, with no crash problem? '
                        f'Only then run this line in the Supabase SQL Editor. Old versions then show the "New version" card:\n\n'
                        f"insert into public.app_config (key, value) values ('latest_build', '{code}'::jsonb) on conflict (key) do update set value = excluded.value, updated_at = now();")
    if not f['ge_open']:
        ok = all(f['ge'].values())
        return 'ge' + ('' if ok else ' blocked'), (
            f'Release {name}: step 1 is done (latest_build = {f["latest_build"]}).\nSTEP 2 of 3: open GE. My checks: {checks(f["ge"])}.\n'
            + (f'1) {copy("229_GE_OPEN")} , paste in the SQL Editor, Run. Good = ready true.\n2) The same with 230_TEST_GE_OPEN. Good = a red message with ALL 4 PASSED.'
               if ok else 'One check says NO: do not open GE yet. Wait one day, then ask a developer.'))
    ge = f'GE is open. Check: {checks(f["ge_after"])}.'
    if not f['lp_open']:
        ok = all(f['lp'].values())
        return 'lp' + ('' if ok else ' blocked'), (
            f'Release {name}: step 2 is done. {ge}\nSTEP 3 of 3: open LP, best one day after GE. My checks: {checks(f["lp"])}.\n'
            + (f'First the yes of the advisor for 272 and 273 (on 26 December the answer was "not yet"). Then:\n1) {copy("272_LP_OPEN")} , paste, Run. Good = ready true.\n'
               '2) The same with 273_TEST_LP_OPEN. Good = a red message with ALL 6 PASSED.\nNever run 274 or 275.'
               if ok else 'One check says NO: do not open LP yet. Wait one day, then ask a developer.'))
    return 'done', f'Release {name}: all 3 steps are done. {ge} LP is open. Check: {checks(f["lp_after"])}, Islamic sciences hidden: {"yes" if f["lp"]["Islamic sciences hidden"] else "NO"}.'


def release_due(mem: dict, step: str, today: dt.date) -> bool:
    old = mem.get('release') or {}
    if old.get('step') != step:
        return True
    if step in ('wait', 'done'):
        return False
    return (today - (day_of(old.get('told')) or dt.date.min)).days >= STEP_AGAIN


# ---------------------------------------------------------------------------------------------------------------------- run

def run(env, store, say, today, get=http, make=r2.Bucket, everything=False) -> str:
    raw = store.get(MEMORY)
    mem = (js(raw.decode('utf-8')) if raw else None) or {}
    found = keys(env, get, make)
    lines, day = key_lines(found, today), today.isoformat()
    if lines and (mem.get('keys_told') != day or everything) and say('Keys:\n' + '\n'.join(f'- {x}' for x in lines)):
        mem['keys_told'] = day
    if (everything or mem.get('list_month') != day[:7]) and say(key_list(found)):
        mem['list_month'] = day[:7]
    rel = json.loads((HERE / 'release.json').read_text(encoding='utf-8'))
    f = facts(env, today, get)
    step = 'database did not answer'
    if f:
        step, text = release_step(f, rel['code'], rel['name'])
        if everything or release_due(mem, step, today):
            if say(text):
                mem['release'] = {'step': step, 'told': day}
    mem['last'] = {n: [x['state'], str(x['end'] or '')] for n, x in found.items()}  # private bucket
    store.put(MEMORY, json.dumps(mem).encode())
    n = lambda s: sum(x['state'] == s for x in found.values())  # noqa: E731
    return f'watch: {len(found)} keys, {n(OK)} work, {n(DEAD)} do not, {n(UNKNOWN)} not checked, {len(lines)} messages; release step: {step}'


def main(argv=None, env=os.environ) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--all', action='store_true')
    a = ap.parse_args(argv)
    from alert import send
    store = r2.Bucket(env.get('CLOUDFLARE_ACCOUNT_ID', ''), env.get('BRAIN_R2_ACCESS_KEY_ID', ''), env.get('BRAIN_R2_SECRET', ''),
                      'kl-brain-private', prefix='social_state/')
    if not store.ready or not (env.get('SUPABASE_SECRET_KEY') and env.get('SUPABASE_URL')):
        print('watch: a secret is missing')
        return 1
    print(run(env, store, lambda t: send(t[:3900], info=True), dt.datetime.now(ALGIERS).date(), everything=a.all))
    return 0


if __name__ == '__main__':
    sys.exit(main())
