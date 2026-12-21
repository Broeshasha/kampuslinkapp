"""One private Telegram line from the Fhemt bot to the founder (secrets TELEGRAM_BOT_TOKEN + FOUNDER_CHAT_ID, which
the app repo already has). Never prints the token or the bot URL. Without the secrets: prints a note, returns False."""
from __future__ import annotations

import json
import os
import urllib.request


def send(text: str, opener=urllib.request.urlopen, env=os.environ) -> bool:
    token = env.get('TELEGRAM_BOT_TOKEN', '').strip()
    chat = env.get('FOUNDER_CHAT_ID', '').strip()
    if not token or not chat:
        print('notify: no TELEGRAM_BOT_TOKEN / FOUNDER_CHAT_ID - not sent. Text was:\n  ' + text)
        return False
    body = json.dumps({'chat_id': chat, 'disable_web_page_preview': True,
                       'text': 'Fhemt marketing\n' + text[:3500]}).encode()
    req = urllib.request.Request(f'https://api.telegram.org/bot{token}/sendMessage', data=body,
                                 headers={'content-type': 'application/json'})
    try:
        with opener(req, timeout=20) as r:
            ok = r.status == 200
    except Exception as e:
        print(f'notify: Telegram refused ({type(e).__name__})')
        return False
    print('notify: sent' if ok else 'notify: not sent')
    return ok
