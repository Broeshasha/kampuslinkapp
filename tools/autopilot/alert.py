"""Private Telegram message from the Fhemt bot to the founder (autopilot alerts). GitHub Actions use it when a run
goes red or when a backup was used. Needs TELEGRAM_BOT_TOKEN and FOUNDER_CHAT_ID (repository secrets); without them
it prints a note and exits 0 (GitHub's own failure e-mail is the backup). Never prints the bot URL or the token.

  python tools/autopilot/alert.py "Daily 5 for M tomorrow was broken: backup questions used." --fixed
  python tools/autopilot/alert.py --once-per-day "The Night Battle job failed (...)"

--once-per-day (advisor 19 Dec, health check fix 2): a job that fails again and again (it is restarted every hour)
sends ONE message per Algiers day. Before sending it asks GitHub whether an EARLIER run of the same workflow already
failed today; if yes, nothing is sent (that run already told the founder). Needs GH_TOKEN (github.token, permission
actions: read). When GitHub cannot be asked, the message is sent (better twice than never).
"""
import datetime as dt
import json
import os
import re
import sys
import urllib.request

ALGIERS = dt.timezone(dt.timedelta(hours=1))  # Algeria = UTC+1 all year, no summer time


def algiers_midnight_utc(now=None) -> str:
    """Start of today (Algiers) in UTC, as GitHub's `created` filter wants it."""
    now = now or dt.datetime.now(dt.timezone.utc)
    local = now.astimezone(ALGIERS)
    start = dt.datetime(local.year, local.month, local.day, tzinfo=ALGIERS).astimezone(dt.timezone.utc)
    return start.strftime('%Y-%m-%dT%H:%M:%SZ')


def workflow_file(ref: str) -> str:
    """GITHUB_WORKFLOW_REF = owner/repo/.github/workflows/x.yml@refs/heads/main -> x.yml"""
    m = re.search(r'\.github/workflows/([^@/]+)@', ref or '')
    return m.group(1) if m else ''


def earlier_failure_today(runs: list, run_id: str) -> bool:
    return any(str(r.get('id')) != str(run_id) and r.get('conclusion') == 'failure' for r in runs)


def already_told_today(env=os.environ, opener=urllib.request.urlopen, now=None) -> bool:
    token = env.get('GH_TOKEN', '').strip()
    repo = env.get('GITHUB_REPOSITORY', '').strip()
    run_id = env.get('GITHUB_RUN_ID', '').strip()
    wf = workflow_file(env.get('GITHUB_WORKFLOW_REF', ''))
    if not (token and repo and run_id and wf):
        print('alert: once-per-day check skipped (not inside GitHub Actions) - sending')
        return False
    url = (f'https://api.github.com/repos/{repo}/actions/workflows/{wf}/runs'
           f'?status=failure&per_page=20&created=%3E%3D{algiers_midnight_utc(now)}')
    req = urllib.request.Request(url, headers={'authorization': f'Bearer {token}', 'accept': 'application/vnd.github+json',
                                               'x-github-api-version': '2022-11-28', 'user-agent': 'fhemt-autopilot'})
    try:
        with opener(req, timeout=20) as r:
            runs = json.loads(r.read().decode()).get('workflow_runs', [])
    except Exception as e:
        print(f'alert: could not ask GitHub ({type(e).__name__}) - sending')
        return False
    if earlier_failure_today(runs, run_id):
        print('alert: an earlier run of this job already failed today - founder already told, not sent again')
        return True
    return False


def send(text: str, fixed: bool = False, info: bool = False) -> bool:
    token = os.environ.get('TELEGRAM_BOT_TOKEN', '').strip()
    chat = os.environ.get('FOUNDER_CHAT_ID', '').strip()
    if not token or not chat:
        print('alert: no FOUNDER_CHAT_ID / TELEGRAM_BOT_TOKEN secret - not sent (GitHub e-mail is the backup)')
        return False
    body = json.dumps({'chat_id': chat, 'disable_web_page_preview': True,
                       'text': 'Fhemt autopilot\n' + ('ℹ ' if info else '✅ Fixed itself: ' if fixed else '⚠ ') + text[:3500]}).encode()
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
    flags = {'--fixed', '--info', '--once-per-day'}  # --info = good news, nothing to do
    args = [a for a in sys.argv[1:] if a not in flags]
    if '--once-per-day' in sys.argv and already_told_today():
        sys.exit(0)
    send(' '.join(args) or 'A job failed (no details).', '--fixed' in sys.argv, '--info' in sys.argv)
    sys.exit(0)
