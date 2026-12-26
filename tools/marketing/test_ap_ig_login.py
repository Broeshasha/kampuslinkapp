"""ap_ig_login.py (Instagram with its own login) against a fake Instagram on this machine. No real account, key or upload."""
import datetime as dt
import json
import sys
import unittest
import urllib.parse
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import ap_ig_login as L  # noqa: E402
import autopost as A  # noqa: E402
import r2  # noqa: E402
from fake_api import Fake  # noqa: E402
from test_ap_meta import err  # noqa: E402
from test_autopost import VIDEO, Case  # noqa: E402
from test_posting import Bot, Store  # noqa: E402

FIRST, NEW, LINK = 'SECRETPAGEfirst', 'SECRETPAGEnew', 'https://acct.example/ig_video.mp4?X-Amz-Signature=SECRETPAGElink'
NOW = dt.datetime.fromisoformat('2026-12-28T17:00')


class Bucket(Store):
    """Remembers what was in it when Instagram asked, and what was deleted."""
    broken = False

    def put(self, key, data, content_type='application/json'):
        if self.broken:
            raise r2.R2Error('R2 write failed')
        super().put(key, data, content_type)

    def link(self, key, seconds):
        assert self.files[key] == VIDEO and seconds == 3600
        return LINK

    def delete(self, key):
        del self.files[key]


class FakeInstagram:
    def __init__(self, store, **say):
        self.store, self.say = store, {k: list(v) for k, v in say.items()}
        self.token, self.published, self.before, self.sent, self.fake = FIRST, 0, 0, {}, Fake(self.answer)

    def answer(self, r):
        path, _, query = r['path'].partition('?')
        form = dict(urllib.parse.parse_qsl(query if r['method'] == 'GET' else r['body'].decode()))
        step = {'/refresh_access_token': 'refresh', '/v27.0/200/media': 'box', '/v27.0/200/media_publish': 'publish', '/v27.0/666': 'status',
                '/v27.0/200/content_publishing_limit': 'limit', '/v27.0/888': 'link'}[path]
        if step == 'refresh':
            assert form == {'grant_type': 'ig_refresh_token', 'access_token': self.token}
        else:
            assert r['headers']['authorization'] == f'Bearer {self.token}' and 'SECRET' not in r['path']
        self.sent.setdefault(step, []).append(form)
        if self.say.get(step):
            a = self.say[step].pop(0)
            if a == 'done, answer lost':
                self.published += 1
                return 'cut'
            return a
        if step == 'refresh':
            self.token = NEW
        if step == 'box':
            self.before = self.published
            assert form['video_url'] == LINK and self.store.files[L.VIDEO_FILE] == VIDEO
        if step == 'publish':
            self.published += 1
        return 200, {}, {'refresh': {'access_token': NEW, 'token_type': 'bearer', 'expires_in': 5184000}, 'box': {'id': '666'}, 'publish': {'id': '888'},
                         'status': {'status_code': 'PUBLISHED' if self.published > self.before else 'FINISHED'},
                         'limit': {'data': [{'quota_usage': 0, 'config': {'quota_total': 100}}]},
                         'link': {'permalink': 'https://www.instagram.com/reel/XYZ/'}}[step]


class IgCase(Case):
    def start(self, ends='2027-02-25', **say):
        self.store = Bucket()
        self.ig = FakeInstagram(self.store, **say)
        self.addCleanup(self.ig.fake.close)
        self.env = {'AUTO_POST_LIVE': 'true', 'AUTO_POST_INSTAGRAM': 'true', 'AUTO_POST_AI_INSTAGRAM': 'yes', 'AUTO_POST_CAPTIONS': 'fr',
                    'IG_LOGIN_TOKEN': FIRST, 'IG_LOGIN_USER_ID': '200', 'IG_LOGIN_ENDS': ends}
        self.platforms = lambda: [L.InstagramLogin(self.env, self.store, self.ig.fake.url, sleep=lambda s: None)]

    def kept(self):
        return json.loads(L.crypt(self.store.files[L.KEY_FILE], FIRST, back=True))

    def test_one_post_and_no_copy_left(self):
        self.start()
        self.assertEqual((self.run_at()['posted'], self.ig.published, len(self.said)), (1, 1, 1))
        self.assertIn('Instagram: FH-A01 is online. https://www.instagram.com/reel/XYZ/', self.said[0])
        box = self.ig.sent['box'][0]
        self.assertEqual((box['media_type'], box['is_ai_generated'], 'upload_type' in box), ('REELS', 'true', False))
        self.assertNotIn(L.VIDEO_FILE, self.store.files)
        self.assertNotIn('refresh', self.ig.sent)  # the key is fresh
        self.assertEqual(self.run_at('2026-12-28T19:00')['waiting'], 1)
        self.assertEqual(self.ig.published, 1)

    def test_the_key_is_renewed_kept_encrypted_and_used_the_next_day(self):
        self.start(ends='2027-02-19')  # 53 days left
        self.assertEqual(self.run_at()['posted'], 1)
        self.assertEqual((len(self.ig.sent['refresh']), self.kept()['token'], self.kept()['ends']), (1, NEW, '2027-02-26'))
        self.assertNotIn(b'SECRET', self.store.files[L.KEY_FILE])
        self.assertEqual(self.run_at('2026-12-29T17:00')['posted'], 1)  # with the new key, no second refresh
        self.assertEqual(len(self.ig.sent['refresh']), 1)
        self.assertEqual(self.run_at('2027-01-05T17:00')['failed'], 0)
        self.assertEqual(len(self.ig.sent['refresh']), 2)  # a week later

    def test_a_new_login_wins_over_the_kept_key(self):
        self.start(ends='2027-02-19')
        self.run_at()
        self.env['IG_LOGIN_TOKEN'] = self.ig.token = 'SECRETPAGEother'
        self.env['IG_LOGIN_ENDS'] = '2027-02-27'
        self.assertEqual(self.run_at('2026-12-29T17:00')['posted'], 1)

    def test_refresh_fails(self):
        for ends, words in (('2027-01-05', None), ('2027-01-04', 'ends on 04 January 2027 (7 days left)'), ('', 'do not know when it ends'),
                            ('2026-12-27', 'does not work any more')):
            for bad in ('cut', err(2, 500), (200, {}, {'odd': 1})):
                self.start(ends=ends, refresh=[bad])
                self.run_at()
                warned = [t for t in self.said if 'key' in t]
                self.assertEqual(len(warned), 1 if words else 0)
                if words:
                    self.assertIn(words, warned[0])
                    self.assertIn('choose 5', warned[0])

    def test_dead_key(self):
        self.start(ends='2027-01-20', refresh=[err(190)], limit=[err(190)], box=[err(190)])
        self.assertEqual((self.run_at()['failed'], self.ig.published), (1, 0))
        self.assertIn('does not work any more', self.said[0])
        self.assertIn('choose 5', self.said[1])
        self.assertEqual(self.memory('instagram')['FH-A01']['tries'], 0)
        self.assertNotIn(L.VIDEO_FILE, self.store.files)

    def test_kept_key_cannot_be_saved(self):
        self.start(ends='2027-01-20')
        k = L.Key(self.env, self.store, self.ig.fake.url)
        self.store.broken = True
        self.assertEqual(k.keep(NOW), [])
        self.assertEqual(k.token, NEW)  # good for this run

    def test_storage_is_down_a_clear_no(self):
        self.start()
        with mock.patch.object(Bucket, 'link', side_effect=r2.R2Error('x')):
            self.assertEqual(self.run_at()['failed'], 1)
        self.assertIn('private storage', self.said[0])
        self.assertEqual((self.memory('instagram')['FH-A01']['state'], self.ig.published), ('no', 0))

    def test_lost_answers(self):
        self.start(publish=['done, answer lost'])
        self.assertEqual((self.run_at()['posted'], self.ig.published), (1, 1))
        self.start(publish=['cut'])
        self.assertEqual(self.run_at()['unclear'], 1)
        self.assertEqual(self.run_at('2026-12-28T19:00')['waiting'], 1)
        self.assertEqual(len(self.ig.sent['publish']), 1)
        self.start(status=[(200, {}, {'status_code': 'ERROR'})])
        self.assertEqual((self.run_at()['failed'], self.ig.published), (1, 0))

    def test_one_post_now_ignores_switches_and_hours_but_not_the_day(self):
        self.start()
        self.env.update(AUTO_POST_LIVE='', AUTO_POST_INSTAGRAM='')
        self.assertEqual(self.run_at('2026-12-28T00:20')['off'], 1)
        real = A.AutoPost
        with mock.patch.object(A, 'AutoPost', lambda *a, **k: real(*a, **k, force=True)):
            self.assertEqual(self.run_at('2026-12-28T00:20')['posted'], 1)
            self.assertEqual(self.run_at('2026-12-28T00:40')['waiting'], 1)
            self.assertIn('already had its video today', self.said[0])
        self.assertEqual(self.ig.published, 1)

    def test_main_one_post_and_only_there(self):
        self.start()
        seen = {}

        class Run:
            def __init__(self, *a, **k):
                seen.update(pfs=[p.name for p in a[5]], **k)

            def run(self):
                return {'posted': 1}
        with mock.patch.object(A, 'AutoPost', Run), mock.patch.object(A.D, 'Bot', lambda e: Bot()), mock.patch.object(r2.Bucket, 'ready', True):
            self.assertEqual(A.main(['--only', 'instagram'], {**self.env, 'AUTO_POST_LIVE': ''}), 0)
        self.assertEqual(seen, {'pfs': ['instagram'], 'dry': False, 'force': True})

    def test_switched_off_the_key_lives_on(self):
        self.start(ends='2027-01-20')
        bot = Bot()
        A.keep_key(self.platforms()[0], bot, NOW)
        self.assertEqual((self.kept()['token'], bot.sent()), (NEW, []))
        self.start(ends='2027-01-02', refresh=['cut'] * 9)
        for when in (NOW, NOW + dt.timedelta(hours=2)):
            A.keep_key(self.platforms()[0], bot, when)
        self.assertEqual(len(bot.sent()), 1)  # once a day
        self.assertNotIn('SECRET', bot.sent()[0]['text'])
        A.keep_key(self.platforms()[0], bot, NOW + dt.timedelta(days=1))
        self.assertEqual(len(bot.sent()), 2)

    def test_the_way_through_the_page_stays_without_this_login(self):
        self.assertEqual([type(p).__name__ for p in A.platforms({})], ['YouTube', 'Facebook', 'Instagram'])
        self.assertEqual([type(p).__name__ for p in A.platforms({'IG_LOGIN_TOKEN': 'x'})], ['YouTube', 'Facebook', 'InstagramLogin'])


class LinkCase(unittest.TestCase):
    def test_the_signed_link_is_the_one_of_amazons_own_example(self):
        b = r2.Bucket('a', 'AKIAIOSFODNN7EXAMPLE', 'wJalrXUtnFEMI/K7MDENG/' + 'bPxRfiCYEXAMPLEKEY', 'examplebucket',
                      now=lambda: dt.datetime(2013, 5, 24, tzinfo=dt.timezone.utc))
        b.host, b.region, b._path = 'examplebucket.s3.amazonaws.com', 'us-east-1', lambda k: '/' + k
        self.assertTrue(b.link('test.txt', 86400).endswith('X-Amz-Signature=aeeed9bbccd4d02ee5c0109b86d86835f995330da4c265957d157751f604d404'))

    def test_limits(self):
        b = r2.Bucket('a', 'k', 's', 'b', prefix='social_state/', read_only=True)
        self.assertRaises(r2.R2Error, b.link, 'other/x', 60)
        self.assertRaises(r2.R2Error, b.delete, 'social_state/x')


if __name__ == '__main__':
    unittest.main()
