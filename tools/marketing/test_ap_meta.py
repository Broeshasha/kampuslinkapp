"""ap_meta.py (Facebook + Instagram Reels) against a fake Meta on this machine. No real account, key or upload."""
import datetime as dt
import sys
import unittest
import urllib.parse
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import ap_meta as M  # noqa: E402
import autopost as A  # noqa: E402
import r2  # noqa: E402
from fake_api import Fake  # noqa: E402
from test_autopost import VIDEO, Case  # noqa: E402
from test_posting import Bot  # noqa: E402

ENV = {'AUTO_POST_LIVE': 'true', 'AUTO_POST_FACEBOOK': 'true', 'AUTO_POST_INSTAGRAM': 'true', 'AUTO_POST_AI_FACEBOOK': 'yes',
       'AUTO_POST_AI_INSTAGRAM': 'yes', 'AUTO_POST_CAPTIONS': 'fr+ar', 'FB_APP_ID': '77', 'FB_APP_SECRET': 'SECRETAPP', 'FB_PAGE_ID': '100',
       'FB_PAGE_TOKEN': 'SECRETPAGE', 'IG_USER_ID': '200'}


def err(n, code=400):
    return code, {}, {'error': {'message': 'SECRETPAGE', 'code': n}}


class FakeMeta:
    """`say`: {step: [answers]} replaces the good answer of a step, in order. Steps: token, start, upload, finish, status, box,
    box_upload, box_status, publish, limit."""

    def __init__(self, **say):
        self.say = {k: list(v) for k, v in say.items()}
        self.got, self.published, self.sent = {}, {'fb': 0, 'ig': 0}, {}
        self.token = {'is_valid': True, 'expires_at': 0, 'data_access_expires_at': 0}
        self.fake = Fake(self.answer)

    def good(self, step, body, r):
        up = self.fake.url
        if step in ('upload', 'box_upload'):
            assert r['headers']['file_size'] == str(len(VIDEO))
            have = self.got.setdefault(step, b'')
            assert int(r['headers']['offset']) == len(have)
            self.got[step] = have + body
            assert self.got[step] == VIDEO
            return {'success': True}
        if step == 'finish':
            self.published['fb'] += 1
        if step == 'publish':
            self.published['ig'] += 1
        return {
            'token': {'data': self.token}, 'me': {'id': '100'}, 'start': {'video_id': '555', 'upload_url': up + '/video-upload/555'}, 'finish': {'success': True},
            'status': {'status': {'video_status': 'ready', 'uploading_phase': {'bytes_transfered': len(self.got.get('upload', b''))},
                                  'publishing_phase': {'status': 'complete', 'publish_status': 'published' if self.published['fb'] else 'draft'}}},
            'fb_link': {'permalink_url': '/reel/555/'}, 'limit': {'data': [{'quota_usage': 0, 'config': {'quota_total': 100}}]},
            'box': {'id': '666', 'uri': up + '/ig-api-upload/666'},
            'box_bytes': {'video_status': {'uploading_phase': {'bytes_transferred': len(self.got.get('box_upload', b''))}}},
            'box_status': {'status_code': 'PUBLISHED' if self.published['ig'] else 'FINISHED'}, 'publish': {'id': '888'},
            'ig_link': {'permalink': 'https://www.instagram.com/reel/XYZ/'}}[step]

    def answer(self, r):
        path, _, query = r['path'].partition('?')
        assert 'SECRETAPP' not in r['path'] and not (path != '/debug_token' and 'SECRET' in r['path']), 'a key in an address'
        form = dict(urllib.parse.parse_qsl(query if r['method'] == 'GET' else r['body'].decode('utf-8', 'replace') if 'upload' not in path else ''))
        want = 'OAuth 77|SECRETAPP' if path == '/debug_token' else 'OAuth SECRETPAGE'
        assert r['headers']['authorization'] == want
        step = {'/debug_token': 'token', '/me': 'me', '/video-upload/555': 'upload', '/ig-api-upload/666': 'box_upload', '/200/media': 'box',
                '/200/media_publish': 'publish', '/200/content_publishing_limit': 'limit', '/888': 'ig_link'}.get(path)
        if path == '/100/video_reels':
            step = form['upload_phase']
        elif path == '/555':
            step = 'fb_link' if form['fields'] == 'permalink_url' else 'status'
        elif path == '/666':
            step = 'box_bytes' if form['fields'] == 'video_status' else 'box_status'
        self.sent.setdefault(step, []).append(form)
        if self.say.get(step):
            a = self.say[step].pop(0)
            if a == 'half':  # part of the file arrives, then the connection breaks
                self.got[step] = r['body'][:3000]
                return 'cut'
            if a == 'done, answer lost':
                self.good(step, r['body'], r)
                return 'cut'
            return a
        return 200, {}, self.good(step, r['body'], r)


class MetaCase(Case):
    def start(self, only='', **say):
        self.store.files.clear()
        self.meta = FakeMeta(**say)
        self.addCleanup(self.meta.fake.close)
        self.env = {**ENV, **({'AUTO_POST_INSTAGRAM': ''} if only == 'fb' else {'AUTO_POST_FACEBOOK': ''} if only == 'ig' else {})}
        url = self.meta.fake.url
        self.platforms = lambda: [k(self.env, url, url, sleep=lambda s: None) for k in (M.Facebook, M.Instagram)]

    def test_both_get_the_video_once_a_day(self):
        self.start()
        log = self.run_at()
        self.assertEqual((log['posted'], self.meta.published), (2, {'fb': 1, 'ig': 1}))
        self.assertIn('Facebook: FH-A01 is online. https://www.facebook.com/reel/555/', self.said[0])
        self.assertIn('Instagram: FH-A01 is online. https://www.instagram.com/reel/XYZ/', self.said[1])
        self.assertIn('Quota: 1 of 100', self.said[1])
        fin, box = self.meta.sent['finish'][0], self.meta.sent['box'][0]
        self.assertEqual((fin['video_state'], fin['is_ai_generated'], fin['video_id']), ('PUBLISHED', 'true', '555'))
        self.assertEqual((box['media_type'], box['upload_type'], box['is_ai_generated']), ('REELS', 'resumable', 'true'))
        for text in (fin['description'], box['caption']):
            for part in ('TEST FR 1', 'TEST CAPTION FH-A01', A.PLAY, '#'):
                self.assertIn(part, text)
        self.assertEqual(self.run_at('2026-12-28T19:00')['waiting'], 2)
        self.assertEqual(self.meta.published, {'fb': 1, 'ig': 1})

    def test_half_upload_goes_on(self):
        self.start(upload=['half'], box_upload=['half'])
        self.assertEqual(self.run_at()['posted'], 2)
        self.assertEqual(self.meta.published, {'fb': 1, 'ig': 1})

    def test_an_upload_that_never_works_is_a_clear_no(self):
        self.start(upload=['cut'] * 9, box_upload=[(400, {}, {'debug_info': {'retriable': False, 'type': 'ProcessingFailedError'}})])
        log = self.run_at()
        self.assertEqual((log['failed'], self.meta.published), (2, {'fb': 0, 'ig': 0}))
        self.assertIn('ProcessingFailedError', self.said[1])
        self.assertEqual(self.memory('facebook')['FH-A01']['state'], 'no')
        self.meta.say = {}
        self.meta.got = {}
        self.assertEqual(self.run_at('2026-12-28T19:00')['posted'], 2)  # nothing was online: the same day again

    def test_expired_token(self):
        self.start(start=[err(190, 401)], limit=[err(190, 401)], box=[err(190, 401)])
        self.meta.token = {'is_valid': False}
        log = self.run_at()
        self.assertEqual((log['failed'], self.meta.published), (2, {'fb': 0, 'ig': 0}))
        self.assertEqual(sum('the key does not work any more' in t for t in self.said), 1)  # once for both
        self.assertEqual(sum('connection to Meta has ended' in t for t in self.said), 2)
        self.assertEqual(self.memory('facebook')['FH-A01']['tries'], 0)

    def test_rate_limit_block_and_permission(self):
        for n, words in ((4, 'too many requests'), (613, 'too many requests'), (368, 'has blocked'), (200, 'permission is missing')):
            self.start(only='fb', start=[err(n)])
            self.assertEqual(self.run_at()['failed'], 1)
            self.assertIn(words, self.said[0])

    def test_instagram_limit_reached(self):
        self.start(only='ig', limit=[(200, {}, {'data': [{'quota_usage': 100, 'config': {'quota_total': 100}}]})])
        self.run_at()
        self.assertIn('limit of posts', self.said[0])
        self.assertNotIn('box', self.meta.sent)

    def test_the_last_answer_is_lost_but_it_is_online(self):
        self.start(finish=['done, answer lost'], publish=['done, answer lost'])
        self.assertEqual(self.run_at()['posted'], 2)
        self.assertEqual(self.meta.published, {'fb': 1, 'ig': 1})

    def test_unclear_is_never_tried_again(self):
        for lost in ('cut', err(2, 500), err(1)):
            self.start(finish=[lost], publish=[lost])
            self.assertEqual(self.run_at()['unclear'], 2)
            self.assertEqual((len(self.meta.sent['finish']), len(self.meta.sent['publish'])), (1, 1))
            self.assertEqual(self.run_at('2026-12-28T19:00')['waiting'], 2)
            self.run_at('2026-12-29T17:00')
            self.assertNotIn('FH-A01', ' '.join(self.said))

    def test_accepted_but_never_shown_as_online(self):
        self.start(only='fb', status=[(200, {}, {'status': {'video_status': 'processing'}})] * 30)
        self.assertEqual(self.run_at()['unclear'], 1)
        self.assertIn('did not say that it is online', self.said[0])

    def test_processing_fails(self):
        self.start(status=[(200, {}, {'status': {'video_status': 'error'}})], box_status=[(200, {}, {'status_code': 'ERROR'})])
        self.assertEqual((self.run_at()['failed'], self.meta.published['ig']), (2, 0))

    def test_an_upload_address_somewhere_else_never_gets_the_key(self):
        self.start(only='fb', start=[(200, {}, {'video_id': '555', 'upload_url': 'http://127.0.0.1:9/evil'})])
        self.run_at()
        self.assertIn('do not trust', self.said[0])

    def test_the_real_end_date_warns_seven_days_before_once_a_day_for_both(self):
        end = lambda s: int(dt.datetime.fromisoformat(s).replace(tzinfo=dt.timezone.utc).timestamp())  # noqa: E731
        for field, words in (('expires_at', 'the key ends on 04 January 2027 (7 days left)'),
                             ('data_access_expires_at', 'the access to your data ends on 04 January 2027')):
            self.start()
            self.meta.token[field] = end('2027-01-04T12:00')
            self.assertEqual(self.run_at()['posted'], 2)
            self.assertEqual([words in t for t in self.said], [True, False, False])
            self.assertTrue(self.said[0].startswith('Facebook + Instagram: '))
            self.run_at('2026-12-28T19:00')
            self.assertEqual(self.said, [])
        self.start()
        self.meta.token['expires_at'] = end('2027-01-05T12:00')
        self.run_at()
        self.assertEqual(len(self.said), 2)  # 8 days: no warning yet

    def test_a_missing_choice_stops_only_that_platform(self):
        self.start()
        self.env['AUTO_POST_AI_FACEBOOK'] = ''
        log = self.run_at()
        self.assertEqual((log['refused'], log['posted'], self.meta.published), (1, 1, {'fb': 0, 'ig': 1}))
        self.assertIn('AUTO_POST_AI_FACEBOOK', self.said[0])
        self.assertNotIn('MADE_FOR_KIDS', self.said[0])  # Meta has no such question

    def test_key_of_the_system_user_no_app_secret(self):
        self.start()
        self.env.update(FB_APP_ID='', FB_APP_SECRET='')
        self.assertEqual((self.run_at()['posted'], self.meta.published, len(self.said)), (2, {'fb': 1, 'ig': 1}, 2))
        self.assertNotIn('token', self.meta.sent)
        self.start(me=[err(190, 401)] * 2, start=[err(190, 401)], limit=[err(190, 401)], box=[err(190, 401)])
        self.env.update(FB_APP_ID='', FB_APP_SECRET='')
        self.assertEqual((self.run_at()['failed'], self.meta.published), (2, {'fb': 0, 'ig': 0}))
        self.assertEqual(sum('Make a new token for the system user' in t for t in self.said), 1)

    def test_one_post_now_ignores_switches_and_hours_but_not_the_day(self):
        self.start()
        self.env.update(AUTO_POST_LIVE='', AUTO_POST_FACEBOOK='', AUTO_POST_INSTAGRAM='')
        self.assertEqual(self.run_at('2026-12-28T00:20')['off'], 2)
        real = A.AutoPost
        with mock.patch.object(A, 'AutoPost', lambda *a, **k: real(*a, **k, force=True)):
            self.assertEqual(self.run_at('2026-12-28T00:20')['posted'], 2)
            self.assertEqual(self.run_at('2026-12-28T00:40')['waiting'], 2)
            self.assertIn('already had its video today', self.said[0])
        self.assertEqual(self.meta.published, {'fb': 1, 'ig': 1})

    def test_main_posts_only_where_he_asked(self):
        seen = {}

        class Run:
            def __init__(self, *a, **k):
                seen.update(pfs=[p.name for p in a[5]], **k)

            def run(self):
                return {'posted': 2}
        with mock.patch.object(A, 'AutoPost', Run), mock.patch.object(A.D, 'Bot', lambda e: Bot()), mock.patch.object(r2.Bucket, 'ready', True):
            self.assertEqual(A.main(['--only', 'facebook,instagram'], {}), 0)
        self.assertEqual(seen, {'pfs': ['facebook', 'instagram'], 'dry': False, 'force': True})

    def test_dry_run_asks_meta_nothing(self):
        self.start()
        log = self.run_at(dry=True)
        self.assertEqual((log['would post'], self.meta.fake.seen, self.store.puts), (2, [], []))
        self.assertIn('Created with AI: yes', self.said[0])


if __name__ == '__main__':
    unittest.main()
