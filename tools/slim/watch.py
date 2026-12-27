"""After the night run: is kl-push alive, and does the Cloudflare key of GitHub end soon? One Telegram message each, only when wrong.
kl-push watches this job (slim.js); this job watches kl-push: if one of the two dies, the other one says it."""
import json
import os
import sys
import urllib.error
import urllib.request
from datetime import datetime, timezone

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "autopilot"))
from alert import send  # noqa: E402

ACCOUNT = "https://api.cloudflare.com/client/v4/accounts/{}/tokens/verify"  # a key of the account, not of the person
BEAT = "https://files.kampus-link.com/v1/autopilot/heartbeat.json"
VERIFY = "https://api.cloudflare.com/client/v4/user/tokens/verify"
WARN_DAYS = (21, 14, 7, 3, 2, 1, 0)


def fetch(url, token=None):
    head = {"user-agent": "fhemt-autopilot", **({"authorization": f"Bearer {token}"} if token else {})}
    try:
        with urllib.request.urlopen(urllib.request.Request(url, headers=head), timeout=20) as r:
            return r.status, json.loads(r.read())
    except urllib.error.HTTPError as e:
        return e.code, None
    except (OSError, ValueError):
        return 0, None


def when(text):
    try:
        t = datetime.fromisoformat(str(text).replace("Z", "+00:00"))
        return t if t.tzinfo else t.replace(tzinfo=timezone.utc)
    except ValueError:
        return None


def heartbeat(code, body, now):
    at = when((body or {}).get("at")) if code == 200 else None
    if at is None:
        return None, f"kl-push: not known (HTTP {code})"
    h = (now - at).total_seconds() / 3600
    if h > 3:
        return (f"kl-push has been silent for {h:.0f} hours: no reminders, no morning report, no alerts. Lessons still work. See the runbook, 'kl-push is silent'.", f"kl-push: silent for {h:.0f} hours")
    return None, "kl-push: alive"


def cloudflare(code, body, now):
    r = (body or {}).get("result") or {}
    if code in (400, 401, 403) or r.get("status") in ("disabled", "expired"):
        return "The Cloudflare key in GitHub (CLOUDFLARE_API_TOKEN) does not work any more. Backups and new Daily 5 files stop. See the runbook, 'Keys'.", "Cloudflare key: refused"
    end = when(r.get("expires_on")) if r.get("expires_on") else None
    if end is None:
        return None, "Cloudflare key: no end date" if code == 200 else f"Cloudflare key: not known (HTTP {code})"
    days = (end - now).days
    text = f"The Cloudflare key in GitHub (CLOUDFLARE_API_TOKEN) ends in {days} days. After that backups and new Daily 5 files stop. Renew it now: runbook, 'Keys'."
    return (text if days in WARN_DAYS else None), f"Cloudflare key: {days} days left"


def verify(token, account, get=fetch):
    """Cloudflare checks the two kinds of keys at two addresses. The wrong one says "refused" for a good key."""
    code, body = get(VERIFY, token)
    if code in (400, 401, 403):
        if not account:
            return 0, None  # cannot tell: say nothing
        code, body = get(ACCOUNT.format(account), token)
    return code, body


def main():
    now = datetime.now(timezone.utc)
    token, account = (os.environ.get(n, "").strip() for n in ("CLOUDFLARE_API_TOKEN", "CLOUDFLARE_ACCOUNT_ID"))
    found = [heartbeat(*fetch(BEAT), now)] + ([cloudflare(*verify(token, account), now)] if token else [])
    for text, note in found:
        print(note)
        if text:
            send(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
