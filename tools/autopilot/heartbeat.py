"""Watch the watcher (advisor 19 Dec, health check fix 5). kl-push writes v1/autopilot/heartbeat.json on the CDN
once an hour ({"at": ISO time, "worker": "kl-push"}). The daily check job reads it: when kl-push has been silent for
more than MAX_HOURS, the founder gets one Telegram alert (kl-push itself cannot say that it is dead).
No file yet (404, kl-push not redeployed) = nothing to say. The CDN cannot be read = nothing to say (the check job
itself would fail then and alert).

  python tools/autopilot/heartbeat.py            # prints the state; alerts when stale
"""
import datetime as dt
import json
import os
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import alert  # noqa: E402

URL = 'https://files.kampus-link.com/v1/autopilot/heartbeat.json'
MAX_HOURS = 3


def age_hours(beat: dict, now: dt.datetime):
    try:
        at = dt.datetime.fromisoformat(str(beat['at']).replace('Z', '+00:00'))
    except Exception:
        return None
    return (now - at).total_seconds() / 3600


def verdict(code, beat, now):
    """-> (alert_text or None, note)"""
    if code == 404:
        return None, 'no heartbeat file yet (kl-push not redeployed with it)'
    if code != 200 or not isinstance(beat, dict):
        return None, f'heartbeat not readable (HTTP {code})'
    age = age_hours(beat, now)
    if age is None:
        return None, 'heartbeat file has no valid time'
    if age > MAX_HOURS:
        return (f'kl-push (pushes, alerts and the job starter) has been silent for {age:.0f} hours '
                f'(last sign of life {beat["at"]} UTC). Its own alerts cannot reach you while it is down. '
                'Tell Claude. Check: Cloudflare > Workers > kl-push > Logs.'), f'STALE: {age:.1f} h'
    return None, f'kl-push alive ({age:.1f} h ago)'


def fetch(url=URL, opener=urllib.request.urlopen):
    req = urllib.request.Request(f'{url}?t={int(time.time())}', headers={'user-agent': 'fhemt-autopilot'})
    try:
        with opener(req, timeout=20) as r:
            return r.status, json.loads(r.read().decode())
    except urllib.error.HTTPError as e:
        return e.code, None
    except Exception:
        return 0, None


if __name__ == '__main__':
    code, beat = fetch()
    text, note = verdict(code, beat, dt.datetime.now(dt.timezone.utc))
    print('heartbeat:', note)
    if text and os.environ.get('NO_ALERT') != '1':
        alert.send(text)
    sys.exit(0)
