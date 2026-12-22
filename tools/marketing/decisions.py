"""Monday decision questions (agreed with the God mode session 21 Dec: Option B, no webhook).

send_questions(): each question is ONE private Telegram message to the founder with inline buttons,
                  callback_data "gdq:<id>:<option index>". The AI only proposes; a button changes nothing in the app.
collect():        the shared update reader (bot_updates.py, run by the daily posting job) polls getUpdates. Only button presses from
                  FOUNDER_CHAT_ID with data "gdq:..." are forwarded to God mode (god_decision_answer). Each press is
                  acknowledged and the message is edited to "Recorded: <option>". Other updates are only acknowledged
                  (Telegram keeps updates 24 h; this bot has no webhook and no other reader).
"""
from __future__ import annotations

import json
import os
import re
import urllib.request

import bot_updates as U

DATA = re.compile(r'^gdq:([A-Za-z0-9_\-]{1,40}):([0-2])$')


class Bot:
    def __init__(self, env=os.environ, opener=urllib.request.urlopen):
        self.token = env.get('TELEGRAM_BOT_TOKEN', '').strip()
        self.chat = env.get('FOUNDER_CHAT_ID', '').strip()
        self.opener = opener

    @property
    def ready(self):
        return bool(self.token and self.chat)

    def call(self, method: str, body: dict):
        req = urllib.request.Request(f'https://api.telegram.org/bot{self.token}/{method}', data=json.dumps(body).encode(),
                                     headers={'content-type': 'application/json'})
        try:
            with self.opener(req, timeout=40) as r:
                return json.loads(r.read().decode('utf-8'))
        except Exception as e:  # never print the URL (it holds the token)
            return {'ok': False, 'error': type(e).__name__, 'code': getattr(e, 'code', None)}


def question_text(q: dict, week: int) -> str:
    return (f'Monday question (week {week})\n\n{q["question"]}\n\nWhy: {q.get("why", "")}\n\n'
            'Drafted by the AI from your public numbers. Your answer only goes into your decision log.')


def send_questions(bot: Bot, questions: list[dict], ids: list[str], week: int) -> int:
    sent = 0
    for q, qid in zip(questions, ids):
        kb = [[{'text': o[:40], 'callback_data': f'gdq:{qid}:{i}'}] for i, o in enumerate(q['options'][:3])]
        r = bot.call('sendMessage', {'chat_id': bot.chat, 'text': question_text(q, week)[:3500],
                                     'reply_markup': {'inline_keyboard': kb}})
        sent += 1 if r.get('ok') else 0
    return sent


def answer_handler(bot: Bot, god):
    """Route "gdq" of the shared update reader: forward one press to God mode's decision log."""
    def handle(cq: dict) -> str:
        m = DATA.match(cq.get('data') or '')
        if not m:
            return U.IGNORE
        qid, opt = m.group(1), int(m.group(2))
        try:
            ok = god.answer(qid, opt, int(bot.chat))
        except Exception:
            ok = False
        if not ok:  # kept in Telegram's queue: the next run tries again
            return U.RETRY
        bot.call('answerCallbackQuery', {'callback_query_id': cq.get('id'), 'text': 'Recorded'})
        msg = cq.get('message') or {}
        if msg.get('message_id'):
            label = ''
            for row in ((msg.get('reply_markup') or {}).get('inline_keyboard') or []):
                for b in row:
                    if b.get('callback_data') == cq.get('data'):
                        label = b.get('text', '')
            bot.call('editMessageText', {'chat_id': bot.chat, 'message_id': msg['message_id'],
                                         'text': (msg.get('text') or '')[:3000] + f'\n\n✅ Recorded: {label}'})
        return U.DONE
    return handle


def collect(bot: Bot, god, max_rounds: int = 5) -> dict:
    """Decision answers only (kept for the weekly job's tests). The daily posting job reads ALL routes at once."""
    r = U.read(bot, {'gdq': answer_handler(bot, god)}, max_rounds)
    return {'recorded': r['done'], 'ignored': r['ignored'], 'failed': r['retry'], 'note': r['note']}
