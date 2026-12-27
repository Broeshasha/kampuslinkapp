"""autopost.py + ap_youtube.py against fake servers on this machine. No real account, no real key, no real upload."""
import datetime as dt
import json
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import ap_youtube as Y  # noqa: E402
import autopost as A  # noqa: E402
import posting as P  # noqa: E402
import video_sound as S  # noqa: E402
from fake_api import Fake  # noqa: E402
from test_posting import CFG, Bot, Store, vid  # noqa: E402

CFG = {**CFG, 'drafts': {**CFG['drafts'], 'fr': {'T-B1': 'TEST FR B', **{f'FH-A0{n}': f'TEST FR {n} <x>' for n in range(1, 10) if n != 5}}},
       'auto_post': {**CFG['auto_post'], 'never': ['FH-A02']}}
CFG['auto_post'] = {**CFG['auto_post'], 'ready': 0}  # the queue has its own tests (class Queue)
YT_ON = {'AUTO_POST_LIVE': 'true', 'AUTO_POST_YOUTUBE': 'true', 'AUTO_POST_MADE_FOR_KIDS': 'no', 'AUTO_POST_AI_YOUTUBE': 'no',
         'AUTO_POST_CAPTIONS': 'fr', 'YT_CLIENT_ID': 'cid', 'YT_CLIENT_SECRET': 'SECRETCLIENT', 'YT_REFRESH_TOKEN': 'SECRETREFRESH'}
SECRETS = ('SECRETCLIENT', 'SECRETREFRESH', 'SECRETACCESS', 'SECRETPAGE', 'SECRETAPP')
VIDEO = bytes(range(256)) * 40


def manifest():
    return {'videos': [vid('T-B1', 'toon', 'svt', note_ids=['n']), vid('FH-A02', 'comedy'), vid('FH-A03', 'comedy'), vid('FH-A01', 'comedy'),
                       vid('FH-A04', 'comedy'), vid('FH-A05', 'comedy', posted='2026-12-20')]}


class Case(unittest.TestCase):
    def setUp(self):
        self.store = Store()
        self.said = []
        self.env = {}
        self.platforms = lambda: []

    def run_at(self, when='2026-12-28T17:00', dry=False, state=None, man=None, sound=None):
        man = man or manifest()
        if state is not None:
            self.store.files[CFG['state_key']] = json.dumps({**P.new_state(), **state}).encode()
        masters = Store({'social/manifest.json': json.dumps(man).encode(), **{v['file']: VIDEO for v in man['videos']}})
        bot = Bot()
        a = A.AutoPost(CFG, self.env, bot, masters, self.store, self.platforms(), dry=dry, sound=sound or (lambda d, i: d),
                       sound_ok=lambda: None, now=lambda: dt.datetime.fromisoformat(when).replace(tzinfo=P.ALGIERS))
        log = a.run()
        self.said = [b['text'] for b in bot.sent()]
        for text in self.said + [A.public_line(log)]:
            for s in SECRETS:
                self.assertNotIn(s, text)
        self.assertNotRegex(A.public_line(log), r'FH-|T-B|http')
        self.assertEqual(masters.puts, [])
        self.assertNotIn(CFG['state_key'], self.store.puts)  # the drafts' memory is only read
        return log

    def memory(self, name):
        return json.loads(self.store.files['social_state/auto_post.json'])['platforms'][name]['videos']


class FakeYouTube:
    """The documented resumable upload. `final`: answers for the file PUT, in order (then a good public one)."""

    def __init__(self, final=(), init=None, token=None, ask=(), privacy='public'):
        self.final, self.init, self.token, self.ask, self.privacy = list(final), init, token, list(ask), privacy
        self.have, self.created, self.meta = b'', 0, None
        self.fake = Fake(self.answer)

    def video(self):
        self.created += 1
        return 200, {}, {'id': 'abc_DEF-123', 'snippet': {'channelTitle': 'TEST CHANNEL'}, 'status': {'privacyStatus': self.privacy}}

    def answer(self, r):
        if r['path'] == '/token':
            return self.token or (200, {}, {'access_token': 'SECRETACCESS', 'expires_in': 3600})
        assert r['headers']['authorization'] == 'Bearer SECRETACCESS'
        if r['path'].startswith('/upload?'):
            self.meta, self.have = json.loads(r['body']), b''
            return self.init or (200, {'Location': self.fake.url + '/session/1'}, b'')
        rng = r['headers'].get('content-range', '')
        if rng.startswith('bytes */'):
            return self.ask.pop(0) if self.ask else (308, {'Range': f'bytes=0-{len(self.have) - 1}'} if self.have else {}, b'')
        if self.final:
            a = self.final.pop(0)
            if isinstance(a, tuple) and a[0] == 'half':
                self.have = r['body'][:5000]
                return a[1]
            return a
        self.have += r['body']
        assert self.have == VIDEO, 'the file must arrive whole and in order'
        return self.video()


class Queue(Case):
    """The next 10 videos are always ready, and fewer than 10 is said."""
    N = 14

    def setUp(self):
        super().setUp()
        old, drafts = CFG['auto_post'], CFG['drafts']
        CFG['auto_post'] = {**old, 'ready': 10, 'never': []}
        CFG['drafts'] = {**drafts, 'fr': {f'FH-A{n:02d}': f'FR {n}' for n in range(1, 15)}}
        self.addCleanup(lambda: CFG.update(auto_post=old, drafts=drafts))
        test = self

        class Shop:
            name, label, switch, look, max_tags = 'instagram', 'Instagram', 'AUTO_POST_INSTAGRAM', 'x', 30
            yes_no_settings, secrets, key_name, key_label = ('AUTO_POST_AI_INSTAGRAM',), (), 'meta', 'Instagram'
            got = []

            def warnings(self, now):
                return []

            def preview(self, text, env):
                return text['text']

            def post(self, data, text):
                test.assertTrue(data.endswith(b'+music'))
                self.got.append(text['text'])
                return {'id': '1', 'public': True, 'link': 'https://insta.test/1'}
        self.shop, self.made = Shop(), []
        self.shop.got = []
        self.platforms = lambda: [self.shop]
        self.env = {'AUTO_POST_LIVE': 'true', 'AUTO_POST_INSTAGRAM': 'true', 'AUTO_POST_AI_INSTAGRAM': 'yes', 'AUTO_POST_CAPTIONS': 'fr+ar'}

    def day(self, d, n=None, sound=None, **k):
        ids = [f'FH-A{k:02d}' for k in range(1, (n or self.N) + 1)]
        man = {'videos': [{**vid(i, 'comedy'), 'size_bytes': 5} for i in ids]}

        def mix(data, i):
            self.made.append(i)
            return data + b'+music'
        return self.run_at(f'2026-12-{d}T17:00', man=man, sound=sound or mix, **k)

    def files(self):
        return sorted(k for k in self.store.files if k.startswith('social_state/ready/'))

    def test_ten_ready_every_day_and_each_is_made_once(self):
        log = self.day(28)
        self.assertEqual((log['posted'], log['ready'], len(self.files())), (1, 10, 10))
        self.assertEqual(len(self.said), 1)
        self.assertEqual(len(self.made), 11)
        log = self.day(29)
        self.assertEqual((log['posted'], log['ready'], len(self.made)), (1, 10, 12))  # one new file only

    def test_the_kept_file_goes_out_when_the_sound_tool_is_gone(self):
        self.day(28)

        def broken(data, i):
            raise A.S.NoTool('x')
        log = self.day(29, sound=broken)
        self.assertEqual(log['posted'], 1)
        self.assertEqual(len(self.shop.got), 2)
        self.assertIn('could not be made ready', self.said[-1])

    def test_a_damaged_kept_file_is_made_again(self):
        self.day(28)
        for k in self.files():
            self.store.files[k] = b'cut'
        self.assertEqual(self.day(29)['posted'], 1)
        self.assertEqual(len(self.shop.got), 2)

    def test_fewer_than_ten(self):
        log = self.day(28, n=9)
        self.assertEqual(log['ready'], 8)
        self.assertIn('only 8 videos left, the rule is 10', self.said[1])
        self.day(29, n=9)
        self.assertEqual(len(self.said), 1)               # every 3 days ...
        self.day(31, n=9)
        self.assertIn('only 6 videos left', self.said[1])
        self.day(30, n=4)

    def test_dry_run_shows_the_queue_and_saves_nothing(self):
        self.day(28, dry=True)
        self.assertIn('the next 10 videos are ready (sound checked, captions fr+ar, AI label on)', self.said[-1])
        self.assertEqual(self.store.puts, [])


class WithYouTube(Case):
    def start(self, **k):
        self.yt = FakeYouTube(**k)
        self.addCleanup(self.yt.fake.close)
        self.env = dict(YT_ON)
        self.platforms = lambda: [Y.YouTube(self.env, self.yt.fake.url + '/token', self.yt.fake.url + '/upload', sleep=lambda s: None)]


class YouTubeCase(WithYouTube):
    def test_success_and_a_second_run_the_same_day(self):
        self.start()
        log = self.run_at()
        self.assertEqual((log['posted'], self.yt.created, len(self.said)), (1, 1, 1))
        self.assertIn('FH-A01 is online. https://www.youtube.com/shorts/abc_DEF-123', self.said[0])
        self.assertIn('TEST CHANNEL', self.said[0])
        self.assertEqual(self.memory('youtube')['FH-A01']['state'], 'done')
        sn, st = self.yt.meta['snippet'], self.yt.meta['status']
        self.assertEqual(st, {'privacyStatus': 'public', 'selfDeclaredMadeForKids': False, 'containsSyntheticMedia': False})
        self.assertEqual(sn['title'], 'TEST FR 1 x')  # < and > are refused by YouTube
        self.assertIn(A.PLAY, sn['description'])
        self.assertNotIn('TEST CAPTION', sn['description'])  # French only was chosen
        log = self.run_at('2026-12-28T18:00')
        self.assertEqual((log['waiting'], self.yt.created, self.said), (1, 1, []))
        self.run_at('2026-12-29T17:00')  # the next day: the next video, FH-A02 is on the never list
        self.assertEqual(set(self.memory('youtube')), {'FH-A01', 'FH-A03'})

    def test_never_the_same_video_twice_and_it_says_when_none_is_left(self):
        self.start()
        for d in range(28, 32):
            self.run_at(f'2026-12-{d}T17:00')
        self.assertEqual((self.yt.created, set(self.memory('youtube'))), (3, {'FH-A01', 'FH-A03', 'FH-A04'}))
        self.assertIn('no video left', self.said[0])
        self.run_at('2027-01-01T17:00')
        self.assertEqual(self.said, [])
        self.run_at('2027-01-02T17:00', state={'science_ok': {'T-B1': 'x'}})
        self.assertIn('T-B1', self.said[0])

    def test_private_result(self):
        self.start(privacy='private')
        log = self.run_at()
        self.assertEqual((log['private'], log['posted']), (1, 0))
        self.assertIn('https://studio.youtube.com/video/abc_DEF-123/edit', self.said[0])
        self.assertIn('not public', self.said[0])
        self.run_at('2026-12-28T19:00')
        self.assertEqual(self.yt.created, 1)

    def test_expired_token(self):
        self.start(token=(400, {}, {'error': 'invalid_grant', 'error_description': 'SECRETREFRESH'}))
        log = self.run_at()
        self.assertEqual((log['failed'], self.yt.created), (1, 0))
        self.assertIn('connection has ended', self.said[0])
        self.assertEqual((self.memory('youtube')['FH-A01']['state'], self.memory('youtube')['FH-A01']['tries']), ('no', 0))
        self.yt.token = None  # connected again
        self.assertEqual(self.run_at('2026-12-29T17:00')['posted'], 1)

    def test_rate_limit_and_quota(self):
        for reason, words in (('quotaExceeded', 'all its uploads'), ('uploadLimitExceeded', 'own upload limit'), ('rateLimitExceeded', 'too many')):
            self.store = Store()
            self.start(init=(403, {}, {'error': {'errors': [{'reason': reason, 'message': 'SECRETACCESS'}]}}))
            self.run_at()
            self.assertIn(words, self.said[0])
            self.assertIn('Nothing is online', self.said[0])

    def test_half_upload_goes_on_where_it_stopped(self):
        for cut in ('cut', (503, {}, b'')):
            self.store = Store()
            self.start(final=[('half', cut)])
            self.assertEqual(self.run_at()['posted'], 1)
            self.assertEqual(self.yt.created, 1)
            puts = [r['headers'].get('content-range') for r in self.yt.fake.seen if r['method'] == 'PUT']
            self.assertEqual(puts, [None, f'bytes */{len(VIDEO)}', f'bytes 5000-{len(VIDEO) - 1}/{len(VIDEO)}'])

    def test_the_answer_got_lost_but_youtube_has_it(self):
        self.start(final=['cut'])
        self.yt.ask = [self.yt.video()]
        self.assertEqual(self.run_at()['posted'], 1)
        self.assertEqual(self.yt.created, 1)

    def test_unclear_result_is_never_tried_again(self):
        for ask in (['cut'] * 6, [(404, {}, b'')], [(401, {}, b'')], [(500, {}, b'')] * 6):
            self.store = Store()
            self.start(final=['cut'], ask=ask)
            self.assertEqual(self.run_at()['unclear'], 1)
            self.assertIn('may or may not be online', self.said[0])
            self.assertEqual(self.memory('youtube')['FH-A01']['state'], 'unclear')
            self.assertEqual(self.run_at('2026-12-28T19:00')['waiting'], 1)  # it counts as today's post
            self.run_at('2026-12-29T17:00')
            self.assertIn('FH-A03 is online', self.said[0])

    def test_a_video_youtube_refuses_is_tried_three_times(self):
        self.start(init=(400, {}, {'error': {'errors': [{'reason': 'invalidTitle'}]}}))
        for h in (15, 16, 17):
            self.run_at(f'2026-12-28T{h}:00')
        self.assertIn('leave this video out', self.said[0])
        self.yt.init = None
        self.run_at('2026-12-28T18:00')
        self.assertIn('FH-A03 is online', self.said[0])

    def test_an_upload_address_somewhere_else_never_gets_the_key(self):
        self.start(init=(200, {'Location': 'http://127.0.0.1:9/evil'}, b''))
        self.run_at()
        self.assertIn('do not trust', self.said[0])

    def test_a_crash_between_the_two_memories_never_posts_twice(self):
        self.start()
        real, n = self.store.put, []

        def put(key, data, *a):
            n.append(1)
            if len(n) >= 2:
                raise RuntimeError('storage is gone')  # the video is online, the second memory is lost
            real(key, data)
        self.store.put = put
        with self.assertRaises(RuntimeError):
            self.run_at()
        self.store.put = real
        self.assertEqual(self.memory('youtube')['FH-A01']['state'], 'trying')
        log = self.run_at('2026-12-28T19:00')
        self.assertEqual((log['unclear'], log['posted'], self.yt.created), (1, 0, 1))
        self.assertIn('the last run was cut', self.said[0])

    def test_no_memory_no_upload(self):
        self.start()

        def put(*a):
            raise RuntimeError('storage is gone')
        self.store.put = put
        with self.assertRaises(RuntimeError):
            self.run_at()
        self.assertEqual(self.yt.fake.seen, [])

    def test_the_first_memory_fails_once(self):
        self.start()
        real, n = self.store.put, []

        def put(key, data, *a):
            n.append(1)
            if len(n) == 1:
                raise RuntimeError('storage is gone')
            real(key, data)
        self.store.put = put
        self.assertEqual(self.run_at()['failed'], 1)
        self.assertEqual((self.yt.fake.seen, self.memory('youtube')), ([], {}))  # nothing happened: free for the next run
        self.assertEqual(self.run_at('2026-12-28T19:00')['posted'], 1)


class Common(WithYouTube):
    def test_off_by_default(self):
        self.start()
        for off in ('AUTO_POST_LIVE', 'AUTO_POST_YOUTUBE'):
            self.env = {**YT_ON, off: ''}
            self.assertEqual(self.run_at()['off'], 1)
        self.assertEqual((self.yt.fake.seen, self.said), ([], []))
        self.assertEqual(A.main([], env={}), 0)

    def test_a_missing_choice_refuses_and_names_it_once_a_day(self):
        for name in ('AUTO_POST_MADE_FOR_KIDS', 'AUTO_POST_AI_YOUTUBE', 'AUTO_POST_CAPTIONS'):
            for wrong in ('', 'maybe'):
                self.store = Store()
                self.start()
                self.env[name] = wrong
                self.assertEqual(self.run_at()['refused'], 1)
                self.assertIn(name, self.said[0])
                self.assertEqual(self.yt.fake.seen, [])
                self.run_at('2026-12-28T19:00')
                self.assertEqual(self.said, [])

    def test_missing_keys(self):
        self.start()
        self.env['YT_REFRESH_TOKEN'] = ''
        self.run_at()
        self.assertIn('not connected yet (missing: YT_REFRESH_TOKEN)', self.said[0])

    def test_dry_run_shows_everything_and_changes_nothing(self):
        self.start()
        self.env = {'AUTO_POST_CAPTIONS': 'fr+ar'}
        log = self.run_at('2026-12-28T03:00', dry=True)
        self.assertEqual((log['would post'], self.yt.fake.seen, self.store.puts), (1, [], []))
        for part in ('DRY RUN', 'FH-A01', 'TEST FR 1', 'TEST CAPTION FH-A01', 'Made for kids: NOT CHOSEN YET'):
            self.assertIn(part, self.said[-1])

    def test_which_videos(self):
        old = {'offers': {'2026-12-24': {'1300': ['FH-A01'], '1830': ['FH-A03'], '2100': ['FH-A04']}}}

        def get(state, ids=()):
            state, p = {**P.new_state(), **state}, {'seen': None, 'by_hand': [], 'videos': {}}
            A.switched_on(p, state, '2026-12-28')
            return [v['id'] for v in A.choose(manifest(), state, CFG, p, ids)]
        self.assertEqual(get({}), ['FH-A01', 'FH-A03', 'FH-A04'])  # no science, not the never list
        self.assertEqual(get(old), [])  # he got them before and did not answer: they may be online already
        self.assertEqual(get({**old, 'skipped': {'FH-A03': '2026-12-24'}}), ['FH-A03'])  # skipped = not online
        self.assertEqual(get(old, {'FH-A04'}), ['FH-A04'])  # he said it was never posted
        self.assertEqual(get({'posted': {'FH-A01': '2026-12-25T13:00+01:00'}}), ['FH-A03', 'FH-A04'])
        self.assertEqual(get({'posted': {'FH-A01': '2027-01-03 (scheduled)'}}), ['FH-A03', 'FH-A04'])  # he scheduled it for later
        self.assertEqual(get({'planned': {'2027-01-03': {'1300': 'FH-A01'}}}), ['FH-A03', 'FH-A04'])
        self.assertEqual(get({'held': {'FH-A01': True}, 'bad': {'FH-A03': 'x'}, 'science_ok': {'T-B1': 'x'}}), ['T-B1', 'FH-A04'])

    def test_posted_by_hand_after_the_switch_was_tiktok_but_a_long_pause_starts_again(self):
        self.start()
        hand = lambda *i: {'posted': {x: '2026-12-29T13:00' for x in i}}  # noqa: E731
        self.run_at('2026-12-28T17:00')  # FH-A01
        self.run_at('2026-12-29T17:00', state=hand('FH-A03'))
        self.assertIn('FH-A03 is online', self.said[0])
        self.run_at('2027-01-05T17:00', state=hand('FH-A03', 'FH-A04'))  # a week off: FH-A04 went there by hand
        self.assertIn('no video left', self.said[0])

    def test_a_silent_video_is_passed_over(self):
        self.start()

        def sound(d, i):
            if i == 'FH-A01':
                raise S.SilentVideo('x')
            return d
        self.run_at(sound=sound)
        self.assertIn('FH-A03 is online', self.said[0])

    def test_a_video_without_the_chosen_caption_is_passed_over(self):
        self.start()
        man = {'videos': [vid('FH-A05', 'comedy'), vid('FH-A04', 'comedy')]}
        self.run_at(man=man)
        self.assertIn('FH-A04 is online', self.said[0])

    def test_at_night_it_waits(self):
        self.start()
        self.assertEqual(self.run_at('2026-12-28T23:10')['waiting'], 1)
        self.assertEqual(self.yt.fake.seen, [])

    def test_one_platform_breaks_the_other_goes_on(self):
        self.start()

        class Broken(Y.YouTube):
            name, label = 'broken', 'Broken'

            def warnings(self, now):
                raise ValueError('SECRETACCESS')
        good = self.platforms
        self.platforms = lambda: [Broken(self.env), *good()]
        log = self.run_at()
        self.assertEqual((log['failed'], log['posted']), (1, 1))
        self.assertIn('The other platforms go on', self.said[0])

    def test_long_title(self):
        s = Y.YouTube({}).snippet({'title': 'é' * 130, 'text': 'x' * 6000})
        self.assertEqual((len(s['title']), len(s['description'])), (100, 4900))

    def test_the_draft_says_which_platforms_are_by_hand(self):
        cfg = json.loads((HERE / 'config.json').read_text(encoding='utf-8'))['posting']
        self.assertEqual(P.by_hand(cfg, {}), cfg['platforms'])
        self.assertEqual(P.by_hand(cfg, {'AUTO_POST_YOUTUBE': 'true'}), cfg['platforms'])  # the main switch is off
        self.assertEqual(P.by_hand(cfg, YT_ON), 'TikTok, Instagram Reels, Facebook. NOT YouTube Shorts: posted automatically')

    def test_real_config(self):
        real = P.load_config({})
        self.assertEqual(len(real['auto_post']['never']), 9)
        self.assertEqual({i for i, t in real['drafts']['check'].items() if '25 weeks' in t}, set(real['auto_post']['never']))
        self.assertTrue(real['auto_post']['memory_key'].startswith(real['state_prefix']))


if __name__ == '__main__':
    unittest.main()
