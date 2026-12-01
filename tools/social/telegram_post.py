#!/usr/bin/env python3
"""Posts to the public Fhemt Telegram channel (Bot API, stdlib only).

  --kind poll     13:00 Algiers: «سؤال اليوم» quiz poll (3-4 options, the right
                  answer set, short solution as the explanation)
  --kind session  20:00 Algiers: «حصة المراجعة الآن · 5 أسئلة جديدة في التطبيق»
                  + the Play Store link
  --kind solution 21:30 Algiers: the day's full reviewed solution (unchanged),
                  as a REPLY to that day's 13:00 poll, + «أسئلة أخرى مثل هذا
                  في التطبيق 👇» + the Play Store link

The poll run writes --state-dir/poll-<day>.json ({day, item, message_id}); the
workflow keeps it in the Actions cache for the 21:30 run. Max 3 posts a day.

Questions come from the same reviewed duel pools as the Daily 5 (CDN
manifests, via daily5_sources() on Supabase), with the same checks. One
question a day, chosen deterministically from the date: SE and M alternate
when both streams exist, and an item comes back only after the whole pool
(hundreds of items, so never within 42 days).

Env: TELEGRAM_BOT_TOKEN, TELEGRAM_CHANNEL (e.g. @fhemt), SUPABASE_URL,
SUPABASE_ANON_KEY. The token is never printed or logged.
Safety: everything is built and checked BEFORE the one API call; any problem
-> nothing is posted and the run exits with an error (red in Actions).
Nothing is posted from 22:00 to 07:00 Algiers.

  # dry run (no token needed, nothing sent):
  python tools/social/telegram_post.py --kind poll --dry-run \
      --sources-json sources.json --local-cdn C:/kampuslink-content/_cdn_out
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
KINDS = ('concept', 'short_calc', 'recall')

# Arabic texts (meaning in English; logged in docs/claude/ARABIC_GLOSSARY.md).
QOTD = 'سؤال اليوم'  # "question of the day"
SESSION = 'حصة المراجعة الآن · 5 أسئلة جديدة في التطبيق'  # "revision session now · 5 new questions in the app"
SUBJECT_AR = {  # official Algerian subject names
    'svt': 'علوم الطبيعة والحياة',  # natural and life sciences
    'math': 'الرياضيات',  # mathematics
    'phys': 'العلوم الفيزيائية',  # physical sciences
}
STREAM_AR = {'se': 'علوم تجريبية', 'm': 'رياضيات'}  # experimental sciences / mathematics streams
BAC_AR = 'بكالوريا {year}'  # "bac <year>"
SOLUTION_LATER = 'الحل الكامل على الساعة 21:30'  # "full solution at 21:30"
MORE_IN_APP = 'أسئلة أخرى مثل هذا في التطبيق 👇'  # "more questions like this in the app 👇"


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


def pick_for(day: dt.date, streams: dict[str, list[dict]]) -> tuple[str, dict]:
    names = sorted(streams)
    stream = names[day.toordinal() % len(names)]  # SE and M alternate when both exist
    items = streams[stream]
    order = list(range(len(items)))
    random.Random(f'telegram:{stream}').shuffle(order)  # fixed order per stream
    n = day.toordinal() // len(names)
    item = items[order[n % len(items)]]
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


def solution_payload(item: dict, channel: str, poll_message_id: int) -> dict:
    """The reviewed solution, unchanged, as a reply to the day's poll."""
    return {
        'chat_id': channel,
        'text': f'{item["explanation"]}\n\n{MORE_IN_APP}\n{PLAY_URL}',
        'reply_parameters': {'message_id': poll_message_id, 'allow_sending_without_reply': False},
        'disable_web_page_preview': True,
    }


def session_payload(channel: str) -> dict:
    return {'chat_id': channel, 'text': f'{SESSION}\n{PLAY_URL}', 'disable_web_page_preview': False}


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


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('--kind', choices=['poll', 'session', 'solution'], required=True)
    ap.add_argument('--state-dir', default='tg_state', help='poll-<day>.json is written / read here')
    ap.add_argument('--reply-to', type=int, help='solution: the poll message id (else from the state file)')
    ap.add_argument('--dry-run', action='store_true', help='build and print, send nothing')
    ap.add_argument('--sources-json')
    ap.add_argument('--local-cdn')
    ap.add_argument('--day', help='YYYY-MM-DD (default: today in Algiers)')
    args = ap.parse_args(argv)

    now = algiers_now()
    if not args.dry_run and not (7 <= now.hour < 22):
        print(f'{now:%H:%M} Algiers: quiet hours (22:00-07:00), nothing posted.')
        return 0
    channel = normalize_channel(os.environ.get('TELEGRAM_CHANNEL', '@channel'))
    day = dt.date.fromisoformat(args.day) if args.day else now.date()
    state = Path(args.state_dir) / f'poll-{day.isoformat()}.json'
    if args.kind == 'solution' and args.reply_to is None and not state.exists():
        raise SystemExit(f'no poll state for {day}: nothing posted')
    if args.kind == 'session':
        payload, method = session_payload(channel), 'sendMessage'
    else:
        fetch = d5.Fetcher(args.local_cdn)
        sources = d5.load_sources(args)
        streams = {}
        for stream, modules in (sources.get('streams') or {}).items():
            items = eligible(d5.Picker(stream, modules, fetch, {}))
            if len(items) > 42:  # enough for "no repeat within 42 days"
                streams[stream] = items
        if not streams:
            raise SystemExit('no stream has enough checked questions: nothing posted')
        stream, item = pick_for(day, streams)
        if args.kind == 'poll':
            payload, method = poll_payload(stream, item, channel), 'sendPoll'
        else:
            reply_to = args.reply_to
            if reply_to is None:
                if not state.exists():
                    raise SystemExit(f'no poll state for {day}: nothing posted')
                saved = json.loads(state.read_text(encoding='utf-8'))
                if saved.get('item') != item['id']:
                    raise SystemExit('the saved poll is another question: nothing posted')
                reply_to = int(saved['message_id'])
            payload, method = solution_payload(item, channel, reply_to), 'sendMessage'
        print(f'{day} {stream}: {item["id"]} ({item["subject"]}); pool sizes '
              f'{ {s: len(v) for s, v in streams.items()} }')
    if args.dry_run:
        print(json.dumps(payload, ensure_ascii=False, indent=1))
        return 0
    result = send(method, payload)
    print(f'posted {method}: message {result.get("message_id")}')
    if args.kind == 'poll':
        state.parent.mkdir(parents=True, exist_ok=True)
        state.write_text(json.dumps({'day': day.isoformat(), 'item': item['id'],
                                     'message_id': result.get('message_id')}), encoding='utf-8')
    return 0


if __name__ == '__main__':
    sys.exit(main())
