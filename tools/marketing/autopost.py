#!/usr/bin/env python3
"""Automatic posting of OUR OWN videos (with sound) to the founder's OWN accounts, through the official APIs.
YouTube Shorts: ap_youtube.py. Facebook + Instagram Reels: ap_meta.py. TikTok: not here (its rules refuse this use, see
docs/claude/AUTO_POST_DOCS_CHECK.md); those videos stay by hand. Guide for the founder: docs/claude/AUTO_POST_RUNBOOK.md.

Once a day, each platform alone:
  1. switched on? every setting there? (a missing setting = that platform refuses and says which one)
  2. the next video this platform never had: allowed by the pipeline, not one of the "never" list, sound check passed
  3. the memory is written BEFORE the upload ("trying") and after it. A run that finds an old "trying" does not know what
     happened: it never sends that video again and tells the founder.
  4. a clear "no" = nothing was published: tried again later, at most 3 times. An unclear answer = never tried again.
A platform that fails does not stop the others. The public log shows totals only.
After posting, the NEXT 10 videos of each platform that is on are made ready (founder, 27 Dec 2026): sound added and checked, caption in every
chosen language, the finished file kept in the private bucket. So a day without the sound tool still has its video. Fewer than 10 = Telegram.

  python tools/marketing/autopost.py              # what the job runs
  python tools/marketing/autopost.py --dry-run    # shows (on Telegram) what would be posted; uploads and saves nothing
  python tools/marketing/autopost.py --only facebook,instagram   # ONE post on each now, also when the switches are off (still once a day)
"""
from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import os
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import decisions as D  # noqa: E402
import posting as P  # noqa: E402
import video_sound as S  # noqa: E402

PLAY = 'https://play.google.com/store/apps/details?id=com.kampuslink.kampuslink'
YES, NO = ('yes', 'true'), ('no', 'false')


class No(Exception):
    """A clear no: NOTHING was published. The text is ours and safe to show. stop=True: do not try again today."""

    def __init__(self, why: str, stop: bool = False):
        super().__init__(why)
        self.stop = stop


class Unclear(Exception):
    """Nobody knows if it was published. Never try this video again on this platform. The text is ours and safe to show."""


class NetError(Exception):
    """No answer (or a cut connection)."""


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **k):  # a key must never follow a redirect; 308 also means "go on" for YouTube
        return None


_open = urllib.request.build_opener(_NoRedirect).open


def http(method: str, url: str, headers=None, body: bytes | None = None, timeout: int = 60):
    """(code, headers, bytes). Raises NetError without any detail (an address can hold a key)."""
    req = urllib.request.Request(url, data=body, headers=headers or {}, method=method)
    try:
        with _open(req, timeout=timeout) as r:
            return r.status, r.headers, r.read()
    except urllib.error.HTTPError as e:
        try:
            return e.code, e.headers, e.read()
        except Exception:
            return e.code, e.headers, b''
    except Exception:
        raise NetError('no answer') from None


def as_json(raw: bytes) -> dict:
    try:
        x = json.loads(raw.decode('utf-8'))
        return x if isinstance(x, dict) else {}
    except ValueError:
        return {}


def word(x) -> str:
    """An error code from a platform, safe to show: letters, digits, _ only, short."""
    x = str(x or '')
    return x if re.fullmatch(r'[A-Za-z0-9_]{1,50}', x) else 'unknown reason'


# ---------------------------------------------------------------------------------------------------------------- settings

def on(env, name: str) -> bool:
    return (env.get(name) or '').strip().lower() == 'true'


def yes_no(env, name: str) -> bool | None:
    v = (env.get(name) or '').strip().lower()
    return True if v in YES else False if v in NO else None


def languages(env) -> list[str] | None:
    v = re.sub(r'\s', '', (env.get('AUTO_POST_CAPTIONS') or '').lower())
    return {'fr': ['fr'], 'ar': ['ar'], 'fr+ar': ['fr', 'ar'], 'ar+fr': ['ar', 'fr']}.get(v)


def missing_settings(platform, env) -> list[str]:
    out = [f'{n} (yes or no)' for n in platform.yes_no_settings if yes_no(env, n) is None]
    if languages(env) is None:
        out.append('AUTO_POST_CAPTIONS (fr, or fr+ar)')
    return out


# ---------------------------------------------------------------------------------------------------------------- texts

def post_text(v: dict, cfg: dict, langs: list[str], max_tags: int = 30) -> dict | None:
    """{title, text} for one video (None: a chosen language has no caption). title = the first caption line."""
    caps = {'fr': P.french(v, cfg), 'ar': v['caption'].strip()}
    caps = [caps[x] for x in langs]
    if not all(caps):
        return None
    tags = (cfg['fr_hashtags'] if 'fr' in langs else []) + (P.hashtags(v, cfg).split() if 'ar' in langs else [])
    tags = list(dict.fromkeys(tags))[:max_tags]
    return {'title': caps[0].split('\n')[0].strip(), 'text': '\n\n'.join([*caps, f'Fhemt (Google Play) : {PLAY}', ' '.join(tags)])}


# ---------------------------------------------------------------------------------------------------------------- memory + choice

def new_memory() -> dict:
    return {'version': 1, 'platforms': {}, 'alerts': {}, 'ready': {}}


def part(mem: dict, name: str) -> dict:
    return mem['platforms'].setdefault(name, {'seen': None, 'by_hand': [], 'videos': {}})


def used_today(p: dict, day: str) -> int:
    """Everything that is, or may be, on the platform today."""
    return sum(x['day'] == day and x['state'] in ('trying', 'done', 'unclear') for x in p['videos'].values())


def maybe_by_hand(state: dict) -> set:
    """What may be on the platforms already, by hand: posted, scheduled, in a weekly batch, or sent to him without an answer."""
    offered = P.last_dates({**state, 'posted': {}, 'planned': {}})
    return set(state['posted']) | P.planned_ids(state) | {i for i, d in offered.items() if (state['skipped'].get(i) or '') < d}


def switched_on(p: dict, state: dict, day: str) -> None:
    """First day, or again after 3 days without this job: he posted there by hand until now, so remember those videos."""
    last = p.get('seen')
    if not last or (dt.date.fromisoformat(day) - dt.date.fromisoformat(last)).days > 3:
        p['by_hand'] = sorted(set(p.get('by_hand') or []) | maybe_by_hand(state))
    p['seen'] = day


def choose(manifest: dict, state: dict, cfg: dict, p: dict, not_posted=()) -> list[dict]:
    """The videos this platform can still get, best first."""
    never, tries = set(cfg['auto_post']['never']), cfg['auto_post']['tries']
    order = {i: k for k, i in enumerate(cfg['drafts']['order'])}
    out = []
    for k, v in enumerate(P.videos(manifest)):
        old = p['videos'].get(v['id'])
        if v['id'] in never or not P.allowed(v, state) or v.get('posted_at'):
            continue
        if old and (old['state'] != 'no' or old['tries'] >= tries):
            continue
        if v['id'] in p['by_hand'] and v['id'] not in not_posted:
            continue
        out.append((order.get(v['id'], 10_000 + k), v))
    return [v for _, v in sorted(out, key=lambda x: x[0])]


# ---------------------------------------------------------------------------------------------------------------- the run

class AutoPost:
    def __init__(self, cfg, env, bot, masters, store, platforms, dry=False, now=lambda: dt.datetime.now(P.ALGIERS), sound=S.make,
                 sound_ok=S.self_check, force=False):
        self.cfg, self.env, self.bot, self.masters, self.store, self.platforms = cfg, env, bot, masters, store, platforms
        self.dry, self.now, self.sound, self.sound_ok = dry, now, sound, sound_ok
        self.force = force  # he asked for one post now: switches and hours do not count, everything else does
        self.key = cfg['auto_post']['memory_key']
        self.log = {k: 0 for k in ('posted', 'private', 'refused', 'failed', 'unclear', 'waiting', 'off', 'empty', 'would post')}
        self.ready = {}  # the videos with their sound, made once for all platforms

    # Telegram: a lost message must never stop or repeat a post
    def tell(self, text: str, once: str = ''):
        day = self.now().date().isoformat()
        if once and self.mem['alerts'].get(once) == day and not self.dry:
            return
        for _ in range(2):
            if self.bot.call('sendMessage', {'chat_id': self.bot.chat, 'text': ('DRY RUN, nothing posted. ' if self.dry else '')
                                             + text[:3900], 'disable_web_page_preview': True}).get('ok'):
                if once:
                    self.mem['alerts'][once] = day
                return
        self.log['telegram lost'] = self.log.get('telegram lost', 0) + 1

    def load(self):
        man = self.masters.get(self.cfg['manifest_key'])
        if man is None:
            raise RuntimeError('the video list is not in the private bucket')
        self.manifest = json.loads(man.decode('utf-8'))
        st, mem = self.store.get(self.cfg['state_key']), self.store.get(self.key)
        self.state = {**P.new_state(), **(json.loads(st.decode('utf-8')) if st else {})}
        self.mem = {**new_memory(), **(json.loads(mem.decode('utf-8')) if mem else {})}

    def save(self):
        if not self.dry:
            self.store.put(self.key, json.dumps(self.mem, ensure_ascii=False, indent=1).encode('utf-8'))

    def run(self) -> dict:
        self.load()
        for pf in self.platforms:
            if not self.dry and not self.force and not (on(self.env, 'AUTO_POST_LIVE') and on(self.env, pf.switch)):
                self.log['off'] += 1
                continue
            try:
                self.one(pf)
            except S.NoTool:
                self.log['failed'] += 1
                self.tell(f'{pf.label}: the sound check cannot run, so nothing was posted. It tries again by itself.', f'{pf.name}:tool')
            except Exception as e:  # this platform only; the others go on
                self.log['failed'] += 1
                self.tell(f'{pf.label}: nothing more was done today ({P.safe_reason(e)}). The other platforms go on.', f'{pf.name}:error')
            try:
                self.fill(pf)
            except Exception as e:  # never in the way of a post
                self.log['queue error'] = self.log.get('queue error', 0) + 1
                self.tell(f'{pf.label}: the next videos could not be made ready ({P.safe_reason(e) if not isinstance(e, S.NoTool) else "the sound tool is missing"}). '
                          'It tries again tomorrow.', f'{pf.name}:queue error')
        self.save()
        return self.log

    def lost_runs(self, pf, p: dict):
        """A run was cut between "trying" and the answer."""
        for vid, x in p['videos'].items():
            if x['state'] == 'trying':
                x['state'] = 'unclear'
                self.log['unclear'] += 1
                self.save()
                self.tell(f'{pf.label}: the last run was cut while it was posting {vid}. I do not know if it is online, and I will not '
                          f'send it there again. Please look: {pf.look}')

    def one(self, pf):
        now, day = self.now(), self.now().date().isoformat()
        p = part(self.mem, pf.name)
        if not self.dry:
            self.lost_runs(pf, p)
        want = missing_settings(pf, self.env)
        if want:
            self.log['refused'] += 1
            self.tell(f'{pf.label}: not posting. Please choose first: {"; ".join(want)}. See AUTO_POST_RUNBOOK.md, "Your choices".',
                      f'{pf.name}:settings')
            if not self.dry:
                return
        keys = [k for k in pf.secrets if not (self.env.get(k) or '').strip()]
        if keys and not self.dry:
            self.log['refused'] += 1
            self.tell(f'{pf.label}: not connected yet (missing: {", ".join(keys)}). See AUTO_POST_RUNBOOK.md, "Connect".', f'{pf.name}:keys')
            return
        if not self.dry:
            ends = pf.warnings(now)
            if ends:  # Facebook and Instagram share one key: said once a day for both
                self.tell(f'{pf.key_label}: {" ".join(ends)}', f'{pf.key_name}:key end')
        switched_on(p, self.state, day)
        c = self.cfg['auto_post']
        if not self.dry and used_today(p, day) >= min(c['per_day'].get(pf.name, 1), c['most_per_day']):
            self.log['waiting'] += 1
            if self.force:
                self.tell(f'{pf.label}: it already had its video today, so nothing was posted.')
            return
        if not self.dry and not self.force and not P.at(now, c['from']) <= now <= P.at(now, c['until']):
            self.log['waiting'] += 1
            return
        ids = {x.strip().upper() for x in (self.env.get('AUTO_POST_NOT_POSTED') or '').split(',') if x.strip()}
        for v in choose(self.manifest, self.state, self.cfg, p, ids):
            text = post_text(v, self.cfg, languages(self.env) or ['fr'], pf.max_tags)
            data = self.video(v) if text else None
            if data is None:
                continue
            if self.dry:
                self.log['would post'] += 1
                self.tell(f'{pf.label} would get {v["id"]}, with sound, {len(data) / 1e6:.1f} MB.\n\n{pf.preview(text, self.env)}')
            else:
                self.send(pf, p, v, data, text, day)
            return
        self.log['empty'] += 1
        last = self.mem['alerts'].get(f'{pf.name}:empty') or ''
        if last <= (now.date() - dt.timedelta(days=7)).isoformat() or self.dry:
            self.tell(f'{pf.label}: no video left that it never had. The same video is never posted twice. '
                      + P.teacher_line(self.manifest, self.state), f'{pf.name}:empty')

    def video(self, v: dict) -> bytes | None:
        """The video with its sound; None = it did not pass (the daily drafts tell him about it)."""
        if v['id'] not in self.ready:
            kept = self.kept(v)
            if kept is not None:
                self.ready[v['id']] = kept
                return kept
            data = self.masters.get(v['key'])
            try:
                self.ready[v['id']] = None if data is None else self.sound(data, v['id'])
            except S.SilentVideo:
                self.sound_ok()  # raises NoTool if the tool is wrong, not the video
                self.ready[v['id']] = None
        return self.ready[v['id']]

    # the queue: finished files in the private bucket
    def recipe(self, v: dict) -> str:
        """Changes when the video or our music changes: then the kept file is made again."""
        tune = S.music_for(v['id'])
        return f'{v["key"]}:{v.get("size_bytes")}:{tune.name}:{tune.stat().st_size}'

    def kept(self, v: dict) -> bytes | None:
        x = self.mem['ready'].get(v['id'])
        if not x or x.get('recipe') != self.recipe(v):
            return None
        data = self.store.get(self.cfg['auto_post']['ready_folder'] + v['id'] + '.mp4')
        return data if data and hashlib.sha256(data).hexdigest() == x.get('sha') else None

    def fill(self, pf):
        """Makes the next videos of this platform ready, and says when there are too few."""
        c, p = self.cfg['auto_post'], part(self.mem, pf.name)
        want, langs = c['ready'], languages(self.env)
        if not want or missing_settings(pf, self.env):
            return  # one() already told him
        ids = {x.strip().upper() for x in (self.env.get('AUTO_POST_NOT_POSTED') or '').split(',') if x.strip()}
        good, left = [], 0
        for v in choose(self.manifest, self.state, self.cfg, p, ids):
            if not post_text(v, self.cfg, langs, pf.max_tags):
                continue
            if len(good) < want:
                x = self.mem['ready'].get(v['id']) or {}
                if x.get('recipe') != self.recipe(v) or (x.get('day') or '') < (self.now().date() - dt.timedelta(days=14)).isoformat():
                    data = self.video(v)
                    if data is None:
                        continue
                    if not self.dry:
                        self.store.put(c['ready_folder'] + v['id'] + '.mp4', data)
                        self.mem['ready'][v['id']] = {'recipe': self.recipe(v), 'sha': hashlib.sha256(data).hexdigest(), 'day': self.now().date().isoformat()}
                        self.save()
                    self.ready.pop(v['id'], None)  # keep the memory of the machine small
                good.append(v['id'])
            left += 1
        self.log['ready'] = self.log.get('ready', 0) + len(good)
        label = {True: 'on', False: 'OFF', None: 'not needed'}[next((yes_no(self.env, n) for n in pf.yes_no_settings if '_AI_' in n), None)]
        if self.dry:
            self.tell(f'{pf.label}: the next {len(good)} videos are ready (sound checked, captions {"+".join(langs)}, AI label {label}): '
                      f'{", ".join(good) or "none"}. {left} left in all.')
        elif len(good) < want:
            last = self.mem['alerts'].get(f'{pf.name}:queue') or ''
            if len(good) <= 3 or last <= (self.now().date() - dt.timedelta(days=3)).isoformat():
                self.tell(f'{pf.label}: only {len(good)} videos left, the rule is {want}. After {len(good)} days nothing goes out there. '
                          + P.teacher_line(self.manifest, self.state), f'{pf.name}:queue')

    def send(self, pf, p, v, data, text, day):
        vid = v['id']
        before = p['videos'].get(vid)
        x = p['videos'][vid] = {'state': 'trying', 'day': day, 'tries': (before or {}).get('tries', 0) + 1}
        try:
            self.save()
        except Exception:  # no memory = no upload
            p['videos'].pop(vid)
            if before:
                p['videos'][vid] = before
            raise
        try:
            r = pf.post(data, text)
            x.update(state='done', id=r['id'], public=r['public'], link=r['link'])
        except No as e:
            x['state'] = 'no'
            left = 0 if e.stop else self.cfg['auto_post']['tries'] - x['tries']
            if e.stop:
                x['tries'] -= 1  # not the fault of this video
            self.save()
            self.log['failed'] += 1
            self.tell(f'{pf.label}: {vid} was not posted: {e}. Nothing is online. '
                      + ('It tries again tomorrow.' if e.stop else 'It tries again by itself.' if left > 0 else 'I leave this video out from now on.'))
            return
        except Exception as e:  # also a mistake in our own code: after the start, nobody knows
            x['state'] = 'unclear'
            self.save()
            self.log['unclear'] += 1
            self.tell(f'{pf.label}: no clear answer for {vid} ({e if isinstance(e, Unclear) else type(e).__name__}). It may or may not be online. '
                      f'I will not send it there again. Please look: {pf.look}')
            return
        self.save()
        self.log['posted' if r['public'] else 'private'] += 1
        self.tell(f'{pf.label}: {vid} is online. {r["link"]}' + (f'\n{r["note"]}' if r.get('note') else '') if r['public'] else
                  f'{pf.label}: {vid} was uploaded, but it is not public. {r["note"]}\n{r["link"]}')


def public_line(log: dict) -> str:
    return 'auto-post: ' + ', '.join(f'{k} {n}' for k, n in log.items())


def platforms(env) -> list:
    import ap_meta
    import ap_youtube
    return [ap_youtube.YouTube(env), ap_meta.Facebook(env), ap_meta.Instagram(env)]


def main(argv=None, env=os.environ) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--dry-run', action='store_true')
    ap.add_argument('--only', default='', help='youtube, facebook, instagram (with commas)')
    a = ap.parse_args(argv)
    only = [x for x in a.only.split(',') if x]
    pfs = [p for p in platforms(env) if not only or p.name in only]
    if len(only) > len(pfs):
        ap.error('--only: unknown name')
    if not a.dry_run and not only and not (on(env, 'AUTO_POST_LIVE') and any(on(env, p.switch) for p in pfs)):
        print('auto-post: switched off')
        return 0
    import r2
    cfg, bot, acct = P.load_config(env), D.Bot(env), env.get('CLOUDFLARE_ACCOUNT_ID', '')
    masters = r2.Bucket(acct, env.get('VIDEO_R2_KEY_ID', ''), env.get('VIDEO_R2_SECRET', ''), cfg['masters_bucket'], read_only=True,
                        prefix='social/')
    store = r2.Bucket(acct, env.get('BRAIN_R2_ACCESS_KEY_ID', ''), env.get('BRAIN_R2_SECRET', ''), cfg['state_bucket'],
                      prefix=cfg['state_prefix'], read_only=a.dry_run)
    if not (bot.ready and masters.ready and store.ready):
        print('auto-post: the Telegram or storage secrets are missing, nothing done')
        return 1
    try:
        log = AutoPost(cfg, env, bot, masters, store, pfs, dry=a.dry_run, force=bool(only)).run()
    except Exception as e:
        print(f'auto-post failed: {P.safe_reason(e)}')
        return 1
    print(public_line(log))
    return 0


if __name__ == '__main__':
    sys.exit(main())
