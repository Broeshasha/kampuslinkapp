"""YouTube Shorts for autopost.py: videos.insert with a resumable upload.

Official pages, read 26 Dec 2026 (all dates and addresses: docs/claude/AUTO_POST_DOCS_CHECK.md):
  https://developers.google.com/youtube/v3/guides/using_resumable_upload_protocol   (page of 3 Dec 2026)
  https://developers.google.com/youtube/v3/docs/videos , /docs/errors , /determine_quota_cost
  https://developers.google.com/identity/protocols/oauth2/native-app
Upright and up to 3 minutes = YouTube makes it a Short by itself. Scope: youtube.upload only (it cannot read or delete).
"""
from __future__ import annotations

import json
import time
import urllib.parse

import autopost as A

TOKEN_URL = 'https://oauth2.googleapis.com/token'
UPLOAD_URL = 'https://www.googleapis.com/upload/youtube/v3/videos'
AGAIN = (500, 502, 503, 504)
EDUCATION = '27'
REASONS = {  # Google's word -> (plain words, wait until tomorrow)
    'uploadLimitExceeded': ('the channel reached YouTube\'s own upload limit for today', True),
    'quotaExceeded': ('the Google project used all its uploads for today', True),
    'rateLimitExceeded': ('YouTube says: too many requests', True),
    'youtubeSignupRequired': ('this Google account has no YouTube channel yet. Create it, then connect again', True),
    'forbidden': ('YouTube refuses uploads on this channel right now. Open YouTube Studio and read its messages', True),
}


class YouTube:
    name, label, switch = 'youtube', 'YouTube', 'AUTO_POST_YOUTUBE'
    yes_no_settings = ('AUTO_POST_MADE_FOR_KIDS', 'AUTO_POST_AI_YOUTUBE')
    secrets = ('YT_CLIENT_ID', 'YT_CLIENT_SECRET', 'YT_REFRESH_TOKEN')
    look = 'https://studio.youtube.com (Content)'
    max_tags = 15
    key_name, key_label = 'youtube', 'YouTube'

    def __init__(self, env, token_url=TOKEN_URL, upload_url=UPLOAD_URL, sleep=time.sleep):
        self.env, self.token_url, self.upload_url, self.sleep = env, token_url, upload_url, sleep

    def warnings(self, now) -> list[str]:
        return []  # Google gives no end date for this key; a dead key is reported when it is used

    def snippet(self, text: dict) -> dict:
        clean = lambda s: s.replace('<', '').replace('>', '')  # noqa: E731  (YouTube refuses these two signs)
        title = clean(text['title'])
        return {'title': title if len(title) <= 100 else title[:99].rstrip() + '…', 'description': clean(text['text'])[:4900],
                'categoryId': EDUCATION}

    def preview(self, text: dict, env) -> str:
        s = self.snippet(text)
        say = {True: 'yes', False: 'no', None: 'NOT CHOSEN YET'}
        return (f'Title: {s["title"]}\n\n{s["description"]}\n\nMade for kids: {say[A.yes_no(env, "AUTO_POST_MADE_FOR_KIDS")]}. '
                f'Realistic AI content: {say[A.yes_no(env, "AUTO_POST_AI_YOUTUBE")]}. Public: yes.')

    def access(self) -> str:
        body = urllib.parse.urlencode({'client_id': self.env['YT_CLIENT_ID'].strip(), 'client_secret': self.env['YT_CLIENT_SECRET'].strip(),
                                       'refresh_token': self.env['YT_REFRESH_TOKEN'].strip(), 'grant_type': 'refresh_token'}).encode()
        try:
            code, _, raw = A.http('POST', self.token_url, {'content-type': 'application/x-www-form-urlencoded'}, body)
        except A.NetError:
            raise A.No('Google did not answer') from None
        j = A.as_json(raw)
        if code == 200 and j.get('access_token'):
            return j['access_token']
        if j.get('error') == 'invalid_grant':
            raise A.No('the YouTube connection has ended. Run connect_accounts.ps1 again and choose YouTube', stop=True)
        raise A.No(f'Google refused the connection ({A.word(j.get("error"))}, HTTP {code})', stop=True)

    @staticmethod
    def refused(code: int, raw: bytes) -> A.No:
        err = A.as_json(raw).get('error')
        first = ((err.get('errors') or [{}])[0] if isinstance(err, dict) else {}) or {}
        why, stop = REASONS.get(first.get('reason'), (f'YouTube said no ({A.word(first.get("reason"))}, HTTP {code})', False))
        return A.No(why, stop)

    def post(self, data: bytes, text: dict) -> dict:
        auth = {'authorization': f'Bearer {self.access()}'}
        meta = {'snippet': self.snippet(text), 'status': {
            'privacyStatus': 'public', 'selfDeclaredMadeForKids': A.yes_no(self.env, 'AUTO_POST_MADE_FOR_KIDS'),
            'containsSyntheticMedia': A.yes_no(self.env, 'AUTO_POST_AI_YOUTUBE')}}
        # 1. open the upload. Nothing exists on YouTube before the whole file is there.
        try:
            code, head, raw = A.http('POST', self.upload_url + '?uploadType=resumable&part=snippet,status', {
                **auth, 'content-type': 'application/json; charset=UTF-8', 'x-upload-content-length': str(len(data)),
                'x-upload-content-type': 'video/mp4'}, json.dumps(meta).encode())
        except A.NetError:
            raise A.No('YouTube did not answer') from None
        if code != 200:
            raise self.refused(code, raw)
        url = head.get('Location') or ''
        want, got = urllib.parse.urlsplit(self.upload_url), urllib.parse.urlsplit(url)
        if (want.scheme, want.netloc) != (got.scheme, got.netloc):  # the key goes to Google only
            raise A.No('YouTube gave an upload address that I do not trust')
        return self.result(*self.upload(url, auth, data))

    def upload(self, url: str, auth: dict, data: bytes) -> tuple[int, bytes]:
        """Sends the file; after a cut, asks YouTube how much it has and goes on. Returns the final answer."""
        size, start, unsure = len(data), 0, False
        for n in range(6):
            if n:
                self.sleep(2 ** n)
                try:
                    code, head, raw = A.http('PUT', url, {**auth, 'content-range': f'bytes */{size}'}, b'')
                except A.NetError:
                    continue
                if code in AGAIN:
                    continue
                if code != 308:
                    return self.final(code, raw, unsure)
                got = (head.get('Range') or '').rpartition('-')[2]
                start = int(got) + 1 if got.isdigit() else 0
                if start >= size:  # it has everything and is still working on it: only ask again
                    continue
            head = {**auth, 'content-type': 'video/mp4'}
            if start:
                head['content-range'] = f'bytes {start}-{size - 1}/{size}'
            try:
                code, head, raw = A.http('PUT', url, head, data[start:], timeout=300)
            except A.NetError:
                unsure = True  # it may have the whole file
                continue
            if code not in AGAIN and code != 308:
                return self.final(code, raw, False)
            unsure = True
        raise A.Unclear('the upload was cut and YouTube did not say how it ended')

    def final(self, code: int, raw: bytes, unsure: bool) -> tuple[int, bytes]:
        if code in (200, 201):
            return code, raw
        if unsure:  # a refused question says nothing about the file
            raise A.Unclear(f'the upload was cut, then YouTube answered HTTP {code}')
        raise self.refused(code, raw)

    @staticmethod
    def result(code: int, raw: bytes) -> dict:
        j = A.as_json(raw)
        vid = str(j.get('id') or '')
        if not vid:
            raise A.Unclear('YouTube accepted the file but gave no address')
        safe = ''.join(c for c in vid if c.isalnum() or c in '-_')[:20]
        channel = str((j.get('snippet') or {}).get('channelTitle') or '')[:60]
        if (j.get('status') or {}).get('privacyStatus') == 'public':
            return {'id': safe, 'public': True, 'link': f'https://www.youtube.com/shorts/{safe}',
                    'note': (f'Channel: {channel}. ' if channel else '') + 'Quota: 1 of the 100 uploads a day.'}
        return {'id': safe, 'public': False, 'link': f'https://studio.youtube.com/video/{safe}/edit',
                'note': 'YouTube kept it private. I leave it like that. To publish it: open the link, Visibility, Public.'}
