"""Instagram alone, connected with the Instagram login (no Facebook Page): for the app "Fhemt Poster". Used by autopost.py when the secret
IG_LOGIN_TOKEN exists; without it Instagram goes through the Facebook Page (ap_meta.py).

Official pages, read 27 Dec 2026 (docs/claude/AUTO_POST_DOCS_CHECK.md):
  key:  lives 60 days; graph.instagram.com/refresh_access_token gives one for 60 more days (key at least 24 hours old, not ended)
  post: the direct file upload exists only for the Facebook login. Here Instagram FETCHES the video from an address (video_url).
So the video waits in our private bucket, under a signed link that ends after an hour, and is deleted after the post.

The refreshed key: GitHub does not let a job change its own secrets. It is kept in the private bucket, encrypted with the first key
(IG_LOGIN_TOKEN, a GitHub secret). A new login makes the old copy unreadable, so the new key is used at once.
Meta wants the key in the address for the refresh: that address is never shown, not in an error either (autopost.http).
"""
from __future__ import annotations

import datetime as dt
import json
import os
import subprocess
import time
import urllib.parse

import ap_meta as M
import autopost as A

GRAPH = 'https://graph.instagram.com'
VERSION = 'v27.0'
KEY_FILE, VIDEO_FILE = 'social_state/ig_login.bin', 'social_state/ig_video.mp4'
LINK_SECONDS = 3600
REFRESH_BELOW = 53  # days left: a fresh key (60 days) is refreshed after a week, then every week
WARN_DAYS = 7
AGAIN = 'Run connect_accounts.ps1 and choose 5 (Instagram login)'


def crypt(data: bytes, password: str, back: bool = False) -> bytes | None:
    """AES-256 with openssl (on GitHub's machines and in Git for Windows). None = it could not be done or read."""
    try:
        r = subprocess.run(['openssl', 'enc', '-aes-256-cbc', '-pbkdf2', '-iter', '200000', '-salt', *(['-d'] if back else []), '-pass', 'env:IGP'],
                           input=data, capture_output=True, env={**os.environ, 'IGP': password}, timeout=60)
    except (OSError, subprocess.SubprocessError):
        return None
    return r.stdout if r.returncode == 0 else None


class Key:
    """The key and its end date: the newest copy that belongs to this login."""

    def __init__(self, env, store, graph=GRAPH):
        self.first, self.store, self.graph = (env.get('IG_LOGIN_TOKEN') or '').strip(), store, graph
        self.token, self.ends, self.warned, self.dead, self.loaded = self.first, self.day(env.get('IG_LOGIN_ENDS')), '', False, False

    @staticmethod
    def day(x) -> dt.date | None:
        try:
            return dt.date.fromisoformat((x or '').strip())
        except ValueError:
            return None

    def load(self) -> None:
        if self.loaded:
            return
        raw = self.store.get(KEY_FILE)
        self.loaded = True
        plain = crypt(raw, self.first, back=True) if raw else None
        try:
            d = json.loads(plain.decode('utf-8')) if plain else {}
        except ValueError:  # another login: not ours any more
            d = {}
        if isinstance(d, dict) and d.get('of') == 'fhemt' and d.get('token'):
            self.token, self.ends, self.warned = d['token'], self.day(d.get('ends')), d.get('warned') or ''

    def save(self) -> bool:
        box = crypt(json.dumps({'of': 'fhemt', 'token': self.token, 'ends': self.ends.isoformat() if self.ends else '',
                                'warned': self.warned}).encode(), self.first)
        for _ in range(3 if box else 0):
            try:
                self.store.put(KEY_FILE, box, 'application/octet-stream')
                return True
            except Exception:  # the new key works for this run; the next run asks again
                continue
        return False

    def refresh(self, today: dt.date) -> bool:
        q = urllib.parse.urlencode({'grant_type': 'ig_refresh_token', 'access_token': self.token})
        try:
            code, _, raw = A.http('GET', f'{self.graph}/refresh_access_token?{q}')
        except A.NetError:
            return False
        j = A.as_json(raw)
        err = j.get('error')
        if isinstance(err, dict) and err.get('code') == 190:
            self.dead = True
        token, left = j.get('access_token'), j.get('expires_in')
        if code != 200 or not isinstance(token, str) or not token or not isinstance(left, int) or left <= 0:
            return False
        self.token, self.ends, self.dead = token, today + dt.timedelta(seconds=left), False
        return self.save()

    def keep(self, now: dt.datetime) -> list[str]:
        """Every run, also when posting is switched off: refresh when it is time. Returns what the founder must know."""
        today = now.date()
        self.load()
        if self.ends is None or (self.ends - today).days <= REFRESH_BELOW:
            self.refresh(today)
        left = (self.ends - today).days if self.ends else None
        if self.dead or (left is not None and left < 0):
            return [f'the Instagram key does not work any more. {AGAIN}.']
        if left is None:
            return [f'I could not renew the Instagram key, and I do not know when it ends. {AGAIN}.']
        if left <= WARN_DAYS:
            return [f'the Instagram key ends on {self.ends:%d %B %Y} ({left} days left) and I could not renew it. {AGAIN} before that day.']
        return []

    def once_a_day(self, now: dt.datetime) -> bool:
        """For the runs without the posting memory (everything switched off)."""
        if self.warned == now.date().isoformat():
            return False
        self.warned = now.date().isoformat()
        self.save()
        return True


class InstagramLogin(M.Instagram):
    secrets = ('IG_LOGIN_TOKEN', 'IG_LOGIN_USER_ID')
    key_name, key_label = 'instagram_login', 'Instagram'
    again = AGAIN

    def __init__(self, env, store, graph=GRAPH, sleep=time.sleep):
        super().__init__(env, f'{graph}/{VERSION}', '', sleep)
        self.store, self.key = store, Key(env, store, graph)

    def auth(self, token: str = '') -> str:
        self.key.load()
        return f'Bearer {token or self.key.token}'

    def warnings(self, now) -> list[str]:
        return self.key.keep(now)

    @property
    def user(self) -> str:
        return self.get_env('IG_LOGIN_USER_ID')

    def container(self, data: bytes, text: dict) -> str:
        try:
            self.store.put(VIDEO_FILE, data, 'video/mp4')
            link = self.store.link(VIDEO_FILE, LINK_SECONDS)
        except Exception:
            raise A.No('the video could not be put in our private storage') from None
        return str(self.step('start', 'POST', f'{self.user}/media', media_type='REELS', video_url=link, caption=self.caption(text),
                             share_to_feed='true', is_ai_generated=self.ai).get('id') or '')

    def post(self, data: bytes, text: dict) -> dict:
        try:
            return super().post(data, text)
        finally:
            try:
                self.store.delete(VIDEO_FILE)
            except Exception:  # the next post writes over it, and nobody can open it without a signed link
                pass
