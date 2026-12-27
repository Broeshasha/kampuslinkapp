"""Facebook Page Reels and Instagram Reels for autopost.py: Meta Graph API, one lasting Page token for both.

Official pages, read 26 Dec 2026 (none shows a date; examples use v27.0), addresses in docs/claude/AUTO_POST_DOCS_CHECK.md:
  Facebook:  start -> upload to rupload.facebook.com -> finish (PUBLISHED) -> status
  Instagram: container (upload_type=resumable) -> upload -> wait for FINISHED -> media_publish
Nothing is public before "finish" / "media_publish": an error before that is a clear no. A lost answer to that last call is
checked once more; if it stays open, it is "unclear" and never tried again.
The token goes in a header, never in a message or a log. Only Meta's own check of the key (debug_token) wants it in the address.
"""
from __future__ import annotations

import datetime as dt
import time
import urllib.parse

import autopost as A

GRAPH = 'https://graph.facebook.com/v27.0'
UPLOAD = 'https://rupload.facebook.com'
BUSY = {4, 17, 32, 341, 613}
WARN_DAYS = 7


class Lost(Exception):
    """No usable answer: a cut connection, or Meta's own temporary error."""


class Meta:
    max_tags = 30
    key_name, key_label = 'meta', 'Facebook + Instagram'

    def __init__(self, env, graph=GRAPH, upload=UPLOAD, sleep=time.sleep):
        self.env, self.graph, self.rupload, self.sleep = env, graph, upload, sleep

    def get_env(self, name: str) -> str:
        return (self.env.get(name) or '').strip()

    # ------------------------------------------------------------------------------------------------ talking to Meta
    def call(self, method: str, path: str, token: str = '', **fields) -> dict:
        """The answer, or A.No (Meta said no) or Lost (nobody knows)."""
        body = urllib.parse.urlencode(fields)
        head = {'authorization': f'OAuth {token or self.get_env("FB_PAGE_TOKEN")}'}
        url = f'{self.graph}/{path}'
        if method == 'GET':
            url, raw = url + (f'?{body}' if body else ''), None
        else:
            head['content-type'], raw = 'application/x-www-form-urlencoded', body.encode()
        try:
            code, _, raw = A.http(method, url, head, raw)
        except A.NetError:
            raise Lost() from None
        j = A.as_json(raw)
        if code == 200 and 'error' not in j:
            return j
        err = j.get('error') if isinstance(j.get('error'), dict) else {}
        if code >= 500 or err.get('code') in (1, 2) or not err:
            raise Lost()
        raise self.refused(err)

    @staticmethod
    def refused(err: dict) -> A.No:
        n = err.get('code') if isinstance(err.get('code'), int) else 0
        if n == 190:
            return A.No('the connection to Meta has ended. Run connect_accounts.ps1 again and choose Facebook + Instagram', stop=True)
        if n in BUSY:
            return A.No('Meta says: too many requests today', stop=True)
        if n == 368:
            return A.No('Meta has blocked this action for now. Open your Page and read its messages', stop=True)
        if n == 10 or 200 <= n <= 299:
            return A.No(f'Meta says a permission is missing (code {n}). Guide, "Connect Facebook + Instagram"', stop=True)
        return A.No(f'Meta said no (code {n})')

    def step(self, what: str, method: str, path: str, **fields) -> dict:
        """A call before anything is public: tried 3 times, then a clear no."""
        for n in range(3):
            if n:
                self.sleep(5 * n)
            try:
                return self.call(method, path, **fields)
            except Lost:
                continue
        raise A.No(f'Meta did not answer ({what})')

    def send_file(self, url: str, data: bytes, received) -> None:
        """Sends the file, goes on after a cut (received() = bytes that Meta has). Nothing is public here."""
        want, got = urllib.parse.urlsplit(self.rupload), urllib.parse.urlsplit(url)
        if (want.scheme, want.netloc) != (got.scheme, got.netloc):  # the key goes to Meta only
            raise A.No('Meta gave an upload address that I do not trust')
        start = 0
        for n in range(5):
            if n:
                self.sleep(2 ** n)
                try:
                    start = received()
                except (Lost, A.No):
                    continue
                if start >= len(data):
                    return
            try:
                code, _, raw = A.http('POST', url, {'authorization': f'OAuth {self.get_env("FB_PAGE_TOKEN")}', 'offset': str(start),
                                                    'file_size': str(len(data)), 'content-type': 'application/octet-stream'},
                                      data[start:], timeout=300)
            except A.NetError:
                continue
            j = A.as_json(raw)
            if code == 200 and j.get('success') is True:
                return
            if isinstance(j.get('debug_info'), dict) and j['debug_info'].get('retriable') is False:
                raise A.No(f'Meta refused the file ({A.word(j["debug_info"].get("type"))})')
        raise A.No('the upload to Meta was cut again and again')

    # ------------------------------------------------------------------------------------------------ the key
    def works(self) -> list[str]:
        try:
            self.call('GET', 'me', fields='id')
        except A.No:
            return ['the key does not work any more. Make a new token for the system user (guide, part 2b) and connect again.']
        except Lost:
            pass
        return []

    def warnings(self, now) -> list[str]:
        """The real end dates, from Meta itself (debug_token)."""
        if not (self.get_env('FB_APP_ID') and self.get_env('FB_APP_SECRET')):
            return self.works()  # a key made by the system user has no end date
        app = f'{self.get_env("FB_APP_ID")}|{self.get_env("FB_APP_SECRET")}'
        try:
            d = self.call('GET', 'debug_token', token=app, input_token=self.get_env('FB_PAGE_TOKEN')).get('data')
        except Lost:
            return []
        except A.No:
            return ['I cannot read when the key ends: Meta refused the App ID or the App secret. Connect again (guide).']
        d = d if isinstance(d, dict) else {}
        if d.get('is_valid') is False:
            return ['the key does not work any more. Run connect_accounts.ps1 again and choose Facebook + Instagram.']
        out = []
        for field, what in (('expires_at', 'the key ends'), ('data_access_expires_at', 'the access to your data ends')):
            t = d.get(field)
            if not isinstance(t, int) or t <= 0:  # no end date
                continue
            end = dt.datetime.fromtimestamp(t, dt.timezone.utc).astimezone(now.tzinfo)
            days = (end.date() - now.date()).days
            if days <= WARN_DAYS:
                out.append(f'{what} on {end:%d %B %Y} ({max(days, 0)} days left). Run connect_accounts.ps1 again before that and choose '
                           'Facebook + Instagram.')
        return out

    @property
    def ai(self) -> str:
        return 'true' if A.yes_no(self.env, self.yes_no_settings[0]) else 'false'

    def preview(self, text: dict, env) -> str:
        say = {True: 'yes', False: 'no', None: 'NOT CHOSEN YET'}[A.yes_no(env, self.yes_no_settings[0])]
        return f'{self.caption(text)}\n\nCreated with AI: {say}. Public: yes.'


class Facebook(Meta):
    name, label, switch = 'facebook', 'Facebook', 'AUTO_POST_FACEBOOK'
    yes_no_settings = ('AUTO_POST_AI_FACEBOOK',)
    secrets = ('FB_PAGE_ID', 'FB_PAGE_TOKEN')
    look = 'your Page > Reels'

    @staticmethod
    def caption(text: dict) -> str:
        return text['text'][:5000]

    def status(self, video: str) -> dict:
        s = self.call('GET', video, fields='status').get('status')
        return s if isinstance(s, dict) else {}

    def post(self, data: bytes, text: dict) -> dict:
        page = self.get_env('FB_PAGE_ID')
        j = self.step('start', 'POST', f'{page}/video_reels', upload_phase='start')
        video = str(j.get('video_id') or '')
        if not video.isdigit():
            raise A.No('Facebook gave no number for the video')

        def received():
            return int((self.status(video).get('uploading_phase') or {}).get('bytes_transfered') or 0)
        self.send_file(str(j.get('upload_url') or ''), data, received)
        sure = True
        try:
            self.call('POST', f'{page}/video_reels', upload_phase='finish', video_id=video, video_state='PUBLISHED',
                      title=text['title'][:200], description=self.caption(text), is_ai_generated=self.ai)
        except Lost:
            sure = False
        return self.wait(video, sure)

    def wait(self, video: str, sure: bool) -> dict:
        for n in range(20):  # about 10 minutes
            self.sleep(10 if n < 3 else 30)
            try:
                s = self.status(video)
            except (Lost, A.No):  # an error on a question says nothing about the video
                continue
            phases = [s.get(p) or {} for p in ('processing_phase', 'publishing_phase')]
            if phases[1].get('publish_status') == 'published':
                return {'id': video, 'public': True, 'link': self.link(video)}
            if s.get('video_status') in ('error', 'expired', 'upload_failed') or any(p.get('status') == 'error' for p in phases):
                raise A.No('Facebook could not process the video')
        raise A.Unclear('Facebook took the video but did not say that it is online' if sure else 'Facebook did not answer the last step')

    def link(self, video: str) -> str:
        try:
            p = str(self.call('GET', video, fields='permalink_url').get('permalink_url') or '')
        except (Lost, A.No):
            p = ''
        return p if p.startswith('https://www.facebook.com/') else 'https://www.facebook.com' + p if p.startswith('/') else \
            f'https://www.facebook.com/{self.get_env("FB_PAGE_ID")}'


class Instagram(Meta):
    name, label, switch = 'instagram', 'Instagram', 'AUTO_POST_INSTAGRAM'
    yes_no_settings = ('AUTO_POST_AI_INSTAGRAM',)
    secrets = ('FB_PAGE_TOKEN', 'IG_USER_ID')
    look = 'your Instagram profile > Reels'

    @staticmethod
    def caption(text: dict) -> str:
        return text['text'][:2200]  # Instagram's limit

    def quota(self) -> str:
        """Meta counts the posts of the last 24 hours itself."""
        try:
            d = (self.call('GET', f'{self.get_env("IG_USER_ID")}/content_publishing_limit', fields='quota_usage,config').get('data') or [{}])[0]
            used, most = int(d['quota_usage']), int(d['config']['quota_total'])
        except (Lost, A.No, KeyError, IndexError, TypeError, ValueError):
            return ''  # only a number to show: never a reason to stop
        if used >= most:
            raise A.No('Instagram\'s limit of posts for 24 hours is reached', stop=True)
        return f'Quota: {used + 1} of {most} posts in 24 hours.'

    def state(self, box: str) -> str:
        return str(self.call('GET', box, fields='status_code').get('status_code') or '')

    def post(self, data: bytes, text: dict) -> dict:
        user, note = self.get_env('IG_USER_ID'), self.quota()
        j = self.step('start', 'POST', f'{user}/media', media_type='REELS', upload_type='resumable', caption=self.caption(text),
                      share_to_feed='true', is_ai_generated=self.ai)
        box = str(j.get('id') or '')
        if not box.isdigit():
            raise A.No('Instagram gave no number for the video')

        def received():
            v = self.call('GET', box, fields='video_status').get('video_status') or {}
            return int((v.get('uploading_phase') or {}).get('bytes_transferred') or 0)
        self.send_file(str(j.get('uri') or ''), data, received)
        for _ in range(10):  # Meta asks for one question a minute
            self.sleep(60)
            try:
                s = self.state(box)
            except Lost:
                continue
            if s == 'FINISHED':
                break
            if s in ('ERROR', 'EXPIRED'):
                raise A.No('Instagram could not process the video')
        else:
            raise A.No('Instagram needed too long to process the video')
        try:
            r = self.call('POST', f'{user}/media_publish', creation_id=box)
        except Lost:
            return self.published(box, note)
        media = str(r.get('id') or '')
        if not media.isdigit():
            return self.published(box, note)
        if r.get('config_issue') == 'CAPTION_NOT_ATTACHED':
            note = 'The caption is missing: add it in Instagram. ' + note
        return {'id': media, 'public': True, 'link': self.link(media), 'note': note}

    def published(self, box: str, note: str) -> dict:
        """The answer to "publish" was lost: ask what happened, never publish a second time."""
        for _ in range(4):
            self.sleep(30)
            try:
                if self.state(box) == 'PUBLISHED':
                    return {'id': box, 'public': True, 'link': 'https://www.instagram.com', 'note': note}
            except (Lost, A.No):
                continue
        raise A.Unclear('Instagram did not answer the last step')

    def link(self, media: str) -> str:
        try:
            p = str(self.call('GET', media, fields='permalink').get('permalink') or '')
        except (Lost, A.No):
            p = ''
        return p if p.startswith('https://www.instagram.com/') else 'https://www.instagram.com'
