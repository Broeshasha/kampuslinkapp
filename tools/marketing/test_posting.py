"""Daily posting assistant: mock Telegram + mock R2. The manifest below is MADE UP for tests (no real caption)."""
import datetime as dt
import io
import json
import sys
import unittest
import urllib.error
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import bot_updates as U  # noqa: E402
import posting as P  # noqa: E402
import r2  # noqa: E402

CFG = P.load_config()
A = P.ALGIERS


def vid(i, script, lane, ready=True, posted=None, tags=('#فهمت', '#test')):
    return {'id': i, 'script': script, 'lane': lane, 'key': f'social/{i}.mp4', 'caption': f'TEST CAPTION {i}',
            'hashtags': list(tags), 'ready': ready, 'posted_at': posted}


def manifest():
    return {'version': 1, 'videos': [
        vid('T-F1', 'F1', 'quick_guess'), vid('T-F2', 'F2', 'quick_guess'),
        vid('T-B2', 'B2', 'toon'), vid('T-B1', 'B1', 'toon'), vid('T-D1', 'D1', 'toon', ready=False),
        vid('T-A2', 'A2', 'comedy'), vid('T-A1', 'A1', 'comedy', posted='2026-12-20T21:05'),
        vid('T-A10', 'A10', 'comedy')]}


class Store:
    """Mock R2 bucket (records reads and writes)."""

    def __init__(self, files=None):
        self.files = dict(files or {})
        self.puts = []

    def get(self, key):
        return self.files.get(key)

    def put(self, key, data, content_type='application/json'):
        self.files[key] = data
        self.puts.append(key)


class Bot:
    """Mock Telegram bot: records every call; getUpdates pages are given."""

    def __init__(self, pages=(), chat='42'):
        self.pages, self.chat, self.calls, self.token, self.ready = list(pages), chat, [], 't', True
        self.n = 100

    def call(self, method, body):
        self.calls.append((method, body))
        if method == 'getUpdates':
            return self.pages.pop(0) if self.pages else {'ok': True, 'result': []}
        self.n += 1
        return {'ok': True, 'result': {'message_id': self.n}}

    def sent(self, method='sendMessage'):
        return [b for m, b in self.calls if m == method]


def make(pages=(), at='2026-12-22T12:30', state=None, man=None, god=None):
    masters = Store({'social/manifest.json': json.dumps(man or manifest()).encode(),
                     **{f'social/{v["id"]}.mp4': b'MP4' for v in (man or manifest())['videos']}})
    sb = Store({} if state is None else {'social_state/state.json': json.dumps(state).encode()})
    bot = Bot(pages)
    videos = []
    asst = P.Assistant(CFG, bot, masters, sb, god=god,
                       video_sender=lambda b, data, name, cap: videos.append((name, data)) or {'ok': True},
                       now=lambda: dt.datetime.fromisoformat(at).replace(tzinfo=A), sleep=lambda s: None)
    return asst, bot, masters, sb, videos


def press(uid, data, who=42, mid=7):
    return {'update_id': uid, 'callback_query': {'id': f'c{uid}', 'data': data, 'from': {'id': who},
                                                 'message': {'message_id': mid, 'text': 'Post at 13:00 ...'}}}


def say(uid, text, who=42):
    return {'update_id': uid, 'message': {'message_id': uid, 'text': text, 'from': {'id': who}, 'chat': {'id': who}}}


def state_of(sb):
    return json.loads(sb.files['social_state/state.json'].decode())


class Picking(unittest.TestCase):
    def test_calendar_order_and_lane(self):
        st = P.new_state()
        self.assertEqual([v['id'] for v in P.queue(manifest(), st, CFG, 'toon')], ['T-B1', 'T-B2'])  # B1 before B2
        self.assertEqual([v['id'] for v in P.queue(manifest(), st, CFG, 'comedy')], ['T-A2', 'T-A10'])  # A1 posted

    def test_never_repeats_a_posted_or_offered_video(self):
        st = P.new_state()
        st['posted']['T-F1'] = '2026-12-21T13:10'
        st['offers']['2026-12-22'] = {'1300': ['T-F2']}
        v, note = P.pick(manifest(), st, CFG, CFG['slots'][0], '2026-12-22')
        self.assertNotIn(v['id'], ('T-F1', 'T-F2'))
        self.assertIn('No ready quick_guess video', note)  # lane empty -> another lane, and it says so

    def test_not_ready_is_never_sent_and_ready_override(self):
        st = P.new_state()
        self.assertNotIn('T-D1', [v['id'] for v in P.queue(manifest(), st, CFG, 'toon')])
        st['ready']['T-D1'] = True
        self.assertIn('T-D1', [v['id'] for v in P.queue(manifest(), st, CFG, 'toon')])
        st['ready']['T-B1'] = False  # /hold
        self.assertNotIn('T-B1', [v['id'] for v in P.queue(manifest(), st, CFG, 'toon')])

    def test_hashtags_base_plus_three_fixed(self):
        tags = P.hashtags(vid('x', 'A1', 'comedy'), CFG).split()
        self.assertEqual(tags[:2], ['#فهمت', '#test'])
        self.assertEqual(len(tags), 5)  # 2 base + 3 extra, "#فهمت" not repeated
        self.assertEqual(len(set(tags)), len(tags))

    def test_due_slot_windows(self):
        st = P.new_state()
        at = lambda s: dt.datetime.fromisoformat(s).replace(tzinfo=A)  # noqa: E731
        self.assertEqual(P.due_slot(CFG, at('2026-12-22T12:30'), st)['code'], '1300')
        self.assertEqual(P.due_slot(CFG, at('2026-12-22T18:00'), st)['code'], '1830')
        self.assertEqual(P.due_slot(CFG, at('2026-12-22T20:30'), st)['code'], '2100')
        self.assertIsNone(P.due_slot(CFG, at('2026-12-22T09:00'), st))
        self.assertIsNone(P.due_slot(CFG, at('2026-12-22T23:30'), st))
        st['offers']['2026-12-22'] = {'1300': ['T-F1']}
        self.assertIsNone(P.due_slot(CFG, at('2026-12-22T12:45'), st))  # once a day


class Sending(unittest.TestCase):
    def test_slot_run_sends_video_caption_line_and_buttons(self):
        asst, bot, masters, sb, videos = make()
        log = asst.run()
        self.assertEqual(videos, [('T-F1.mp4', b'MP4')])
        texts = [b['text'] for b in bot.sent()]
        self.assertTrue(texts[0].startswith('TEST CAPTION T-F1'))
        self.assertIn('#bac2027', texts[0])
        self.assertEqual(texts[1].split('\n')[0], 'Post at 13:00 on TikTok, Instagram Reels, YouTube Shorts, Facebook. '
                                                  'Pick a trending sound inside the app when posting.')
        kb = bot.sent()[1]['reply_markup']['inline_keyboard'][0]
        self.assertEqual([b['text'] for b in kb], ['✅ Posted', '⏭ Skip', '🔁 Another one'])
        self.assertTrue(all(len(b['callback_data'].encode()) <= 64 for b in kb))
        self.assertTrue(all(b['chat_id'] == '42' for b in bot.sent()))  # founder only
        self.assertEqual(state_of(sb)['offers']['2026-12-22']['1300'], ['T-F1'])
        self.assertEqual(masters.puts, [])  # the masters bucket is never written
        self.assertEqual(log['sent'], 1)

    def test_second_run_same_slot_sends_nothing(self):
        asst, bot, _, sb, videos = make()
        asst.run()
        asst2, bot2, _, _, videos2 = make(state=state_of(sb), at='2026-12-22T12:50')
        asst2.run()
        self.assertEqual(videos2, [])

    def test_public_log_has_no_names_or_captions(self):
        asst, bot, _, _, _ = make()
        line = P.public_line(asst.run())
        for secret in ('T-F1', 'TEST CAPTION', '#'):
            self.assertNotIn(secret, line)
        self.assertIn('quick_guess', line)

    def test_low_stock_alert_once_a_day(self):
        asst, bot, _, sb, _ = make()
        asst.run()
        self.assertIn('Video stock low: 6 left', [b['text'] for b in bot.sent()])  # offered is not posted yet
        asst2, bot2, _, _, _ = make(state=state_of(sb), at='2026-12-22T18:00')
        asst2.run()
        self.assertFalse([b for b in bot2.sent() if 'stock low' in b['text']])

    def test_missing_video_file_fails_without_naming_it(self):
        asst, bot, masters, _, _ = make()
        del masters.files['social/T-F1.mp4']
        asst.video_sender = P.send_video
        with self.assertRaises(RuntimeError) as e:
            asst.run()
        self.assertNotIn('T-F1', str(e.exception))


class Buttons(unittest.TestCase):
    def test_posted_marks_it_and_it_never_comes_back(self):
        asst, bot, _, sb, _ = make([{'ok': True, 'result': [press(1, 'pv:p:T-F1:1300')]}], at='2026-12-22T15:00')
        asst.run()
        st = state_of(sb)
        self.assertTrue(st['posted']['T-F1'])
        self.assertIn('✅ Posted', bot.sent('editMessageText')[0]['text'])
        self.assertNotIn('T-F1', [v['id'] for v in P.queue(manifest(), st, CFG, 'quick_guess')])

    def test_skip_leaves_it_in_the_queue(self):
        asst, bot, _, sb, _ = make([{'ok': True, 'result': [press(1, 'pv:s:T-F1:1300')]}], at='2026-12-22T15:00')
        asst.run()
        st = state_of(sb)
        self.assertNotIn('T-F1', st['posted'])
        self.assertIn('T-F1', [v['id'] for v in P.queue(manifest(), st, CFG, 'quick_guess')])

    def test_another_one_sends_the_next_candidate(self):
        state = P.new_state()
        state['offers']['2026-12-22'] = {'1300': ['T-F1']}
        asst, bot, _, sb, videos = make([{'ok': True, 'result': [press(1, 'pv:a:T-F1:1300')]}], at='2026-12-22T13:05',
                                        state=state)
        asst.run()
        self.assertEqual(videos, [('T-F2.mp4', b'MP4')])
        self.assertEqual(state_of(sb)['offers']['2026-12-22']['1300'], ['T-F1', 'T-F2'])

    def test_presses_from_others_are_ignored(self):
        asst, bot, _, sb, _ = make([{'ok': True, 'result': [press(1, 'pv:p:T-F1:1300', who=999),
                                                            say(2, '/ready all', who=999)]}], at='2026-12-22T15:00')
        log = asst.run()
        self.assertEqual(log['updates']['ignored'], 2)
        st = state_of(sb)  # (written only for the stock alert)
        self.assertEqual((st['posted'], st['ready']), ({}, {}))


class Commands(unittest.TestCase):
    def run_cmd(self, text, state=None):
        asst, bot, _, sb, _ = make([{'ok': True, 'result': [say(1, text)]}], at='2026-12-22T15:00', state=state)
        asst.run()
        return bot.sent()[0]['text'], (state_of(sb) if 'social_state/state.json' in sb.files else None)

    def test_status(self):
        reply, _ = self.run_cmd('/status')
        self.assertIn('13:00 quick_guess: 2 / 0 / 2', reply)
        self.assertIn('21:00 comedy: 3 / 1 / 2', reply)
        self.assertIn('Waiting for /ready: 1 (T-D1)', reply)

    def test_ready_ids_and_hold(self):
        reply, st = self.run_cmd('/ready T-D1, NOPE')
        self.assertTrue(st['ready']['T-D1'])
        self.assertIn('Unknown ids: NOPE', reply)
        reply, st = self.run_cmd('/hold T-B1', state=st)
        self.assertFalse(st['ready']['T-B1'])

    def test_ready_all_skips_posted(self):
        man = manifest()
        for v in man['videos']:
            v['ready'] = False
        st = P.new_state()
        P.apply_command('/ready all', man, st, CFG)
        self.assertNotIn('T-A1', st['ready'])  # posted already
        self.assertEqual(len(st['ready']), 7)


def factory(n=30):
    """The video factory's real format (schema fhemt-social-1), made-up content."""
    lanes = ('quick_guess', 'toon', 'comedy')
    return {'schema': 'fhemt-social-1', 'videos': [
        {'id': f'T-Z{i}' if i % 3 == 1 else f'Q-{i:02d}', 'lane': lanes[i % 3], 'file': f'social/q/{i}.mp4',
         'caption_ar': f'TEST CAPTION {i}', 'hashtags_base': ['#فهمت', '#test'], 'needs_native_check': True,
         'ready': True, 'posted_at': None} for i in range(n)]}


def make_factory(pages=(), man=None, state=None, at='2026-12-24T15:00'):
    man = man or factory()
    asst, bot, masters, sb, vids = make(pages, at=at, state=state)
    masters.files = {'social/manifest.json': json.dumps(man).encode(), **{v['file']: b'MP4' for v in man['videos']}}
    return asst, bot, masters, sb, vids


class Factory(unittest.TestCase):
    def test_factory_names_are_understood(self):
        v = P.videos(factory())[1]
        self.assertEqual((v['key'], v['caption'], v['script']), ('social/q/1.mp4', 'TEST CAPTION 1', 'Z1'))
        self.assertIn('#test', P.hashtags(v, CFG))

    def test_ready_all_leaves_held_videos_out(self):
        man = factory(6)
        for v in man['videos']:
            v['ready'] = False
        man['videos'][0]['hold'] = 'history'
        st = P.new_state()
        reply = P.apply_command('/ready all', man, st, CFG)
        self.assertNotIn('Q-00', st['ready'])
        self.assertIn('on hold in the video list: Q-00', reply)
        P.apply_command('/ready Q-00', man, st, CFG)  # the founder can still decide it by name
        self.assertTrue(st['ready']['Q-00'])


class Week(unittest.TestCase):
    def test_three_a_day_for_seven_days_each_with_its_caption(self):
        asst, bot, masters, sb, vids = make_factory([{'ok': True, 'result': [say(1, '/week')]}])
        log = asst.run(collect_only=True)
        self.assertEqual((len(vids), log['week']), (21, 21))
        self.assertEqual(len({n for n, _ in vids}), 21)
        self.assertTrue(vids[0][0].startswith('2026-12-25_1300_'))
        self.assertTrue(vids[-1][0].startswith('2026-12-31_2100_'))
        self.assertEqual(sum(b['text'].startswith('TEST CAPTION') for b in bot.sent()), 21)
        self.assertEqual(masters.puts, [])
        line = P.public_line(log)
        self.assertIn('weekly batch 21', line)
        self.assertNotIn('Q-', line)

    def test_two_a_day(self):
        asst, _, _, _, vids = make_factory([{'ok': True, 'result': [say(1, '/week 2')]}])
        asst.run(collect_only=True)
        self.assertEqual({n.split('_')[1] for n, _ in vids}, {'1300', '1830'})
        self.assertEqual(len(vids), 14)

    def test_daily_slot_is_quiet_on_planned_days_and_never_repeats(self):
        asst, _, _, sb, vids = make_factory()
        asst.run(week=True)
        a2, _, _, _, v2 = make_factory(state=state_of(sb), at='2026-12-25T12:30')
        a2.run()
        self.assertEqual(v2, [])
        a3, _, _, _, v3 = make_factory(state=state_of(sb), at='2027-01-01T12:30')
        a3.run()
        self.assertEqual(len(v3), 1)
        self.assertNotIn(v3[0][0][:-4], {n.split('_')[2][:-4] for n, _ in vids})

    def test_a_batch_that_stops_halfway_is_finished_without_repeats(self):
        asst, _, _, sb, vids = make_factory([{'ok': True, 'result': [say(1, '/week')]}])
        ok = asst.video_sender
        asst.video_sender = lambda *a: ok(*a) if len(vids) < 5 else {'ok': False, 'error': 'TimeoutError'}
        log = asst.run(collect_only=True)
        self.assertEqual(log['updates']['retry'], 1)  # the command stays in Telegram's queue
        a2, _, _, _, v2 = make_factory([{'ok': True, 'result': [say(1, '/week')]}], state=state_of(sb))
        a2.run(collect_only=True)
        self.assertEqual((len(vids), len(v2)), (5, 16))
        self.assertFalse({n for n, _ in vids} & {n for n, _ in v2})

    def answered(self, act):
        asst, _, _, sb, _ = make_factory()
        asst.run(week=True)
        a2, bot, _, sb2, _ = make_factory([{'ok': True, 'result': [press(1, f'pv:w:{act}:2026-12-25')]}], state=state_of(sb))
        a2.run(collect_only=True)
        return state_of(sb2), bot

    def test_all_scheduled_marks_them_posted_and_the_next_week_follows(self):
        st, _ = self.answered('ok')
        self.assertEqual((len(st['posted']), st['batch']), (21, None))
        plan = P.week_plan(factory(60), st, CFG, dt.date(2026, 12, 26))
        self.assertEqual(plan[0]['day'], '2027-01-01')
        self.assertFalse({i['id'] for i in plan} & set(st['posted']))

    def test_cancel_puts_them_back(self):
        st, _ = self.answered('no')
        self.assertEqual((st['posted'], st['planned'], st['batch']), ({}, {}, None))

    def test_open_batch_is_not_sent_twice(self):
        asst, _, _, sb, _ = make_factory()
        asst.run(week=True)
        a2, bot, _, _, v2 = make_factory(state=state_of(sb))
        a2.run(week=True)
        self.assertEqual(v2, [])
        self.assertIn('still open', bot.sent()[0]['text'])

    def test_only_ready_videos_and_it_says_when_short(self):
        man = factory(6)
        man['videos'][0]['ready'] = False
        asst, bot, _, _, vids = make_factory(man=man)
        asst.run(week=True)
        self.assertEqual(len(vids), 5)
        self.assertIn('Only 5 of 21', bot.sent()[0]['text'])

    def test_rate_limit_waits_once(self):
        asst, _, _, _, vids = make_factory(man=factory(1))
        waits, ok, first = [], asst.video_sender, [1]
        asst.sleep = waits.append
        asst.video_sender = lambda *a: {'ok': False, 'code': 429} if first and not first.pop() == 0 else ok(*a)
        asst.run(week=True)
        self.assertIn(35, waits)
        self.assertEqual(len(vids), 1)


class TestSend(unittest.TestCase):
    def test_marks_nothing(self):
        man = factory()
        for v in man['videos']:
            v['ready'] = False
        asst, bot, masters, sb, vids = make_factory(man=man)
        asst.test_send()
        self.assertTrue(vids[0][0].startswith('TEST_'))
        self.assertEqual(state_of(sb), P.new_state())
        self.assertIn('TEST OK', bot.sent()[-1]['text'])
        self.assertEqual(masters.puts, [])


class SharedReader(unittest.TestCase):
    def test_decisions_and_posting_in_one_read(self):
        god = mock.MagicMock()
        god.ready, god.answer.return_value = True, True
        page = {'ok': True, 'result': [press(1, 'gdq:q1:0'), press(2, 'pv:s:T-F1:1300'), say(3, '/status')]}
        asst, bot, _, _, _ = make([page], at='2026-12-22T15:00', god=god)
        log = asst.run()
        god.answer.assert_called_once_with('q1', 0, 42)
        self.assertEqual(log['updates']['done'], 3)
        self.assertIn(('getUpdates', {'offset': 4, 'timeout': 0}), bot.calls)  # one confirmation for all

    def test_decision_without_god_mode_stays_queued(self):
        page = {'ok': True, 'result': [press(5, 'pv:s:T-F1:1300'), press(6, 'gdq:q1:0'), press(7, 'pv:p:T-F2:1300')]}
        asst, bot, _, sb, _ = make([page], at='2026-12-22T15:00', god=None)
        log = asst.run()
        self.assertEqual((log['updates']['done'], log['updates']['retry']), (1, 1))
        self.assertIn(('getUpdates', {'offset': 6, 'timeout': 0}), bot.calls)  # 6 and 7 stay for the next run
        self.assertNotIn('T-F2', state_of(sb)['posted'])

    def test_webhook_conflict_is_reported(self):
        asst, bot, _, _, _ = make([{'ok': False, 'code': 409}], at='2026-12-22T15:00')
        self.assertIn('webhook', asst.run()['updates']['note'])


class DryRunAndMain(unittest.TestCase):
    def test_dry_run_sends_and_saves_nothing(self):
        import tempfile
        with tempfile.TemporaryDirectory() as t:
            m = Path(t) / 'm.json'
            m.write_text(json.dumps(manifest()), encoding='utf-8')
            out = io.StringIO()
            with mock.patch('urllib.request.urlopen') as net, redirect_stdout(out):
                rc = P.main(['--dry-run', '--manifest', str(m), '--at', '2026-12-22T12:30'], env={})
            self.assertEqual(rc, 0)
            net.assert_not_called()
            text = out.getvalue()
            self.assertIn('DRY RUN', text)
            self.assertIn('1 video(s) would be sent', text)
            self.assertNotIn('T-F1', text)

    def test_no_video_secrets_reads_only_decisions(self):
        out = io.StringIO()
        with mock.patch('decisions.collect', return_value={'recorded': 0, 'note': ''}) as col, redirect_stdout(out):
            env = {'TELEGRAM_BOT_TOKEN': 't', 'FOUNDER_CHAT_ID': '42', 'SUPABASE_URL': 'u',
                   'SUPABASE_SECRET_KEY': 's', 'JOURNEY_KEY': 'k'}
            self.assertEqual(P.main([], env=env), 0)
        col.assert_called_once()
        self.assertIn('video secrets not set yet', out.getvalue())

    def test_no_secrets_at_all_is_quiet(self):
        with redirect_stdout(io.StringIO()):
            self.assertEqual(P.main([], env={}), 0)


class R2Client(unittest.TestCase):
    def test_signature_matches_the_aws_example(self):
        t = dt.datetime(2013, 5, 24, tzinfo=dt.timezone.utc)
        b = r2.Bucket('x', 'AKIAIOSFODNN7EXAMPLE', 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY', 'b', now=lambda: t)
        b.host, b.region = 'examplebucket.s3.amazonaws.com', 'us-east-1'
        h = b._sign('GET', '/test.txt', r2.EMPTY_SHA, {'range': 'bytes=0-9'})
        self.assertTrue(h['authorization'].endswith(
            'Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41'))

    def test_masters_can_never_be_written_and_state_stays_in_its_folder(self):
        def never(*a, **k):
            raise AssertionError('no request may leave')
        ro = r2.Bucket('a', 'k', 's', 'fhemt-video-masters', opener=never, read_only=True, prefix='social/')
        with self.assertRaises(r2.R2Error):
            ro.put('social/x.mp4', b'')
        with self.assertRaises(r2.R2Error):
            ro.get('masters/x.mp4')
        sb = r2.Bucket('a', 'k', 's', 'kl-brain-private', opener=never, prefix='social_state/')
        for key in ('brain/events/x', 'social_state/../brain/x'):
            with self.assertRaises(r2.R2Error):
                sb.put(key, b'')
            with self.assertRaises(r2.R2Error):
                sb.get(key)
        self.assertTrue(CFG['state_key'].startswith(CFG['state_prefix']))

    def test_check_says_why_without_values(self):
        def refuse(req, timeout=None):
            raise urllib.error.HTTPError(req.full_url, 401, 'x', {}, io.BytesIO(b'<Error><Code>Unauthorized</Code></Error>'))
        acct = 'a' * 32
        out = r2.Bucket(acct, acct, 'SECRETVALUE', 'b', opener=refuse).check('social/manifest.json')
        self.assertIn('HTTP 401 Unauthorized', out)
        self.assertIn('secret has the right shape: NO', out)
        self.assertIn('account id: YES', out)
        self.assertNotIn(acct, out)
        self.assertNotIn('SECRETVALUE', out)

    def test_workflow_failures_are_red(self):
        wf = HERE.parents[1] / '.github' / 'workflows' / 'daily_posting.yml'
        if wf.exists():
            self.assertIn('pipefail', wf.read_text(encoding='utf-8'))

    def test_404_is_none_and_errors_hide_names_and_keys(self):
        def opener(code):
            def f(req, timeout=None):
                self.assertNotIn('SECRET', req.full_url)
                raise urllib.error.HTTPError(req.full_url, code, 'x', {}, None)
            return f
        b = r2.Bucket('acc', 'KEYID', 'SECRET', 'fhemt-video-masters', opener=opener(404))
        self.assertIsNone(b.get('social/T-A1.mp4'))
        b.opener = opener(403)
        with self.assertRaises(r2.R2Error) as e:
            b.get('social/T-A1.mp4')
        self.assertNotIn('T-A1', str(e.exception))
        self.assertNotIn('SECRET', str(e.exception))


if __name__ == '__main__':
    unittest.main()
