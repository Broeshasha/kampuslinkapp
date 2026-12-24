"""The ONE reader of the Fhemt bot's updates (getUpdates, no webhook).

Telegram keeps a bot's updates for 24 h and forgets them once a reader confirms an offset, for EVERY reader. So two
jobs that both call getUpdates would eat each other's button presses. Rule: only this module reads updates, and the
workflows that use it share the GitHub concurrency group "fhemt-bot-updates" (never two readers at the same time).

Checked 22 Dec: no code in kampuslinkapp sets a webhook; kl-push and the channel poster (tools/social) only SEND.

Routes (only the founder, in their own private chat with the bot = FOUNDER_CHAT_ID; everything else is acknowledged and ignored):
  callback data "gdq:..."  -> Monday decision answers (decisions.py, God mode decision log)
  callback data "pv:..."   -> daily posting buttons (posting.py)
  a message "/command ..." -> posting commands (/done, /science-ok, /hold, /status, /report, /week)
A handler returns DONE (acknowledged), RETRY (kept in Telegram's queue, the next run tries again; reading stops
there so the order is kept) or IGNORE. A route with no handler in this run (its secrets are missing) = RETRY.
"""
from __future__ import annotations

DONE, RETRY, IGNORE = 'done', 'retry', 'ignore'


def route_of(update: dict) -> tuple[str, dict, str]:
    """(route, the part of the update, sender id). route '' = not ours."""
    cq = update.get('callback_query')
    if cq:
        data = cq.get('data') or ''
        return (data.split(':', 1)[0] if ':' in data else ''), cq, str((cq.get('from') or {}).get('id'))
    msg = update.get('message')
    if msg:
        text = (msg.get('text') or '').strip()
        return ('cmd' if text.startswith('/') else ''), msg, str((msg.get('from') or {}).get('id'))
    return '', {}, ''


def in_founder_chat(part: dict, who: str, chat: str) -> bool:
    """Sender AND chat must be the founder's: a command typed in a group with the bot does not count."""
    c = part.get('chat') or (part.get('message') or {}).get('chat') or {}
    return who == str(chat) and str(c.get('id', chat)) == str(chat)


def read(bot, handlers: dict, max_rounds: int = 5) -> dict:
    """Read and dispatch the founder's updates. handlers: {route: fn(part) -> DONE/RETRY/IGNORE, or None}.
    Returns counts per result and a note. Never more than max_rounds pages; never prints update contents."""
    out = {'done': 0, 'ignored': 0, 'retry': 0, 'note': '', 'by_route': {}}
    offset = None
    stop = False
    for _ in range(max_rounds):
        body = {'timeout': 0, 'allowed_updates': ['callback_query', 'message']}
        if offset is not None:
            body['offset'] = offset
        r = bot.call('getUpdates', body)
        if not r.get('ok'):
            out['note'] = 'a webhook is set on the bot (409)' if r.get('code') == 409 else f'getUpdates failed ({r.get("error")})'
            return out
        ups = r.get('result') or []
        if not ups or stop:
            break
        for u in ups:
            offset = u['update_id'] + 1
            route, part, who = route_of(u)
            fn = handlers.get(route, IGNORE) if route else IGNORE
            if not in_founder_chat(part, who, bot.chat) or fn == IGNORE:
                out['ignored'] += 1
                continue
            if fn is None:
                res = RETRY
            else:
                try:
                    res = fn(part)
                except Exception:
                    res = RETRY
            if res == RETRY:  # keep it: the next run tries again (Telegram drops it after 24 h)
                out['retry'] += 1
                offset = u['update_id']
                stop = True
                break
            key = 'done' if res == DONE else 'ignored'
            out[key] += 1
            if res == DONE:
                out['by_route'][route] = out['by_route'].get(route, 0) + 1
        if stop:
            break
    if offset is not None:
        bot.call('getUpdates', {'offset': offset, 'timeout': 0})  # confirm what was handled
    return out
