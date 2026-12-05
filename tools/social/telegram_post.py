#!/usr/bin/env python3
"""Posts to the public Fhemt Telegram channel (Bot API, stdlib only).

Three slots a day (Algiers time). Each slot has a window; a run sends only a
slot that is due NOW and not yet sent today (catch-up), so a late or skipped
GitHub cron run does not lose the day, and nothing is ever sent twice:
  poll      13:00-17:59  «سؤال اليوم» quiz poll (3-4 options, the right answer
                         set, short solution as the explanation)
  card      20:00-21:29  «بطاقة اليوم»: one reviewed flashcard (front as the
                         question, the answer below it), no link
  solution  21:30-21:59  the day's full reviewed solution (unchanged), as a
                         REPLY to that day's poll (skipped if no poll today)
A window that has passed is skipped (never post late). Nothing after 22:00.
Every post is useful on its own (no adverts). Play Store link: ONLY on
Sunday's solution (one rotating line); the pinned post has it.

State: --state-dir/sent.json (what was sent each day + message ids). The
workflow keeps it on the branch "telegram-state" (committed after every run).
Health: from 18:00, if today's poll was not sent, the run says so in the
summary and fails ONCE that day (GitHub emails the failure).

Questions and cards come from the same reviewed duel pools as the Daily 5
(CDN manifests, via daily5_sources() on Supabase), with the same checks.
One question and one card a day, each chosen deterministically from the date: SE and M alternate
when both streams exist, and an item comes back only after the whole pool
(hundreds of items, so never within 42 days).

Env: TELEGRAM_BOT_TOKEN, TELEGRAM_CHANNEL (e.g. @fhemt), SUPABASE_URL,
SUPABASE_ANON_KEY. The token is never printed or logged.
Safety: everything is built and checked BEFORE the one API call; any problem
-> nothing is posted and the run exits with an error (red in Actions).

  python tools/social/telegram_post.py                 # auto: send what is due
  python tools/social/telegram_post.py --dry-run --preview-days 4  # due now + 4 days of posts
  python tools/social/telegram_post.py --kind card     # by hand (still once a day)
  (local data: --sources-json sources.json --local-cdn C:/kampuslink-content/_cdn_out)
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import os
import random
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'daily5'))
import pick_daily5 as d5  # noqa: E402  (same pools, resolve + checks)

PLAY_URL = 'https://play.google.com/store/apps/details?id=com.kampuslink.kampuslink'
MAX_Q, MAX_OPT, MAX_EXPL = 300, 100, 200
MAX_SOLUTION = 900  # the 21:30 reply stays readable on a phone
MAX_CARD_FRONT, MAX_CARD_BACK = 200, 600
KINDS = ('concept', 'short_calc', 'recall')

# Arabic texts (meaning in English; logged in docs/claude/ARABIC_GLOSSARY.md).
QOTD = 'سؤال اليوم'  # "question of the day"
CARD_HEAD = 'بطاقة اليوم'  # "card of the day"
SUBJECT_AR = {  # official Algerian subject names
    'svt': 'علوم الطبيعة والحياة',  # natural and life sciences
    'math': 'الرياضيات',  # mathematics
    'phys': 'العلوم الفيزيائية',  # physical sciences
}
STREAM_AR = {'se': 'علوم تجريبية', 'm': 'رياضيات'}  # experimental sciences / mathematics streams
BAC_AR = 'بكالوريا {year}'  # "bac <year>"
SOLUTION_LATER = 'الحل الكامل على الساعة 21:30'  # "full solution at 21:30"
# The Play Store line, only on Sunday's solution; it rotates through these.
LINK_LINES = [
    'حمّل فهمت مجانًا 👇',  # "download Fhemt for free 👇"
    'أسئلة أخرى مثل هذا في تطبيق فهمت 👇',  # "more questions like this in the Fhemt app 👇"
    'تدرّب أكثر مع تطبيق فهمت 👇',  # "practise more with the Fhemt app 👇"
    'راجع للبكالوريا مع فهمت، مجانًا 👇',  # "revise for the bac with Fhemt, for free 👇"
    'كل يوم أسئلة جديدة في فهمت 👇',  # "new questions every day in Fhemt 👇"
]

# slot -> (first minute, last minute) of its window, Algiers time
WINDOWS = {'poll': (13 * 60, 17 * 60 + 59), 'card': (20 * 60, 21 * 60 + 29),
           'solution': (21 * 60 + 30, 21 * 60 + 59)}
HEALTH_FROM = 18 * 60  # from 18:00 a missing poll is reported (once a day)
KEEP_DAYS = 30


def algiers_now() -> dt.datetime:
    return dt.datetime.now(dt.timezone.utc) + dt.timedelta(hours=1)


# ---------------------------------------------------------------- maths -> text

_SIMPLE = {
    r'\times': '×', r'\cdot': '·', r'\approx': '≈', r'\to': '→', r'\rightarrow': '→',
    r'\Rightarrow': '⇒', r'\infty': '∞', r'\leq': '≤', r'\le': '≤', r'\geq': '≥', r'\ge': '≥',
    r'\neq': '≠', r'\pm': '±', r'\tau': 'τ', r'\lambda': 'λ', r'\Delta': 'Δ', r'\alpha': 'α',
    r'\beta': 'β', r'\gamma': 'γ', r'\mu': 'µ', r'\pi': 'π', r'\theta': 'θ', r'\omega': 'ω',
    r'\%': '%', r'\,': ' ', r'\;': ' ', r'\ ': ' ', r'\quad': ' ', r'\left': '', r'\right': '',
    r'\ln': 'ln', r'\log': 'log', r'\lim': 'lim', r'\exp': 'exp', r'\sqrt': '√',
}
_SUP = str.maketrans('0123456789+-−n', '⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁻ⁿ')


def plain_math(text: str) -> str | None:
    """Telegram shows no LaTeX: turn simple maths into plain text; None when
    something is left that would read badly (the item is then skipped)."""

    def conv(m: re.Match) -> str:
        s = m.group(1)
        s = re.sub(r'\\text\{([^{}]*)\}', r'\1', s)
        s = re.sub(r'\\mathrm\{([^{}]*)\}', r'\1', s)
        s = re.sub(r'\\frac\{([^{}]*)\}\{([^{}]*)\}', r'(\1)/(\2)', s)
        # a space after a TeX command only ends the command name
        s = re.sub(r'(\\(?:cdot|times|to|approx|pm|neq|leq|geq|le|ge))\s+', r'\1', s)
        for k in sorted(_SIMPLE, key=len, reverse=True):
            s = s.replace(k, _SIMPLE[k])
        s = re.sub(r'\^\{([0-9+\-−n]+)\}', lambda x: x.group(1).translate(_SUP), s)
        s = re.sub(r'\^([0-9n])', lambda x: x.group(1).translate(_SUP), s)
        s = re.sub(r'_\{([^{}]*)\}', r'\1', s)
        s = re.sub(r'_([A-Za-z0-9])', r'\1', s)
        s = s.replace('{', '').replace('}', '')
        return s

    out = re.sub(r'\\\((.*?)\\\)', conv, text, flags=re.S)
    out = re.sub(r'\\\[(.*?)\\\]', conv, out, flags=re.S)
    out = re.sub(r'\s+', ' ', out.replace('\n', ' ')).strip()
    if any(c in out for c in '\\${}^_'):
        return None  # maths that would read badly as plain text
    return out


# ---------------------------------------------------------------- picking


def eligible(picker: d5.Picker) -> list[dict]:
    """Checked items that fit Telegram's limits, sorted by id."""
    out = []
    for subj, entries in picker.pool.items():
        if subj not in SUBJECT_AR:  # only maths, physics, SVT (not the shared mix_only subjects)
            continue
        for e in sorted(entries, key=lambda x: x['id']):
            # public channel: only stand-alone lesson quiz questions. Card
            # recalls borrow other cards' answers as wrong options, and set
            # slides often need the slides before them ("where did 6 come
            # from?").
            if e['kind'] not in KINDS or e.get('src') != 'quiz':
                continue
            q = d5.resolve(e, picker.manifests[e['module_id']], picker.fetch)
            if not q or d5.check(d5.clean(q)):
                continue
            ar = q['ar']
            prompt = plain_math(ar['prompt'])
            opts = [plain_math(o) for o in ar['options']]
            expl = plain_math(ar['solution'])
            if prompt is None or expl is None or any(o is None for o in opts):
                continue
            if not (3 <= len(opts) <= 4) or len({o for o in opts}) != len(opts):
                continue
            # the full solution goes out at 21:30 as it is (no rewriting); a
            # long one only changes the poll's pop-up to "full solution at 21:30"
            if len(expl) > MAX_SOLUTION or any(len(o) > MAX_OPT for o in opts):
                continue
            # an explanation must explain: not just a reference like "E2-D15"
            if len(expl) < 12 or re.search(r'\b[A-Z]\d+-[A-Z]?\d+\b', expl):
                continue
            out.append({'id': e['id'], 'subject': subj, 'prompt': prompt, 'options': opts,
                        'correct': q['correct'], 'explanation': expl,
                        'bac': e.get('bac') if isinstance(e.get('bac'), int) else None})
    return sorted(out, key=lambda x: x['id'])


def plain_lines(text: str) -> str | None:
    """plain_math line by line (a card back keeps its line breaks)."""
    lines = [plain_math(x) for x in (text or '').strip().split('\n') if x.strip()]
    if not lines or any(x is None for x in lines):
        return None
    return '\n'.join(lines)


def eligible_cards(picker: d5.Picker) -> list[dict]:
    """Reviewed flashcards that read well as plain text, sorted by id."""
    out, seen = [], set()
    for subj, entries in picker.pool.items():
        if subj not in SUBJECT_AR:  # only maths, physics, SVT (not the shared mix_only subjects)
            continue
        for e in sorted(entries, key=lambda x: x['id']):
            if e.get('src') != 'card' or e.get('card_id') in seen:
                continue
            seen.add(e.get('card_id'))
            q = d5.resolve(e, picker.manifests[e['module_id']], picker.fetch)
            if not q or d5.check(d5.clean(q)):
                continue
            raw = q['ar']['prompt'] + q['ar']['solution']
            if '\\(' in raw or '\\[' in raw:
                continue  # a card that needs formulas: skipped (plain text only)
            front = plain_math(q['ar']['prompt'])
            back = plain_lines(q['ar']['solution'])
            if not front or not back:
                continue
            if len(front) < 8 or len(front) > MAX_CARD_FRONT or len(back) > MAX_CARD_BACK:
                continue
            if re.search(r'\b[A-Z]\d+-[A-Z]?\d+\b', front + back):
                continue
            out.append({'id': e['id'], 'subject': subj, 'front': front, 'back': back})
    return sorted(out, key=lambda x: x['id'])


def pick_for(day: dt.date, streams: dict[str, list[dict]], salt: str = 'telegram') -> tuple[str, dict]:
    names = sorted(streams)
    stream = names[day.toordinal() % len(names)]  # SE and M alternate when both exist
    items = streams[stream]
    order = list(range(len(items)))
    random.Random(f'{salt}:{stream}').shuffle(order)  # fixed order per stream
    n = day.toordinal() // len(names)
    item = items[order[n % len(items)]]
    if 'options' not in item:  # a card
        return stream, item
    # shuffle the options for the day (pools often keep the right one first)
    rnd = random.Random(int(hashlib.sha256(f'tg:{stream}:{day}'.encode()).hexdigest()[:12], 16))
    idx = list(range(len(item['options'])))
    rnd.shuffle(idx)
    return stream, dict(item, options=[item['options'][i] for i in idx], correct=idx.index(item['correct']))


def poll_payload(stream: str, item: dict, channel: str) -> dict:
    tags = [QOTD, SUBJECT_AR.get(item['subject'], ''), STREAM_AR.get(stream, '')]
    if item.get('bac'):
        tags.append(BAC_AR.format(year=item['bac']))
    head = ' · '.join(t for t in tags if t)
    question = f'{head}\n{item["prompt"]}'
    if len(question) > MAX_Q:
        raise ValueError('question too long')
    return {
        'chat_id': channel,
        'question': question,
        'options': [{'text': o} for o in item['options']],
        'type': 'quiz',
        'correct_option_id': item['correct'],
        'explanation': item['explanation'] if len(item['explanation']) <= MAX_EXPL else SOLUTION_LATER,
        'is_anonymous': True,
    }


def link_line(day: dt.date, kind: str) -> str | None:
    """The Play Store line: only Sunday's solution (one rotating line)."""
    if kind != 'solution' or day.weekday() != 6:
        return None
    n = day.isocalendar()[1] % len(LINK_LINES)
    return f'{LINK_LINES[n]}\n{PLAY_URL}'


def solution_payload(explanation: str, channel: str, poll_message_id: int, day: dt.date) -> dict:
    """The reviewed solution, unchanged, as a reply to the day's poll."""
    link = link_line(day, 'solution')
    return {
        'chat_id': channel,
        'text': explanation + (f'\n\n{link}' if link else ''),
        'reply_parameters': {'message_id': poll_message_id, 'allow_sending_without_reply': False},
        'disable_web_page_preview': True,
    }


def card_payload(stream: str, item: dict, channel: str) -> dict:
    """«بطاقة اليوم»: the card's front as the question, its answer below. No link."""
    tags = (CARD_HEAD, SUBJECT_AR.get(item['subject'], ''), STREAM_AR.get(stream, ''))
    head = ' · '.join(t for t in tags if t)
    return {'chat_id': channel, 'text': f'{head}\n\n❓ {item["front"]}\n\n✅ {item["back"]}',
            'disable_web_page_preview': True}


def normalize_channel(raw: str) -> str:
    """Accepts '@fhemt', 'fhemt', 't.me/fhemt', 'https://t.me/fhemt' or a
    numeric id ('-100...') and returns what the Bot API expects."""
    c = raw.strip().rstrip('/')
    c = re.sub(r'^(https?://)?(www\.)?(t|telegram)\.me/', '', c)
    if re.fullmatch(r'-?\d+', c):
        return c
    return c if c.startswith('@') else '@' + c


# ---------------------------------------------------------------- send


def send(method: str, payload: dict) -> dict:
    # secrets pasted with a trailing line break are common: trim them
    token = os.environ.get('TELEGRAM_BOT_TOKEN', '').strip()
    if not token or any(c.isspace() for c in token):
        raise SystemExit('TELEGRAM_BOT_TOKEN is missing or has spaces inside')
    try:
        req = urllib.request.Request(
            f'https://api.telegram.org/bot{token}/{method}',
            data=json.dumps(payload, ensure_ascii=False).encode('utf-8'),
            headers={'Content-Type': 'application/json'}, method='POST')
        with urllib.request.urlopen(req, timeout=30) as r:
            body = json.loads(r.read().decode('utf-8'))
    except urllib.error.HTTPError as e:  # never print the URL (it holds the token)
        try:
            desc = json.loads(e.read().decode('utf-8')).get('description', '')
        except Exception:
            desc = ''
        raise SystemExit(f'Telegram refused {method}: HTTP {e.code} {desc}') from None
    except urllib.error.URLError as e:
        raise SystemExit(f'Telegram unreachable: {type(e.reason).__name__}') from None
    except Exception as e:  # any other error: its message could carry the URL
        raise SystemExit(f'Telegram call failed: {type(e).__name__}') from None
    if not body.get('ok'):
        raise SystemExit(f'Telegram refused {method}: {body.get("description", "")}')
    return body['result']


# ---------------------------------------------------------------- state + slots


def load_state(path: Path) -> dict:
    if not path.exists():
        return {'days': {}}
    data = json.loads(path.read_text(encoding='utf-8'))  # a broken file -> error, nothing sent
    if not isinstance(data, dict) or not isinstance(data.get('days'), dict):
        raise SystemExit('state file is not valid: nothing posted')
    return data


def save_state(path: Path, state: dict, today: dt.date) -> None:
    keep = {d: v for d, v in state['days'].items()
            if (today - dt.date.fromisoformat(d)).days <= KEEP_DAYS}
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps({'days': dict(sorted(keep.items()))}, ensure_ascii=False, indent=1) + '\n',
                    encoding='utf-8')


def due_slot(minute: int, sent: dict) -> str | None:
    """The slot whose window holds this minute of the day, if not sent yet."""
    for kind, (a, b) in WINDOWS.items():
        if a <= minute <= b and kind not in sent:
            return kind
    return None


def summary(lines: list[str]) -> None:
    print('\n'.join(lines))
    path = os.environ.get('GITHUB_STEP_SUMMARY')
    if path:
        with open(path, 'a', encoding='utf-8') as f:
            f.write('\n'.join(lines) + '\n')


_POOLS: dict = {}


def pools(args, what: str) -> dict[str, list[dict]]:
    """stream -> eligible questions ('poll') or cards ('card'); loaded once."""
    if 'pickers' not in _POOLS:
        fetch = d5.Fetcher(args.local_cdn)
        sources = d5.load_sources(args)
        _POOLS['pickers'] = {s: d5.Picker(s, mods, fetch, {})
                             for s, mods in (sources.get('streams') or {}).items()}
    if what not in _POOLS:
        pick = eligible if what == 'poll' else eligible_cards
        streams = {}
        for s, picker in _POOLS['pickers'].items():
            items = pick(picker)
            if len(items) > 42:  # enough for "no repeat within 42 days"
                streams[s] = items
        if not streams:
            raise SystemExit(f'no stream has enough checked items for the {what}: nothing posted')
        print(f'{what} pool sizes: { {s: len(v) for s, v in streams.items()} }')
        _POOLS[what] = streams
    return _POOLS[what]


def build_poll(args, day: dt.date, channel: str) -> tuple[dict, dict]:
    stream, item = pick_for(day, pools(args, 'poll'))
    print(f'{day} poll {stream}: {item["id"]} ({item["subject"]})')
    return poll_payload(stream, item, channel), item


def build_card(args, day: dt.date, channel: str) -> tuple[dict, dict]:
    stream, item = pick_for(day, pools(args, 'card'), salt='telegram-card')
    print(f'{day} card {stream}: {item["id"]} ({item["subject"]})')
    return card_payload(stream, item, channel), item


def _hm(m: int) -> str:
    return f'{m // 60:02d}:{m % 60:02d}'


def main(argv=None) -> int:
    # Arabic in --dry-run output: a Windows console (cp1252) cannot print it otherwise.
    if hasattr(sys.stdout, 'reconfigure'):
        sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    ap = argparse.ArgumentParser()
    ap.add_argument('--kind', choices=['auto', 'poll', 'card', 'solution'], default='auto',
                    help='auto = what is due now (default); a kind = by hand, 07:00-22:00, once a day')
    ap.add_argument('--state-dir', default='tg_state', help='sent.json is read / written here')
    ap.add_argument('--dry-run', action='store_true', help='build and print, send nothing, change nothing')
    ap.add_argument('--sources-json')
    ap.add_argument('--local-cdn')
    ap.add_argument('--preview-days', type=int, default=1, help='dry run: show the posts of this many days')
    ap.add_argument('--now', help='YYYY-MM-DDTHH:MM Algiers time (tests only)')
    args = ap.parse_args(argv)

    now = dt.datetime.fromisoformat(args.now) if args.now else algiers_now()
    day, minute = now.date(), now.hour * 60 + now.minute
    channel = normalize_channel(os.environ.get('TELEGRAM_CHANNEL', '@channel'))
    state_file = Path(args.state_dir) / 'sent.json'
    state = load_state(state_file)
    sent = state['days'].setdefault(day.isoformat(), {})
    if 'session' in sent and 'card' not in sent:  # the 20:00 slot was called 'session' until 2 Dec
        sent['card'] = sent.pop('session')
    status = [f'### Telegram {day} {now:%H:%M} Algiers' + (' (DRY RUN: nothing sent)' if args.dry_run else '')]
    for k, (a, b) in WINDOWS.items():
        mark = f'sent at {sent[k]["at"]} (message {sent[k]["message_id"]})' if k in sent else 'not sent'
        status.append(f'- {k} ({_hm(a)}-{_hm(b)}): {mark}')

    if args.kind == 'auto':
        kind = due_slot(minute, sent)
        if kind == 'solution' and 'poll' not in sent:
            status.append('- solution skipped: no poll was sent today')
            kind = None
    else:
        kind = args.kind
        if not args.dry_run:
            if not (7 * 60 <= minute < 22 * 60):
                raise SystemExit(f'{now:%H:%M} Algiers: quiet hours (22:00-07:00), nothing posted')
            if kind in sent:
                raise SystemExit(f'{kind} was already sent today: nothing posted')

    # health: from 18:00 a missing poll fails one run that day (GitHub emails it)
    alarm = (args.kind == 'auto' and minute >= HEALTH_FROM and 'poll' not in sent
             and not sent.get('health_alarm'))

    if args.dry_run:  # what is due now + the posts of the next days
        status.append(f'- due now: {kind or "nothing"}')
        if alarm:
            status.append("- HEALTH: today's 13:00 poll was NOT sent (a real run would go red once)")
        summary(status)
        for k in range(max(1, args.preview_days)):
            d = day + dt.timedelta(days=k)
            print(f'\n=============== {d} ({d:%A})')
            posts = []
            try:
                poll, item = build_poll(args, d, channel)
                reply_to = (sent.get('poll', {}).get('message_id') if k == 0 else None) or 0
                posts += [('poll', poll), ('solution', solution_payload(item['explanation'], channel, reply_to, d))]
            except Exception as e:  # dry run: show the problem, keep going
                print(f'--- poll / solution could not be built: {e}')
            try:
                posts.append(('card', build_card(args, d, channel)[0]))
            except Exception as e:
                print(f'--- card could not be built: {e}')
            for slot in WINDOWS:
                for name, payload in posts:
                    if name == slot:
                        mark = '   <== WOULD BE SENT NOW' if k == 0 and slot == kind else ''
                        print(f'--- {slot} ({_hm(WINDOWS[slot][0])}){mark}')
                        print(json.dumps(payload, ensure_ascii=False, indent=1))
        return 0

    if kind is None:
        status.append('- nothing due now')
    else:
        extra = {}
        if kind == 'poll':
            payload, item = build_poll(args, day, channel)
            method = 'sendPoll'
            extra = {'item': item['id'], 'explanation': item['explanation']}
        elif kind == 'card':
            payload, item = build_card(args, day, channel)
            method = 'sendMessage'
            extra = {'item': item['id']}
        else:
            poll = sent.get('poll')
            if not poll:
                raise SystemExit(f'no poll sent on {day}: nothing posted')
            payload = solution_payload(poll['explanation'], channel, int(poll['message_id']), day)
            method = 'sendMessage'
        result = send(method, payload)
        sent[kind] = {'message_id': result.get('message_id'), 'at': f'{now:%H:%M}', **extra}
        save_state(state_file, state, day)  # at once: the workflow commits it even if later steps fail
        status.append(f'- SENT {kind} now: message {result.get("message_id")}')
    rc = 0
    if alarm:
        sent['health_alarm'] = f'{now:%H:%M}'
        status.append("- **HEALTH: today's 13:00 poll was NOT sent.** GitHub probably skipped or delayed "
                      "the runs between 13:00 and 18:00. Tonight's solution will be skipped. "
                      '(This run is red once to send you an email; the next runs are normal.)')
        rc = 1
        out = os.environ.get('GITHUB_OUTPUT')
        if out:  # the workflow's alert step skips this one: kl-push already sends the founder 'poll not posted'
            with open(out, 'a', encoding='utf-8') as f:
                f.write('health_only=true' + chr(10))
    save_state(state_file, state, day)
    summary(status)
    return rc


if __name__ == '__main__':
    sys.exit(main())
