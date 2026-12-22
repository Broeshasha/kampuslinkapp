#!/usr/bin/env python3
"""Daily posting assistant (founder 22 Dec). Sends the founder ready-to-post videos on Telegram. It NEVER posts to
TikTok, Instagram, YouTube, Facebook or any other platform: the founder posts by hand.

Slots (Algiers time; the run comes 30 min before):  13:00 quick_guess | 18:30 toon | 21:00 comedy
For a due slot: the next video of that lane with ready = true and not posted (calendar order of the script bible),
from social/manifest.json in the PRIVATE bucket fhemt-video-masters (read only). No ready video in the lane: another
lane, and the message says so. Three private messages to FOUNDER_CHAT_ID only:
  1. the video (sendVideo: long-press > Save to gallery)
  2. the caption + hashtags as plain text (long-press > Copy)
  3. "Post at 13:00 on TikTok, ..." with the buttons ✅ Posted · ⏭ Skip · 🔁 Another one
Buttons and commands (/ready all, /ready <ids>, /hold <ids>, /status) are read by the shared update reader
(bot_updates.py). State (ready / posted / offers) lives in social/state.json in the private bucket fhemt-social-state.

PUBLIC REPO: no video, caption, video name or state is ever written to the repo or printed in the Actions log. The
log shows counts and lane names only. Secrets are never printed.

  python tools/marketing/posting.py                 # what the workflow runs: read buttons/commands, send a due slot
  python tools/marketing/posting.py --collect-only  # buttons/commands only (no new video)
  python tools/marketing/posting.py --dry-run --manifest m.json [--state s.json] [--at 2026-12-22T12:30] [--show]
      (dry run: nothing sent, nothing saved; --show prints the choice: on your laptop only, never in the workflow)
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import re
import sys
import urllib.request
import uuid
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import bot_updates as U  # noqa: E402
import decisions as D  # noqa: E402

ALGIERS = dt.timezone(dt.timedelta(hours=1))  # Algeria: UTC+1 all year (no summer time)
ID = re.compile(r'^[A-Za-z0-9_\-]{1,40}$')
BTN = re.compile(r'^pv:([psa]):([A-Za-z0-9_\-]{1,40}):(\d{4})$')
LOW_STOCK = 7


def load_config() -> dict:
    return json.loads((HERE / 'config.json').read_text(encoding='utf-8'))['posting']


# ----------------------------------------------------------------------------------------------------------------
# pure logic (manifest + state), tested without network

def new_state() -> dict:
    return {'version': 1, 'ready': {}, 'posted': {}, 'skipped': {}, 'offers': {}, 'alerts': {}}


def videos(manifest: dict) -> list[dict]:
    return [v for v in (manifest.get('videos') or []) if isinstance(v, dict) and ID.match(str(v.get('id', '')))]


def is_ready(v: dict, state: dict) -> bool:
    return bool(state['ready'].get(v['id'], v.get('ready') is True))


def is_posted(v: dict, state: dict) -> bool:
    return bool(state['posted'].get(v['id']) or v.get('posted_at'))


def queue(manifest: dict, state: dict, cfg: dict, lane: str, exclude=()) -> list[dict]:
    """Ready, not posted videos of a lane, in the calendar order of the script bible, then manifest order."""
    cal = manifest.get('calendar') or cfg.get('calendar') or []
    pos = {s: i for i, s in enumerate(cal)}
    vs = [(pos.get(v.get('script'), 10_000 + k), v) for k, v in enumerate(videos(manifest))
          if v.get('lane') == lane and is_ready(v, state) and not is_posted(v, state) and v['id'] not in exclude]
    return [v for _, v in sorted(vs, key=lambda x: x[0])]


def pick(manifest: dict, state: dict, cfg: dict, slot: dict, day: str) -> tuple[dict | None, str]:
    """(video, note). Never a video already offered today or posted. Another lane if this lane is empty."""
    offered = {i for ids in (state['offers'].get(day) or {}).values() for i in ids}
    q = queue(manifest, state, cfg, slot['lane'], offered)
    if q:
        return q[0], ''
    for s in cfg['slots']:
        if s['lane'] != slot['lane']:
            q = queue(manifest, state, cfg, s['lane'], offered)
            if q:
                return q[0], f'No ready {slot["lane"]} video, so this one is from the {s["lane"]} lane.'
    return None, f'No ready video left in any lane for the {slot["time"]} slot.'


def hashtags(v: dict, cfg: dict) -> str:
    base = [t if t.startswith('#') else '#' + t for t in (v.get('hashtags') or []) if isinstance(t, str) and t.strip()]
    extra = [t for t in cfg['extra_hashtags'] if t not in base][:cfg.get('max_extra_hashtags', 3)]
    return ' '.join(base + extra)


def stock(manifest: dict, state: dict, cfg: dict) -> dict:
    """{lane: {'ready': n, 'posted': n, 'left': n}} (left = ready and not posted)."""
    out = {}
    for s in cfg['slots']:
        vs = [v for v in videos(manifest) if v.get('lane') == s['lane']]
        out[s['lane']] = {'ready': sum(is_ready(v, state) for v in vs), 'posted': sum(is_posted(v, state) for v in vs),
                          'left': sum(is_ready(v, state) and not is_posted(v, state) for v in vs)}
    return out


def due_slot(cfg: dict, now: dt.datetime, state: dict) -> dict | None:
    """The slot to send now: from 2 h before its time until 1 h after, once a day (a late GitHub run still sends)."""
    day = now.date().isoformat()
    for s in cfg['slots']:
        h, m = map(int, s['time'].split(':'))
        t = now.replace(hour=h, minute=m, second=0, microsecond=0)
        if t - dt.timedelta(hours=2) <= now <= t + dt.timedelta(hours=1):
            if not (state['offers'].get(day) or {}).get(s['code']):
                return s
    return None


def status_text(manifest: dict, state: dict, cfg: dict) -> str:
    st = stock(manifest, state, cfg)
    lines = ['Video stock (ready / posted / left to post):']
    for s in cfg['slots']:
        x = st[s['lane']]
        lines.append(f'{s["time"]} {s["lane"]}: {x["ready"]} / {x["posted"]} / {x["left"]}')
    not_ready = [v['id'] for v in videos(manifest) if not is_ready(v, state) and not is_posted(v, state)]
    lines.append(f'Total left: {sum(x["left"] for x in st.values())}. Waiting for /ready: {len(not_ready)}'
                 + (f' ({", ".join(not_ready[:30])})' if not_ready else ''))
    return '\n'.join(lines)


def apply_command(text: str, manifest: dict, state: dict, cfg: dict) -> str:
    """/ready all | /ready <ids> | /hold <ids> | /status. Returns the reply text (private chat only)."""
    parts = re.split(r'[\s,]+', text.strip())
    cmd = parts[0].split('@')[0].lower()
    args = [p for p in parts[1:] if p]
    known = {v['id']: v for v in videos(manifest)}
    if cmd == '/status':
        return status_text(manifest, state, cfg)
    if cmd in ('/ready', '/hold'):
        flag = cmd == '/ready'
        if flag and [a.lower() for a in args] == ['all']:
            ids = [i for i, v in known.items() if not is_posted(v, state)]
        else:
            ids = args
        if not ids:
            return f'Write {cmd} followed by video ids (or /ready all).'
        done = [i for i in ids if i in known]
        unknown = [i for i in ids if i not in known]
        for i in done:
            state['ready'][i] = flag
        word = 'Ready' if flag else 'On hold'
        msg = f'{word}: {len(done)} video(s).' + (f' Unknown ids: {", ".join(unknown[:20])}.' if unknown else '')
        return msg + '\n\n' + status_text(manifest, state, cfg)
    return 'Commands: /ready all, /ready <ids>, /hold <ids>, /status'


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
        return {'ok': False, 'error': type(e).__name__}


class Assistant:
    """One run: shared update reader (buttons, commands, Monday decision answers) + the due slot."""

    def __init__(self, cfg, bot, masters, state_bucket, god=None, dry=False, video_sender=send_video,
                 now=lambda: dt.datetime.now(ALGIERS)):
        self.cfg, self.bot, self.masters, self.sb, self.god, self.dry = cfg, bot, masters, state_bucket, god, dry
        self.video_sender, self.now = video_sender, now
        self.manifest, self.state, self.changed = None, None, False
        self.log = {'sent': 0, 'fallback': 0, 'buttons': 0, 'commands': 0, 'alerts': 0}
        self.chosen = None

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
        return {'ok': True, 'result': {'message_id': 0}} if self.dry else self.bot.call(method, body)

    # one video for one slot
    def offer(self, slot: dict, day: str) -> bool:
        v, note = pick(self.manifest, self.state, self.cfg, slot, day)
        if v is None:
            self.send('sendMessage', {'chat_id': self.bot.chat, 'text': note})
            return False
        data = None if self.dry else self.masters.get(v['key'])
        if data is None and not self.dry:
            raise RuntimeError('a video file named in the manifest is missing in the private bucket')
        if not self.dry:
            r = self.video_sender(self.bot, data, f'{v["id"]}.mp4', f'{slot["time"]} · {v["id"]}')
            if not r.get('ok'):
                raise RuntimeError(f'Telegram did not take the video ({r.get("error", "error")})')
        caption = (v.get('caption') or '').strip()
        self.send('sendMessage', {'chat_id': self.bot.chat, 'text': (caption + '\n\n' + hashtags(v, self.cfg)).strip()})
        line = self.cfg['post_line'].format(time=slot['time']) + (f'\n{note}' if note else '')
        kb = [[{'text': '✅ Posted', 'callback_data': f'pv:p:{v["id"]}:{slot["code"]}'},
               {'text': '⏭ Skip', 'callback_data': f'pv:s:{v["id"]}:{slot["code"]}'},
               {'text': '🔁 Another one', 'callback_data': f'pv:a:{v["id"]}:{slot["code"]}'}]]
        self.send('sendMessage', {'chat_id': self.bot.chat, 'text': line, 'reply_markup': {'inline_keyboard': kb}})
        self.state['offers'].setdefault(day, {}).setdefault(slot['code'], []).append(v['id'])
        self.changed = True
        self.log['sent'] += 1
        self.log['fallback'] += 1 if note else 0
        self.chosen = (v['id'], caption)
        self.save()  # right away: a crash later must not send the same video twice
        return True

    # buttons
    def on_button(self, cq: dict) -> str:
        m = BTN.match(cq.get('data') or '')
        if not m or self.manifest is None:
            return U.IGNORE if m is None else U.RETRY
        act, vid, code = m.groups()
        slot = next((s for s in self.cfg['slots'] if s['code'] == code), None)
        if slot is None or vid not in {v['id'] for v in videos(self.manifest)}:
            self.send('answerCallbackQuery', {'callback_query_id': cq.get('id'), 'text': 'Unknown video'})
            return U.DONE
        day = self.now().date().isoformat()
        msg = cq.get('message') or {}
        if act == 'p':
            self.state['posted'][vid] = self.now().isoformat(timespec='minutes')
            note, toast = '✅ Posted. Thank you!', 'Marked as posted'
        elif act == 's':
            self.state['skipped'][vid] = day
            note, toast = '⏭ Skipped: it stays in the queue for another day.', 'Skipped'
        else:
            self.state['offers'].setdefault(day, {}).setdefault(code, [])
            if vid not in self.state['offers'][day][code]:
                self.state['offers'][day][code].append(vid)
            sent = self.offer(slot, day)
            note, toast = ('🔁 Another one sent below.', 'Sending another one') if sent else \
                ('🔁 No other ready video right now.', 'No other ready video')
        self.changed = True
        self.send('answerCallbackQuery', {'callback_query_id': cq.get('id'), 'text': toast})
        if msg.get('message_id'):
            self.send('editMessageText', {'chat_id': self.bot.chat, 'message_id': msg['message_id'],
                                          'text': (msg.get('text') or '')[:3000] + '\n\n' + note})
        self.log['buttons'] += 1
        return U.DONE

    def on_command(self, msg: dict) -> str:
        if self.manifest is None:
            self.send('sendMessage', {'chat_id': self.bot.chat,
                                      'text': 'The posting assistant is not set up yet (no video manifest).'})
            return U.DONE
        before = json.dumps(self.state['ready'], sort_keys=True)
        reply = apply_command(msg.get('text') or '', self.manifest, self.state, self.cfg)
        self.changed = self.changed or before != json.dumps(self.state['ready'], sort_keys=True)
        self.send('sendMessage', {'chat_id': self.bot.chat, 'text': reply[:4000]})
        self.log['commands'] += 1
        return U.DONE

    def low_stock(self, day: str):
        left = sum(x['left'] for x in stock(self.manifest, self.state, self.cfg).values())
        if left < LOW_STOCK and self.state['alerts'].get('low_stock') != day:
            self.send('sendMessage', {'chat_id': self.bot.chat, 'text': f'Video stock low: {left} left'})
            self.state['alerts']['low_stock'] = day
            self.changed = True
            self.log['alerts'] += 1

    def run(self, collect_only=False) -> dict:
        self.load()
        handlers = {'pv': self.on_button, 'cmd': self.on_command,
                    'gdq': D.answer_handler(self.bot, self.god) if self.god is not None and self.god.ready else None}
        upd = {'done': 0, 'retry': 0, 'ignored': 0, 'note': 'dry run: updates not read'} if self.dry else \
            U.read(self.bot, handlers)
        self.log['updates'] = upd
        self.save()
        now = self.now()
        slot = None if collect_only else due_slot(self.cfg, now, self.state)
        if slot:
            self.offer(slot, now.date().isoformat())
        self.log['slot'] = slot['time'] if slot else ''
        self.log['lane'] = slot['lane'] if slot else ''
        self.low_stock(now.date().isoformat())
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
    if isinstance(e, (RuntimeError, r2.R2Error)):
        return str(e)[:160]
    return type(e).__name__


def public_line(log: dict) -> str:
    """What the public Actions log may show: counts and lane names only (no video id, no caption)."""
    u = log.get('updates', {})
    slot = f"slot {log['slot']} ({log['lane']}): {log['sent']} video(s) sent" if log.get('slot') else 'no slot due'
    return (f"posting: {slot}{', from another lane' if log.get('fallback') else ''}; buttons {log['buttons']}, "
            f"commands {log['commands']}, updates done {u.get('done', 0)} / kept for retry {u.get('retry', 0)} / "
            f"ignored {u.get('ignored', 0)}{' (' + u['note'] + ')' if u.get('note') else ''}; alerts {log['alerts']}")


def main(argv=None, env=os.environ) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--collect-only', action='store_true')
    ap.add_argument('--dry-run', action='store_true')
    ap.add_argument('--manifest', help='dry run: a local manifest file')
    ap.add_argument('--state', help='dry run: a local state file')
    ap.add_argument('--at', help='dry run: pretend it is this Algiers time, e.g. 2026-12-22T12:30')
    ap.add_argument('--show', action='store_true', help='dry run on your laptop: print the chosen video')
    a = ap.parse_args(argv)
    cfg = load_config()
    bot = D.Bot(env)
    if a.dry_run:
        bot.chat = bot.chat or '0'
        now = (lambda: dt.datetime.fromisoformat(a.at).replace(tzinfo=ALGIERS)) if a.at else \
            (lambda: dt.datetime.now(ALGIERS))
        masters = LocalFile(a.manifest) if a.manifest else None
        sb = LocalFile(a.state)
        if masters is None:
            import r2
            masters = r2.Bucket(env.get('CLOUDFLARE_ACCOUNT_ID', ''), env.get('VIDEO_R2_KEY_ID', ''),
                                env.get('VIDEO_R2_SECRET', ''), cfg['masters_bucket'])
        asst = Assistant(cfg, bot, masters, sb, dry=True, now=now)
        asst.chosen = None
        try:
            log = asst.run(a.collect_only)
        except Exception as e:
            print(f'posting (dry run) failed: {safe_reason(e)}')
            return 1
        print('DRY RUN, nothing sent or saved. ' + public_line(log).replace('video(s) sent', 'video(s) would be sent')
              .replace('alerts', 'alerts that would be sent'))
        if a.show and asst.chosen:
            print('chosen:', asst.chosen[0], '|', asst.chosen[1][:200])
        return 0
    import journey as J
    import r2
    acct = env.get('CLOUDFLARE_ACCOUNT_ID', '')
    masters = r2.Bucket(acct, env.get('VIDEO_R2_KEY_ID', ''), env.get('VIDEO_R2_SECRET', ''), cfg['masters_bucket'])
    sb = r2.Bucket(acct, env.get('STATE_R2_KEY_ID', ''), env.get('STATE_R2_SECRET', ''), cfg['state_bucket'])
    god = J.GodMode(env)
    if not bot.ready:
        print('posting: Telegram secrets missing - skipped')
        return 0
    if not (masters.ready and sb.ready):
        # no video secrets yet: still read the Monday decision answers (the only other route), nothing else
        r = D.collect(bot, god) if god.ready else {'recorded': 0, 'note': 'no secrets'}
        print(f"posting: video secrets not set yet - only decision answers read ({r['recorded']} recorded) {r['note']}")
        return 0
    asst = Assistant(cfg, bot, masters, sb, god=god)
    try:
        log = asst.run(a.collect_only)
    except Exception as e:
        print(f'posting failed: {safe_reason(e)}')
        return 1
    print(public_line(log))
    return 0


if __name__ == '__main__':
    sys.exit(main())
