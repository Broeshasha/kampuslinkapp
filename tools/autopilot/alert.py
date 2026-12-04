"""Private Telegram message from the Fhemt bot to the founder (autopilot alerts). GitHub Actions use it when a run
goes red or when a backup was used. Needs TELEGRAM_BOT_TOKEN and FOUNDER_CHAT_ID (repository secrets); without them
it prints a note and exits 0 (GitHub's own failure e-mail is the backup). Never prints the bot URL or the token.

  python tools/autopilot/alert.py "Daily 5 for M tomorrow was broken: backup questions used." --fixed
"""
import json
import os
import sys
import urllib.request


def send(text: str, fixed: bool = False) -> bool:
    token = os.environ.get('TELEGRAM_BOT_TOKEN', '').strip()
    chat = os.environ.get('FOUNDER_CHAT_ID', '').strip()
    if not token or not chat:
        print('alert: no FOUNDER_CHAT_ID / TELEGRAM_BOT_TOKEN secret - not sent (GitHub e-mail is the backup)')
        return False
    body = json.dumps({'chat_id': chat, 'disable_web_page_preview': True,
                       'text': 'Fhemt autopilot\n' + ('✅ Fixed itself: ' if fixed else '⚠ ') + text[:3500]}).encode()
    req = urllib.request.Request(f'https://api.telegram.org/bot{token}/sendMessage', data=body,
                                 headers={'content-type': 'application/json'})
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            ok = r.status == 200
    except Exception as e:  # the message never carries the URL (it holds the token)
        print(f'alert: Telegram refused ({type(e).__name__})')
        return False
    print('alert: sent' if ok else 'alert: not sent')
    return ok


if __name__ == '__main__':
    args = [a for a in sys.argv[1:] if a != '--fixed']
    send(' '.join(args) or 'A job failed (no details).', '--fixed' in sys.argv)
    sys.exit(0)
