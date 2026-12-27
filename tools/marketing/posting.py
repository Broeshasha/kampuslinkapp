#!/usr/bin/env python3
"""Daily posting assistant. Sends the founder ready-to-post DRAFTS on Telegram. It NEVER posts to TikTok, Instagram,
YouTube, Facebook, LinkedIn or any other platform: the founder posts by hand.

Every day (Algiers time, founder 24 Dec):
  12:30 / 18:00 / 20:30   a video draft, to post at 13:00 / 18:30 / 21:00. Two private messages:
                          1. the video file (never a public link; the bucket stays private)
                          2. French caption, Arabic caption (marked: needs native check), hashtags, platforms, buttons
  Tuesday + Friday 09:00  a LinkedIn draft (English + French), no numbers
  21:30                   a short report: what was sent, what was posted, what waits for the founder
Which video: drafts.json "order" first (comedy), then the rest. No /ready needed. A SCIENCE video is only sent after
/science-ok <id> (a teacher said it is right). When every video was sent once, ONE a day comes back at 18:30, clearly
marked REPEAT: first the ones never marked as posted, then the posted ones (at least 10 days later).
SOUND (founder, 26 Dec): video_sound.py puts our own music under every video and listens to the result. A video that is
still silent is NOT sent: the founder gets one plain line and the next video.
Commands and buttons are read by the shared reader (bot_updates.py), only from the founder's own private chat.
State (posted / offers / science_ok / weekly plan) lives in social_state/state.json in the private bucket
kl-brain-private (the client below refuses any object outside social_state/).

  python tools/marketing/posting.py                 # what the workflow runs: read buttons/commands, send what is due
  python tools/marketing/posting.py --collect-only  # buttons/commands only (nothing new is sent)
  python tools/marketing/posting.py --draft-now     # one real draft now (it counts as offered)
  python tools/marketing/posting.py --linkedin-now  # the next LinkedIn draft now
  python tools/marketing/posting.py --report-now    # the daily report now
  python tools/marketing/posting.py --week          # the weekly batch now, without waiting for the /week command
  python tools/marketing/posting.py --test-send     # one draft marked TEST; nothing is marked offered or posted
  python tools/marketing/posting.py --check-sound   # every video that can be sent: add the sound, listen, send NOTHING
  python tools/marketing/posting.py --dry-run --manifest m.json [--state s.json] [--at 2026-12-22T12:30] [--show]
      (dry run: nothing sent, nothing saved; --show prints the messages: on your laptop only, never in the workflow)
"""
from __future__ import annotations

import argparse
import datetime as dt
import html
import json
import os
import re
import sys
import time
import urllib.request
import uuid
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import bot_updates as U  # noqa: E402
import decisions as D  # noqa: E402
import video_sound as S  # noqa: E402

ALGIERS = dt.timezone(dt.timedelta(hours=1))  # Algeria: UTC+1 all year (no summer time)
ID = re.compile(r'^[A-Za-z0-9_\-]{1,40}$')
BTN = re.compile(r'^pv:([psa]):([A-Za-z0-9_\-]{1,40}):(\d{4})$')
LI_BTN = re.compile(r'^pv:l:([A-Za-z0-9_\-]{1,40})$')
WEEK_BTN = re.compile(r'^pv:w:(ok|no):(\d{4}-\d{2}-\d{2})$')
HELP = ('Commands:\n/done FH-A02 = posted\n/undone FH-A02 = put it back\n/hold FH-A02 = do not send it\n'
        '/unhold FH-A02 = send it again\n/science-ok T-B1 = a teacher said this science video is right\n/status\n/report\n/week or /week 2')


def by_hand(cfg: dict, env) -> str:
    """The platforms he posts on himself: not the ones that autopost.py serves (else the same video goes there twice)."""
    is_on = lambda n: (env.get(n) or '').strip().lower() == 'true'  # noqa: E731
    auto = [n for n, s in cfg['auto_switches'].items() if is_on('AUTO_POST_LIVE') and is_on(s)]
    left = ', '.join(p for p in cfg['platforms'].split(', ') if p not in auto)
    return left + (f'. NOT {", ".join(auto)}: posted automatically' if auto else '')


def load_config(env=os.environ) -> dict:
    cfg = json.loads((HERE / 'config.json').read_text(encoding='utf-8'))['posting']
    cfg['platforms'] = by_hand(cfg, env)
    return {**cfg, 'drafts': json.loads((HERE / 'drafts.json').read_text(encoding='utf-8'))}


# ----------------------------------------------------------------------------------------------------------------
# pure logic (manifest + state), tested without network

def new_state() -> dict:
    return {'version': 1, 'ready': {}, 'posted': {}, 'skipped': {}, 'offers': {}, 'alerts': {}, 'planned': {},
            'batch': None, 'science_ok': {}, 'held': {}, 'linkedin': {}, 'reports': {},
            'owed': None, 'bad': {}}  # bad = not sent, no good sound or no file: {id: why}


def videos(manifest: dict) -> list[dict]:
    return [normal(v) for v in (manifest.get('videos') or []) if isinstance(v, dict) and ID.match(str(v.get('id', '')))]


def normal(v: dict) -> dict:
    """The video factory's names (schema fhemt-social-1: file, caption_ar, hashtags_base) -> the names used here."""
    return {**v, 'key': v.get('key') or v.get('file') or '', 'caption': v.get('caption') or v.get('caption_ar') or '',
            'hashtags': v.get('hashtags') or v.get('hashtags_base') or []}


def is_science(v: dict) -> bool:
    """Everything that is not clearly general or about the app needs a teacher (unknown = science, the safe side)."""
    return bool(v.get('note_ids') or v.get('hold')) or v.get('subject') not in ('general', 'app')


def is_posted(v: dict, state: dict) -> bool:
    return bool(state['posted'].get(v['id']) or v.get('posted_at'))


def planned_ids(state: dict) -> set:
    """Videos already handed over in a weekly batch: never offered again (unless the batch is cancelled)."""
    return {i for day in state['planned'].values() for i in day.values()}


def allowed(v: dict, state: dict) -> bool:
    """Not on hold, not without sound, and a science video only with a teacher's OK."""
    held = state['held'].get(v['id']) or state['ready'].get(v['id']) is False  # False = an old /hold
    return not (held or state['bad'].get(v['id'])) and (not is_science(v) or bool(state['science_ok'].get(v['id'])))


def can_send(v: dict, state: dict) -> bool:
    return allowed(v, state) and not (is_posted(v, state) or v['id'] in planned_ids(state))


def times_offered(state: dict) -> dict:
    n = {}
    for day in state['offers'].values():
        for ids in day.values():
            for i in ids:
                n[i] = n.get(i, 0) + 1
    return n


def queue(manifest: dict, state: dict, cfg: dict, exclude=()) -> list[dict]:
    """What can be sent, best first: the least offered, then drafts.json "order", then the video list's order."""
    pos = {i: k for k, i in enumerate(cfg['drafts']['order'])}
    n = times_offered(state)
    vs = [(n.get(v['id'], 0), pos.get(v['id'], 10_000 + k), v) for k, v in enumerate(videos(manifest))
          if v['id'] not in exclude and can_send(v, state)]
    return [v for _, _, v in sorted(vs, key=lambda x: x[:2])]


def new_ones(manifest: dict, state: dict, cfg: dict) -> list[dict]:
    """Videos the founder never got."""
    n = times_offered(state)
    return [v for v in queue(manifest, state, cfg) if not n.get(v['id'])]


def last_dates(state: dict, before: str = '9999') -> dict:
    """{id: the last day it was sent, scheduled or marked as posted}, only days before `before`."""
    days = [(d, i) for d, slots in state['offers'].items() for ids in slots.values() for i in ids]
    days += [(d, i) for d, slots in state['planned'].items() for i in slots.values()]
    days += [(str(d)[:10], i) for i, d in state['posted'].items()]
    out = {}
    for d, i in days:
        if d < before:
            out[i] = max(d, out.get(i, ''))
    return out


def repeats(manifest: dict, state: dict, cfg: dict, day: str) -> list[dict]:
    """When no new video is left: first the ones never marked as posted, then the posted ones, the oldest first."""
    old = (dt.date.fromisoformat(day) - dt.timedelta(days=cfg['repeat']['posted_after_days'])).isoformat()
    open_batch = {i['id'] for i in (state.get('batch') or {}).get('items', [])}
    last, out = last_dates(state), []
    for k, v in enumerate(videos(manifest)):
        d = last.get(v['id']) or str(v.get('posted_at') or '')[:10]
        gone = is_posted(v, state) or v['id'] in planned_ids(state)
        if allowed(v, state) and v['id'] not in open_batch and d and (d <= old if gone else d < day):
            out.append((gone, d, k, v))
    return [x[3] for x in sorted(out, key=lambda x: x[:3])]


def pick(manifest: dict, state: dict, cfg: dict, day: str) -> dict | None:
    """The next video: a new one, else a repeat. Never one of today, on hold, silent, or science without a teacher."""
    return next(iter(new_ones(manifest, state, cfg) or repeats(manifest, state, cfg, day)), None)


def repeat_note(v: dict, state: dict, day: str) -> str:
    """The label of a video the founder already got ('' = it is new)."""
    posted = str(state['posted'].get(v['id']) or v.get('posted_at') or '')[:10]
    before = last_dates(state, day).get(v['id'])
    if posted and posted < day:
        return f'🔁 REPEAT: you posted it on {posted}. No new video is left. Posting it again is fine, or press Skip.'
    if before:
        return f'🔁 REPEAT: I sent it on {before} and you did not mark it as posted. Already posted? Press Posted, do not post it twice.'
    return ''


def stock_line(manifest: dict, state: dict, cfg: dict, today: dt.date) -> str:
    n, a_day = len(new_ones(manifest, state, cfg)), len(cfg['slots'])
    if not n:
        return f'New videos left: 0. Now one REPEAT a day at {repeat_slot(cfg)["time"]}.'
    days = -(-n // a_day)
    return (f'New videos left: {n}, enough for about {days} day{"s" if days > 1 else ""}. After that: one a day at '
            f'{repeat_slot(cfg)["time"]}, marked REPEAT.')


def repeat_slot(cfg: dict) -> dict:
    return next(s for s in cfg['slots'] if s['code'] == cfg['repeat']['slot'])


def teacher_line(manifest: dict, state: dict) -> str:
    n = sum(is_science(v) and not v.get('hold') and not is_posted(v, state) and not state['science_ok'].get(v['id'])
            and not state['bad'].get(v['id']) for v in videos(manifest))
    return f'{n} science videos are ready but wait for a teacher: after the check send /science-ok and the ids (see /status).' \
        if n else 'No other video is waiting.'


def week_plan(manifest: dict, state: dict, cfg: dict, today: dt.date, per_day: int = 3) -> list[dict]:
    """The next 7 days (from tomorrow, or after the last planned day): [{day, code, id, sent}], no video twice."""
    last = max((dt.date.fromisoformat(d) for d in state['planned']), default=today)
    start = max(today, last) + dt.timedelta(days=1)
    slots = [s for s in cfg['slots'] if per_day != 2 or s['code'] in cfg['week_two_a_day']]
    places = [((start + dt.timedelta(days=n)).isoformat(), s['code']) for n in range(cfg['week_days']) for s in slots]
    return [{'day': d, 'code': c, 'id': v['id'], 'sent': False}
            for (d, c), v in zip(places, queue(manifest, state, cfg))]


def hashtags(v: dict, cfg: dict) -> str:
    base = [t if t.startswith('#') else '#' + t for t in (v.get('hashtags') or []) if isinstance(t, str) and t.strip()]
    extra = [t for t in cfg['extra_hashtags'] if t not in base][:cfg.get('max_extra_hashtags', 3)]
    return ' '.join(base + extra)


def french(v: dict, cfg: dict) -> str:
    fr = cfg['drafts']['fr'].get(v['id']) or str(v.get('caption_fr') or '').strip()  # new videos bring their own
    if not fr and v.get('lane') == 'quick_guess' and cfg['subject_fr'].get(v.get('subject')):
        fr = f'Question rapide ({cfg["subject_fr"][v["subject"]]}), dans le style du bac. Ta réponse en commentaire 👇'
    return fr or ''


def kit(v: dict, cfg: dict, when: str, label: str = '') -> str:
    """The text message of a draft (Telegram HTML: a tap on a grey box copies it)."""
    e = lambda t: html.escape(t, quote=False)  # noqa: E731
    fr = french(v, cfg)
    out = [f'<b>DRAFT · {e(v["id"])} · {e(when)}</b>', *([e(label)] if label else []), f'Platforms: {e(cfg["platforms"])}', 'Tap a grey box to copy it.', '',
           '<b>French caption</b>', f'<pre>{e(fr + chr(10) + chr(10) + " ".join(cfg["fr_hashtags"]))}</pre>' if fr
           else '(this video has no French caption)', '',
           '<b>Arabic caption</b> ⚠️ needs native check',
           f'<pre>{e((v["caption"].strip() + chr(10) + chr(10) + hashtags(v, cfg)).strip())}</pre>']
    if v.get('caption_en'):
        out.append(f'It means: {e(v["caption_en"])}')
    out.append('Until a native reader has checked the Arabic, use the French one.')
    note = cfg['drafts']['check'].get(v['id'])
    if is_science(v):
        note = (note + ' ' if note else '') + 'Science video: sent because you confirmed the teacher OK.'
    if note:
        out += ['', f'⚠️ Check: {e(note)}']
    return '\n'.join(out + ['', f'After posting: press Posted, or send /done {e(v["id"])}'])


def linkedin_text(d: dict) -> str:
    e = lambda t: html.escape(t, quote=False)  # noqa: E731
    return (f'<b>LINKEDIN DRAFT · {e(d["id"])}</b>\nTap a grey box to copy it. Read it first: change or skip anything that is '
            f'not true for you.\n\n<b>English</b>\n<pre>{e(d["en"])}</pre>\n\n<b>French</b>\n<pre>{e(d["fr"])}</pre>\n\n'
            f'After posting: press Posted, or send /done {e(d["id"])}')


def linkedin_left(state: dict, cfg: dict) -> list[dict]:
    sent = set(state['linkedin'].values())
    return [d for d in cfg['drafts']['linkedin'] if d['id'] not in sent and d['id'] not in state['posted']]


def at(now: dt.datetime, hhmm: str) -> dt.datetime:
    h, m = map(int, hhmm.split(':'))
    return now.replace(hour=h, minute=m, second=0, microsecond=0)


def due_slot(cfg: dict, now: dt.datetime, state: dict) -> dict | None:
    """The slot to send now: from its draft time until late_minutes after, once a day (GitHub can be late)."""
    day = now.date().isoformat()
    for s in cfg['slots']:
        t = at(now, s['draft'])
        if t <= now <= t + dt.timedelta(minutes=cfg['late_minutes']):
            if not (state['offers'].get(day) or {}).get(s['code']) and \
                    not (state['planned'].get(day) or {}).get(s['code']):  # planned = already scheduled by the founder
                return s
    return None


def linkedin_due(cfg: dict, now: dt.datetime, state: dict) -> bool:
    c = cfg['linkedin']
    if state['alerts'].get('linkedin_end') and not linkedin_left(state, cfg):
        return False  # the founder already knows that the drafts are finished
    return now.weekday() in c['weekdays'] and at(now, c['from']) <= now <= at(now, c['until']) and \
        now.date().isoformat() not in state['linkedin']


def report_due(cfg: dict, now: dt.datetime, state: dict) -> bool:
    c = cfg['report']
    return at(now, c['from']) <= now <= at(now, c['until']) and now.date().isoformat() not in state['reports']


def ids_line(ids: list[str], most: int = 12) -> str:
    return ', '.join(ids[:most]) + (f' and {len(ids) - most} more' if len(ids) > most else '')


def waiting_drafts(state: dict, today: dt.date) -> list[str]:
    """Offered in the last 7 days, no answer yet (not posted, not skipped after it was offered, not on hold)."""
    out = []
    for day in sorted(state['offers']):
        if (today - dt.date.fromisoformat(day)).days >= 7:
            continue
        for ids in state['offers'][day].values():
            out += [i for i in ids if i not in out and str(state['posted'].get(i) or '')[:10] < day and not state['held'].get(i)
                    and (state['skipped'].get(i) or '') < day]
    return out


def report_text(manifest: dict, state: dict, cfg: dict, now: dt.datetime) -> str:
    day = now.date().isoformat()
    off, plan = state['offers'].get(day) or {}, state['planned'].get(day) or {}
    lines = [f'Daily report · {now:%a %d %b}', '', 'Sent to you today:']
    for s in cfg['slots']:
        ids = off.get(s['code'])
        what = ', '.join(ids) if ids else f'{plan[s["code"]]} (in your weekly batch)' if plan.get(s['code']) else \
            'nothing (no new video left: one a day now)' if now >= at(now, s['draft']) and s['code'] != cfg['repeat']['slot'] \
            and not new_ones(manifest, state, cfg) else 'nothing' if now >= at(now, s['draft']) else 'not yet'
        lines.append(f'  {s["time"]} video: {what}')
    if day in state['linkedin']:
        lines.append(f'  LinkedIn: {state["linkedin"][day]}')
    posted = [i for i, t in state['posted'].items() if str(t).startswith(day)]
    lines += ['', f'You marked as posted today: {ids_line(posted) or "none"}', '', 'Waiting for you:']
    todo = waiting_drafts(state, now.date())
    if todo:
        lines.append(f'  Posted any of these? Send /done and the id: {ids_line(todo)}')
    li = [i for i in state['linkedin'].values() if i and i not in state['posted']]
    if li:
        lines.append(f'  LinkedIn drafts not marked: {ids_line(li[-4:])}')
    sci = [v['id'] for v in videos(manifest) if is_science(v) and not v.get('hold') and not is_posted(v, state)
           and not state['science_ok'].get(v['id'])]
    if sci:
        lines.append(f'  Teacher check: {len(sci)} science videos. Then /science-ok and the ids.')
    lines.append('  Native check of the Arabic captions.')
    if state['bad']:
        lines.append(f'  Not sent, no good sound or no file: {ids_line(list(state["bad"]))}')
    lines += ['', stock_line(manifest, state, cfg, now.date()), f'LinkedIn drafts left: {len(linkedin_left(state, cfg))}.']
    return '\n'.join(lines)


def status_text(manifest: dict, state: dict, cfg: dict) -> str:
    vs = videos(manifest)
    q = queue(manifest, state, cfg)
    sci = [v['id'] for v in vs if is_science(v) and not is_posted(v, state) and not state['science_ok'].get(v['id'])]
    held = [i for i, on in state['held'].items() if on]
    lines = [f'Videos: {len(vs)}. Posted: {sum(is_posted(v, state) for v in vs)}. Can be sent: {len(q)}.',
             f'Next: {ids_line([v["id"] for v in q], 6) or "none"}',
             f'Science, waiting for a teacher: {len(sci)}' + (f' ({ids_line(sci, 30)})' if sci else ''),
             f'LinkedIn drafts left: {len(linkedin_left(state, cfg))}']
    if held:
        lines.append(f'On hold: {ids_line(held)}')
    if state['bad']:
        lines.append(f'Not sent, no good sound or no file: {ids_line(list(state["bad"]))}')
    waiting = [i for i in planned_ids(state) if i not in state['posted']]
    if waiting:
        lines.append(f'In a weekly batch, not confirmed yet: {len(waiting)}')
    return '\n'.join(lines)


def apply_command(text: str, manifest: dict, state: dict, cfg: dict, now: dt.datetime) -> str:
    """/done /undone /hold /unhold /science-ok <ids> | /status | /report. Returns the reply (private chat only)."""
    parts = re.split(r'[\s,]+', text.strip())
    cmd = parts[0].split('@')[0].lower().replace('_', '-')
    args = [p.upper() for p in parts[1:] if p]
    if cmd == '/science' and args[:1] == ['OK']:  # "/science ok T-B1"
        cmd, args = '/science-ok', args[1:]
    if cmd == '/status':
        return status_text(manifest, state, cfg)
    if cmd == '/report':
        return report_text(manifest, state, cfg, now)
    if cmd == '/ready':
        return 'Not needed any more: drafts come by themselves. For a science video, send /science-ok and its id.'
    if cmd not in ('/done', '/undone', '/hold', '/unhold', '/science-ok'):
        return HELP
    vids = {v['id'].upper(): v for v in videos(manifest)}
    known = {k: v['id'] for k, v in vids.items()}
    if cmd in ('/done', '/undone'):
        known.update({d['id'].upper(): d['id'] for d in cfg['drafts']['linkedin']})
    if not args:
        return f'Write {cmd} and the id, for example {cmd} FH-A02'
    ids = [known[a] for a in args if a in known]
    unknown = [a for a in args if a not in known]
    for i in ids:
        if cmd == '/done':
            state['posted'][i] = now.isoformat(timespec='minutes')
        elif cmd == '/undone':
            state['posted'].pop(i, None)
        elif cmd == '/hold':
            state['held'][i] = True
        elif cmd == '/unhold':
            state['held'].pop(i, None)
            state['ready'].pop(i, None)
            state['bad'].pop(i, None)
        else:
            state['science_ok'][i] = now.isoformat(timespec='minutes')
    word = {'/done': 'Marked as posted', '/undone': 'Back in the queue', '/hold': 'On hold',
            '/unhold': 'Back in the queue', '/science-ok': 'Teacher OK saved, can be sent now'}[cmd]
    return (f'{word}: {", ".join(ids)}' if ids else 'Nothing changed.') + \
        (f'\nI do not know: {", ".join(unknown)[:200]}. Send /status to see the ids.' if unknown else '')


# ----------------------------------------------------------------------------------------------------------------
# Telegram

def send_video(bot, data: bytes, filename: str, caption: str, opener=urllib.request.urlopen) -> dict:
    """multipart sendVideo (the file itself, so the founder can save it). Never prints the URL (it holds the token)."""
    b = uuid.uuid4().hex
    parts = []
    for k, val in (('chat_id', str(bot.chat)), ('caption', caption), ('supports_streaming', 'true')):
        parts.append(f'--{b}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{val}\r\n'.encode())
    parts.append(f'--{b}\r\nContent-Disposition: form-data; name="video"; filename="{filename}"\r\n'
                 f'Content-Type: video/mp4\r\n\r\n'.encode() + data + b'\r\n')
    parts.append(f'--{b}--\r\n'.encode())
    req = urllib.request.Request(f'https://api.telegram.org/bot{bot.token}/sendVideo', data=b''.join(parts),
                                 headers={'content-type': f'multipart/form-data; boundary={b}'})
    try:
        with opener(req, timeout=120) as r:
            return json.loads(r.read().decode('utf-8'))
    except Exception as e:
        return {'ok': False, 'error': type(e).__name__, 'code': getattr(e, 'code', None)}


class Assistant:
    """One run: shared update reader (buttons, commands, Monday decision answers) + the due slot."""

    def __init__(self, cfg, bot, masters, state_bucket, god=None, dry=False, video_sender=send_video,
                 now=lambda: dt.datetime.now(ALGIERS), sleep=time.sleep, sound=S.make, sound_ok=S.self_check):
        self.cfg, self.bot, self.masters, self.sb, self.god, self.dry = cfg, bot, masters, state_bucket, god, dry
        self.video_sender, self.now, self.sleep = video_sender, now, sleep
        self.sound, self.sound_ok = sound, sound_ok
        self.manifest, self.state, self.changed = None, None, False
        self.log = {'sent': 0, 'empty': 0, 'buttons': 0, 'commands': 0, 'linkedin': 0, 'report': 0, 'week': 0, 'bad': 0}
        self.shown = []  # dry run --show only

    # storage
    def load(self):
        raw = self.masters.get(self.cfg['manifest_key'])
        if raw is None:
            raise RuntimeError('the video manifest is not in the private bucket yet')
        self.manifest = json.loads(raw.decode('utf-8'))
        st = self.sb.get(self.cfg['state_key'])
        self.state = new_state() if st is None else {**new_state(), **json.loads(st.decode('utf-8'))}

    def save(self):
        if self.changed and not self.dry:
            self.sb.put(self.cfg['state_key'], json.dumps(self.state, ensure_ascii=False, indent=1).encode('utf-8'))
            self.changed = False

    def send(self, method, body):
        if self.dry:
            self.shown.append(body.get('text') or '')
        return {'ok': True, 'result': {'message_id': 0}} if self.dry else self.bot.call(method, body)

    # the video with its sound
    def video(self, v: dict | None) -> tuple[bytes | None, str]:
        """(the video to send, '') or (None, why it must not be sent). S.NoTool = nothing can be checked right now."""
        data = self.masters.get(v['key']) if v else None
        if data is None:
            return None, 'the file is missing in storage'
        try:
            return self.sound(data, v['id']), ''
        except S.SilentVideo as e:
            self.sound_ok()  # raises NoTool when even a test video fails: then the tool is wrong, not this video
            return None, str(e)

    def set_aside(self, v: dict, why: str):
        self.state['bad'][v['id']] = why
        self.changed = True
        self.save()
        self.log['bad'] += 1
        self.say(f'Video {v["id"]} was NOT sent: {why}. I take the next one. Nothing to do.')

    def no_tool(self, day: str):
        """Once a day. The slot stays open, so the next run (15 minutes) tries again."""
        self.log['no_tool'] = 1
        if self.state['alerts'].get('no_tool') != day:
            self.say('The sound check cannot run right now, so no video is sent (never a silent one). I try again every 15 '
                     'minutes. If this message comes 3 days in a row, see "Sound check" in SOCIAL_VIDEOS_RUNBOOK.md.')
            self.state['alerts']['no_tool'] = day
            self.changed = True

    def check_sound(self) -> str:
        """Every video that can be sent or waits for a teacher: make the sound, listen, send and save nothing. Counts only."""
        self.load()
        self.sound_ok()
        good, bad, size, silent = 0, {}, 0, 0
        for v in videos(self.manifest):
            data = self.masters.get(v['key'])
            if data is not None:
                try:
                    silent += S.is_silent(data)
                except S.SilentVideo:
                    pass
            out, why = self.video(v)
            if out is None:
                bad[why] = bad.get(why, 0) + 1
            else:
                good, size = good + 1, max(size, len(out))
        return (f'sound check, nothing sent: {good} of {len(videos(self.manifest))} videos pass with sound; {silent} stored files '
                f'are silent before the music; biggest {size / 1e6:.1f} MB; refused: {bad or "none"}')

    # the weekly batch
    def paced(self, call):
        """Telegram allows about 1 message a second in one chat: wait a little, and once longer on a 429."""
        r = call()
        if not r.get('ok') and r.get('code') == 429:
            self.sleep(35)
            r = call()
        if not r.get('ok'):
            raise RuntimeError(f'Telegram did not take a message ({r.get("error", "error")})')
        self.sleep(1.1)
        return r

    def say(self, text, **more):
        return self.paced(lambda: self.send('sendMessage', {'chat_id': self.bot.chat, 'text': text, **more}))

    def say_html(self, text, **more):
        return self.say(text, parse_mode='HTML', disable_web_page_preview=True, **more)

    def week(self, per_day: int = 3) -> int:
        """Send the next 7 days. The plan is saved first and after every video, so a run that stops halfway is
        finished by the next /week without sending a video twice."""
        today = self.now().date().isoformat()
        if not self.dry:
            try:
                self.sound_ok()  # before the plan is made
            except S.NoTool:
                self.no_tool(today)
                return 0
        b = self.state.get('batch')
        if b and all(i['sent'] for i in b['items']):
            self.week_question(b, 'This weekly batch is still open. Press a button first, then send /week again.')
            return 0
        if not b:
            items = week_plan(self.manifest, self.state, self.cfg, self.now().date(), per_day)
            if not items:
                self.say('No video left for a weekly batch. Science videos wait for /science-ok.')
                return 0
            b = {'start': items[0]['day'], 'items': items}
            self.state['batch'] = b
            for i in items:
                self.state['planned'].setdefault(i['day'], {})[i['code']] = i['id']
            self.changed = True
            self.save()
            want = self.cfg['week_days'] * (2 if per_day == 2 else len(self.cfg['slots']))
            self.say(f'Weekly batch: {len(items)} videos, {items[0]["day"]} to {items[-1]["day"]}. Each video is followed '
                     'by its caption. Schedule them in TikTok, Meta Business Suite and YouTube Studio.'
                     + (f' Only {len(items)} of {want} places filled: not enough videos left (science waits '
                        'for /science-ok).' if len(items) < want else ''))
        known = {v['id']: v for v in videos(self.manifest)}
        times = {s['code']: s['time'] for s in self.cfg['slots']}
        n = 0
        for i in b['items']:
            if i['sent']:
                continue
            v = known.get(i['id'])
            when = f'{dt.date.fromisoformat(i["day"]):%a %d %b} · {times[i["code"]]} · {i["id"]}'
            try:
                data, why = (b'', '') if self.dry else self.video(v)
            except S.NoTool:
                self.no_tool(today)
                return n  # the next /week goes on here
            if data is None:
                self.say(f'{when}: not sent, {why}. Leave this place empty.')
            else:
                if not self.dry:
                    self.paced(lambda: self.video_sender(self.bot, data, f'{i["day"]}_{i["code"]}_{i["id"]}.mp4', when))
                self.say_html(kit(v, self.cfg, when, repeat_note(v, {**self.state, 'planned': {}}, today)))
                n += 1
            i['sent'] = True
            self.changed = True
            self.save()
        self.log['week'] += n
        self.week_question(b, 'That is the whole batch. Did you schedule it?')
        return n

    def week_question(self, b: dict, text: str):
        self.say(text + ' (Until you answer, these videos are kept aside and the daily messages for these days stay off.)',
                 reply_markup={'inline_keyboard': [[
                     {'text': '✅ All scheduled', 'callback_data': f'pv:w:ok:{b["start"]}'},
                     {'text': '↩️ Cancel the batch', 'callback_data': f'pv:w:no:{b["start"]}'}]]})

    def on_week_button(self, cq: dict, act: str, start: str) -> str:
        b = self.state.get('batch')
        if not b or b['start'] != start:
            note = 'This batch was already answered.'
        elif act == 'ok':
            for i in b['items']:
                self.state['posted'][i['id']] = f'{i["day"]} (scheduled)'
            self.state['batch'], note = None, '✅ All scheduled. These videos never come back.'
        else:
            for i in b['items']:
                (self.state['planned'].get(i['day']) or {}).pop(i['code'], None)
            self.state['planned'] = {d: x for d, x in self.state['planned'].items() if x}
            self.state['batch'], note = None, '↩️ Cancelled. The videos are back in the queue.'
        self.changed = True
        self.send('answerCallbackQuery', {'callback_query_id': cq.get('id'), 'text': note[:190]})
        msg = cq.get('message') or {}
        if msg.get('message_id'):
            self.send('editMessageText', {'chat_id': self.bot.chat, 'message_id': msg['message_id'],
                                          'text': (msg.get('text') or '')[:3000] + '\n\n' + note})
        self.log['buttons'] += 1
        return U.DONE

    def test_send(self) -> dict:
        """The next draft marked TEST (to check the keys and Telegram). Nothing is marked offered or posted; the state
        file is written back unchanged, which proves the memory works too."""
        self.load()
        v = pick(self.manifest, self.state, self.cfg, self.now().date().isoformat())
        data, why = self.video(v)
        if data is None:
            raise RuntimeError(f'the test video cannot be sent: {why}')
        self.sb.put(self.cfg['state_key'], json.dumps(self.state, ensure_ascii=False, indent=1).encode('utf-8'))
        self.paced(lambda: self.video_sender(self.bot, data, f'TEST_{v["id"]}.mp4', f'TEST · {v["id"]} · do not post'))
        self.say_html(kit(v, self.cfg, 'TEST'))
        self.say(f'TEST OK: video, captions and memory all work. {len(videos(self.manifest))} videos in storage. '
                 'Nothing was marked as posted.')
        self.log['sent'] = 1
        return self.log

    # one draft for one slot
    def offer(self, slot: dict, day: str) -> bool:
        """The slot is saved BEFORE the video goes out: a crash or a lost answer never sends the same slot twice. Only a
        clear "no" from Telegram (an HTTP code) undoes it, so the next run tries again."""
        data = b''
        while True:
            v = pick(self.manifest, self.state, self.cfg, day)
            if v is None:
                if (self.state['alerts'].get('empty') or '') <= (self.now().date() - dt.timedelta(days=7)).isoformat():
                    self.say('No video draft left to send, not even a repeat. ' + teacher_line(self.manifest, self.state))
                    self.state['alerts']['empty'] = day
                    self.changed = True
                self.log['empty'] += 1
                return False
            if self.dry:
                break
            try:
                data, why = self.video(v)
            except S.NoTool:
                self.no_tool(day)
                return False
            if data is not None:
                break
            self.set_aside(v, why)
        mine = self.state['offers'].setdefault(day, {}).setdefault(slot['code'], [])
        mine.append(v['id'])
        self.changed = True
        self.save()
        unsure = False
        if not self.dry:
            r = self.video_sender(self.bot, data, f'{v["id"]}.mp4', f'{slot["time"]} · {v["id"]}')
            if not r.get('ok') and r.get('code'):
                mine.remove(v['id'])
                self.changed = True
                self.save()
                raise RuntimeError(f'Telegram did not take the video (HTTP {r["code"]})')
            unsure = not r.get('ok')
        self.state['owed'] = {'id': v['id'], 'code': slot['code'], 'unsure': unsure}  # the text is still to come
        self.changed = True
        self.send_owed()
        self.log['sent'] += 1
        self.stock_alert(day)
        return True

    def stock_alert(self, day: str):
        """Says it once when few new videos are left, and once when the repeats begin."""
        n, told = len(new_ones(self.manifest, self.state, self.cfg)), self.state['alerts']
        stage = 'end' if n == 0 else 'low' if n <= self.cfg['repeat']['warn_at'] else ''
        if stage != (told.get('stock') or ''):
            if stage:
                self.say(('That was the last new video. ' if stage == 'end' else '')
                         + stock_line(self.manifest, self.state, self.cfg, dt.date.fromisoformat(day))
                         + ' ' + teacher_line(self.manifest, self.state) + ' Nothing breaks if you do nothing.')
            told['stock'] = stage
            self.changed = True
            self.save()

    def send_owed(self):
        """The text of a draft whose video is already sent. If Telegram fails here, the next run sends only the text."""
        o = self.state.get('owed')
        if not o:
            return
        v = next((x for x in videos(self.manifest) if x['id'] == o['id']), None)
        slot = next((s for s in self.cfg['slots'] if s['code'] == o['code']), None)
        if v and slot:
            text = kit(v, self.cfg, f'post at {slot["time"]}', repeat_note(v, self.state, self.now().date().isoformat()))
            if o.get('unsure'):
                text += '\n\nThe connection broke while sending the video. If you do not see it above, press Another one.'
            kb = [[{'text': '✅ Posted', 'callback_data': f'pv:p:{v["id"]}:{slot["code"]}'},
                   {'text': '⏭ Skip', 'callback_data': f'pv:s:{v["id"]}:{slot["code"]}'},
                   {'text': '🔁 Another one', 'callback_data': f'pv:a:{v["id"]}:{slot["code"]}'}]]
            try:
                self.say_html(text, reply_markup={'inline_keyboard': kb})
            finally:
                self.save()
        self.state['owed'] = None
        self.changed = True
        self.save()

    def linkedin(self, day: str) -> bool:
        d = next(iter(linkedin_left(self.state, self.cfg)), None)
        if d is None:
            self.say('No LinkedIn draft left. No more will come. Nothing to do: you can post an old one again, or write your own.')
            self.state['alerts']['linkedin_end'] = True
        else:
            self.say_html(linkedin_text(d), reply_markup={'inline_keyboard': [[
                {'text': '✅ Posted', 'callback_data': f'pv:l:{d["id"]}'}]]})
            self.log['linkedin'] += 1
        self.state['linkedin'][day] = d['id'] if d else ''
        self.changed = True
        self.save()
        return d is not None

    def report(self, now: dt.datetime):
        self.say(report_text(self.manifest, self.state, self.cfg, now))
        self.state['reports'] = {now.date().isoformat(): True}
        self.changed = True
        self.save()
        self.log['report'] += 1

    # buttons
    def on_button(self, cq: dict) -> str:
        w = WEEK_BTN.match(cq.get('data') or '')
        if w and self.manifest is not None:
            return self.on_week_button(cq, *w.groups())
        li = LI_BTN.match(cq.get('data') or '')
        if li and self.manifest is not None:
            self.state['posted'].setdefault(li.group(1), self.now().isoformat(timespec='minutes'))
            return self.answered(cq, 'Marked as posted', '✅ Posted')
        m = BTN.match(cq.get('data') or '')
        if not m or self.manifest is None:
            return U.IGNORE if m is None else U.RETRY
        act, vid, code = m.groups()
        slot = next((s for s in self.cfg['slots'] if s['code'] == code), None)
        if slot is None or vid not in {v['id'] for v in videos(self.manifest)}:
            self.send('answerCallbackQuery', {'callback_query_id': cq.get('id'), 'text': 'Unknown video'})
            return U.DONE
        day = self.now().date().isoformat()
        if act == 'p':
            self.state['posted'][vid] = self.now().isoformat(timespec='minutes')
            note, toast = '✅ Posted', 'Marked as posted'
        elif act == 's':
            self.state['skipped'][vid] = day
            note, toast = '⏭ Skipped (kept for another day)', 'Skipped'
        else:
            self.state['offers'].setdefault(day, {}).setdefault(code, [])
            if vid not in self.state['offers'][day][code]:
                self.state['offers'][day][code].append(vid)
            self.state['skipped'][vid] = day
            sent = self.offer(slot, day)
            note, toast = ('🔁 Another one sent below', 'Sending another one') if sent else \
                ('🔁 No other video right now', 'No other video')
        return self.answered(cq, toast, note)

    def answered(self, cq: dict, toast: str, note: str) -> str:
        """Tell Telegram the press was read, and show the answer in place of the buttons."""
        self.changed = True
        self.send('answerCallbackQuery', {'callback_query_id': cq.get('id'), 'text': toast})
        msg = cq.get('message') or {}
        if msg.get('message_id'):  # only the buttons change: the captions stay there, still easy to copy
            self.send('editMessageReplyMarkup', {'chat_id': self.bot.chat, 'message_id': msg['message_id'], 'reply_markup': {
                'inline_keyboard': [[{'text': note, 'callback_data': 'pv:seen'}]]}})
        self.log['buttons'] += 1
        return U.DONE

    def on_command(self, msg: dict) -> str:
        if self.manifest is None:
            self.send('sendMessage', {'chat_id': self.bot.chat,
                                      'text': 'The posting assistant is not set up yet (no video manifest).'})
            return U.DONE
        words = (msg.get('text') or '').split()
        if words and words[0].split('@')[0].lower() == '/week':
            self.log['commands'] += 1
            self.week(2 if words[1:2] == ['2'] else 3)
            return U.DONE
        before = json.dumps(self.state, sort_keys=True)
        reply = apply_command(msg.get('text') or '', self.manifest, self.state, self.cfg, self.now())
        self.changed = self.changed or before != json.dumps(self.state, sort_keys=True)
        self.send('sendMessage', {'chat_id': self.bot.chat, 'text': reply[:4000]})
        self.log['commands'] += 1
        return U.DONE

    def run(self, collect_only=False, week=False, now_what='') -> dict:
        """now_what: 'draft' | 'linkedin' | 'report' = send that one now, whatever the time is."""
        self.load()
        self.send_owed()
        handlers = {'pv': self.on_button, 'cmd': self.on_command,
                    'gdq': D.answer_handler(self.bot, self.god) if self.god is not None and self.god.ready else None}
        upd = {'done': 0, 'retry': 0, 'ignored': 0, 'note': 'dry run: updates not read'} if self.dry else \
            U.read(self.bot, handlers)
        self.log['updates'] = upd
        self.save()
        now = self.now()
        day = now.date().isoformat()
        slot = None
        if week:
            self.week()
        elif now_what == 'draft':
            slot = next((s for s in self.cfg['slots'] if now <= at(now, s['time'])), self.cfg['slots'][-1])
            self.offer(slot, day)
        elif now_what == 'linkedin':
            self.linkedin(day)
        elif now_what == 'report':
            self.report(now)
        elif not collect_only:
            slot = due_slot(self.cfg, now, self.state)
            if slot and slot['code'] != self.cfg['repeat']['slot'] and not new_ones(self.manifest, self.state, self.cfg):
                slot = None  # no new video left: one repeat a day, at one time only
            if slot:
                self.offer(slot, day)
            if linkedin_due(self.cfg, now, self.state):
                self.linkedin(day)
            if report_due(self.cfg, now, self.state):
                self.report(now)
        self.log['slot'] = slot['time'] if slot else ''
        self.save()
        return self.log


# ----------------------------------------------------------------------------------------------------------------

class LocalFile:
    """Dry run stand-in for a bucket: one local JSON file (manifest or state)."""

    def __init__(self, path):
        self.path = Path(path) if path else None

    def get(self, key):
        return self.path.read_bytes() if self.path and self.path.exists() else None

    def put(self, key, data):
        pass


def safe_reason(e: Exception) -> str:
    """Only our own fixed messages are shown (never a library message: it could quote a name or a caption)."""
    import r2
    if isinstance(e, (RuntimeError, r2.R2Error, S.NoTool)):
        return str(e)[:160]
    return type(e).__name__


def public_line(log: dict) -> str:
    """What the public Actions log may show: counts only (no video id, no caption)."""
    u = log.get('updates', {})
    slot = f"slot {log['slot']}: {log['sent']} draft(s) sent" + (', none left' if log.get('empty') else '') \
        if log.get('slot') else 'no slot due'
    slot += f", {log['bad']} without sound (not sent)" if log.get('bad') else ''
    slot += ', sound tool missing' if log.get('no_tool') else ''
    return (f"posting: {slot}; linkedin {log.get('linkedin', 0)}, report {log.get('report', 0)}, buttons {log['buttons']}, "
            f"commands {log['commands']}, updates done {u.get('done', 0)} / kept for retry {u.get('retry', 0)} / "
            f"ignored {u.get('ignored', 0)}, weekly batch {log.get('week', 0)}{' (' + u['note'] + ')' if u.get('note') else ''}")


def main(argv=None, env=os.environ) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--collect-only', action='store_true')
    ap.add_argument('--week', action='store_true')
    ap.add_argument('--test-send', action='store_true')
    ap.add_argument('--check-sound', action='store_true')
    ap.add_argument('--draft-now', action='store_true')
    ap.add_argument('--linkedin-now', action='store_true')
    ap.add_argument('--report-now', action='store_true')
    ap.add_argument('--dry-run', action='store_true')
    ap.add_argument('--manifest', help='dry run: a local manifest file')
    ap.add_argument('--state', help='dry run: a local state file')
    ap.add_argument('--at', help='dry run: pretend it is this Algiers time, e.g. 2026-12-22T12:30')
    ap.add_argument('--show', action='store_true', help='dry run on your laptop: print the messages')
    a = ap.parse_args(argv)
    now_what = 'draft' if a.draft_now else 'linkedin' if a.linkedin_now else 'report' if a.report_now else ''
    cfg = load_config(env)
    bot = D.Bot(env)
    if a.check_sound:
        import r2
        acct = env.get('CLOUDFLARE_ACCOUNT_ID', '')
        bot.chat = ''  # this mode has nobody to write to
        asst = Assistant(cfg, bot, r2.Bucket(acct, env.get('VIDEO_R2_KEY_ID', ''), env.get('VIDEO_R2_SECRET', ''),
                                             cfg['masters_bucket'], read_only=True, prefix='social/'), LocalFile(None), dry=True)
        try:
            line = asst.check_sound()
        except Exception as e:
            print(f'sound check failed: {safe_reason(e)}')
            return 1
        print(line)
        return 0 if line.endswith('refused: none') else 1
    if a.dry_run:
        bot.chat = bot.chat or '0'
        now = (lambda: dt.datetime.fromisoformat(a.at).replace(tzinfo=ALGIERS)) if a.at else \
            (lambda: dt.datetime.now(ALGIERS))
        masters = LocalFile(a.manifest) if a.manifest else None
        sb = LocalFile(a.state)
        if masters is None:
            import r2
            masters = r2.Bucket(env.get('CLOUDFLARE_ACCOUNT_ID', ''), env.get('VIDEO_R2_KEY_ID', ''),
                                env.get('VIDEO_R2_SECRET', ''), cfg['masters_bucket'], read_only=True)
        asst = Assistant(cfg, bot, masters, sb, dry=True, now=now, sleep=lambda s: None)
        try:
            log = asst.run(a.collect_only, a.week, now_what)
        except Exception as e:
            print(f'posting (dry run) failed: {safe_reason(e)}')
            return 1
        print('DRY RUN, nothing sent or saved. ' + public_line(log).replace('draft(s) sent', 'draft(s) would be sent'))
        if a.show:
            print('\n-----\n'.join(asst.shown))
        return 0
    import journey as J
    import r2
    acct = env.get('CLOUDFLARE_ACCOUNT_ID', '')
    masters = r2.Bucket(acct, env.get('VIDEO_R2_KEY_ID', ''), env.get('VIDEO_R2_SECRET', ''), cfg['masters_bucket'],
                        read_only=True, prefix='social/')
    sb = r2.Bucket(acct, env.get('BRAIN_R2_ACCESS_KEY_ID', ''), env.get('BRAIN_R2_SECRET', ''), cfg['state_bucket'],
                   prefix=cfg['state_prefix'])
    god = J.GodMode(env)
    if not bot.ready:
        print('posting: Telegram secrets missing - skipped')
        return 0
    if (a.test_send or a.week or now_what) and not (masters.ready and sb.ready):
        print('posting: the video key is not in GitHub yet (VIDEO_R2_KEY_ID, VIDEO_R2_SECRET)')
        return 1
    if not (masters.ready and sb.ready):
        # no video secrets yet: still read the Monday decision answers (the only other route), nothing else
        r = D.collect(bot, god) if god.ready else {'recorded': 0, 'note': 'no secrets'}
        print(f"posting: video secrets not set yet - only decision answers read ({r['recorded']} recorded) {r['note']}")
        return 0
    if a.test_send:
        v, m = masters.check(cfg['manifest_key']), sb.check(cfg['state_key'])
        print(f'video key: {v}\nmemory key: {m}')
        if not (v.startswith('OK') and m.startswith('OK')):
            return 1
    asst = Assistant(cfg, bot, masters, sb, god=god)
    try:
        log = asst.test_send() if a.test_send else asst.run(a.collect_only, a.week, now_what)
    except Exception as e:
        print(f'posting failed: {safe_reason(e)}')
        return 1
    print('TEST sent: 1 draft' if a.test_send else public_line(log))
    return 0


if __name__ == '__main__':
    sys.exit(main())
