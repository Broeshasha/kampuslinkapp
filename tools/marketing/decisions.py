"""Monday decision questions (agreed with the Eagle Eye session 21 Dec: Option B, no webhook).

send_questions(): each question is ONE private Telegram message to the founder with inline buttons,
                  callback_data "gdq:<id>:<option index>". The AI only proposes; a button changes nothing in the app.
collect():        the workflow polls the bot's getUpdates a few times Monday-Tuesday. Only button presses from
                  FOUNDER_CHAT_ID with data "gdq:..." are forwarded to Eagle Eye (god_decision_answer). Each press is
                  acknowledged and the message is edited to "Recorded: <option>". Other updates are only acknowledged
                  (Telegram keeps updates 24 h; this bot has no webhook and no other reader).
"""
from __future__ import annotations

import json
import os
import re
import urllib.request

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


def collect(bot: Bot, god, max_rounds: int = 5) -> dict:
    """Forward the founder's button presses to Eagle Eye. Returns counts. Never loops more than max_rounds pages."""
    out = {'recorded': 0, 'ignored': 0, 'failed': 0, 'note': ''}
    offset = None
    for _ in range(max_rounds):
        body = {'timeout': 0, 'allowed_updates': ['callback_query']}
        if offset is not None:
            body['offset'] = offset
        r = bot.call('getUpdates', body)
        if not r.get('ok'):
            out['note'] = 'a webhook is set on the bot (409)' if r.get('code') == 409 else f'getUpdates failed ({r.get("error")})'
            return out
        ups = r.get('result') or []
        if not ups or out['failed']:
            break
        for u in ups:
            offset = u['update_id'] + 1
            cq = u.get('callback_query') or {}
            m = DATA.match(cq.get('data') or '')
            if not m or str((cq.get('from') or {}).get('id')) != bot.chat:
                out['ignored'] += 1
                continue
            qid, opt = m.group(1), int(m.group(2))
            try:
                ok = god.answer(qid, opt, int(bot.chat))
            except Exception:
                ok = False
            if not ok:  # keep this press in Telegram's queue: the next poll tries again (until Telegram drops it, 24 h)
                out['failed'] += 1
                offset = u['update_id']
                break
            out['recorded'] += 1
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
    if offset is not None:
        bot.call('getUpdates', {'offset': offset, 'timeout': 0})  # acknowledge the last page
    return out
