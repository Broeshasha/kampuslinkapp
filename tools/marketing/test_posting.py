"""Daily posting assistant: mock Telegram + mock R2. The manifest below is MADE UP for tests (no real caption)."""
import datetime as dt
import io
import json
import re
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
import video_sound as S  # noqa: E402

A = P.ALGIERS
REAL = P.load_config()
CFG = {**REAL, 'repeat': {**REAL['repeat'], 'warn_at': 0}, 'drafts': {'order': ['FH-A01', 'FH-A02', 'FH-A03'], 'check': {'FH-A03': 'TEST CHECK <b>'},
                          'fr': {'FH-A01': 'TEST FR <1> & co'},
                          'linkedin': [{'id': 'LI-01', 'en': 'TEST EN 1', 'fr': 'TEST FR 1'},
                                       {'id': 'LI-02', 'en': 'TEST EN 2', 'fr': 'TEST FR 2'}]}}


def vid(i, lane, subject='general', posted=None, **more):
    return {'id': i, 'lane': lane, 'file': f'social/{i}.mp4', 'caption_ar': f'TEST CAPTION {i}', 'subject': subject,
            'caption_en': f'TEST MEANING {i}', 'hashtags_base': ['#فهمت', '#test'], 'note_ids': [], 'ready': False,
            'posted_at': posted, **more}


def manifest():
    return {'schema': 'fhemt-social-1', 'videos': [
        vid('T-B1', 'toon', 'svt', note_ids=['n1']), vid('Q-01', 'quick_guess', 'math', note_ids=['n2']),
        vid('Q-02', 'quick_guess', 'hg', hold='history'), vid('T-A1', 'toon'),
        vid('FH-A03', 'comedy'), vid('FH-A02', 'comedy'), vid('FH-A01', 'comedy'),
        vid('FH-A09', 'comedy', posted='2026-12-20T21:05')]}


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
                     **{v['file']: b'MP4' for v in (man or manifest())['videos']}})
    sb = Store({} if state is None else {'social_state/state.json': json.dumps(state).encode()})
    bot = Bot(pages)
    videos = []
    asst = P.Assistant(CFG, bot, masters, sb, god=god,
                       video_sender=lambda b, data, name, cap: videos.append((name, data)) or {'ok': True},
                       now=lambda: dt.datetime.fromisoformat(at).replace(tzinfo=A), sleep=lambda s: None,
                       sound=lambda data, i: data, sound_ok=lambda: None)
    return asst, bot, masters, sb, videos


def press(uid, data, who=42, mid=7):
    return {'update_id': uid, 'callback_query': {'id': f'c{uid}', 'data': data, 'from': {'id': who},
                                                 'message': {'message_id': mid, 'text': 'Post at 13:00 ...'}}}


def say(uid, text, who=42):
    return {'update_id': uid, 'message': {'message_id': uid, 'text': text, 'from': {'id': who}, 'chat': {'id': who}}}


def state_of(sb):
    return json.loads(sb.files['social_state/state.json'].decode())


def ids(q):
    return [v['id'] for v in q]


class Picking(unittest.TestCase):
    def test_order_without_any_ready_flag(self):
        self.assertEqual(ids(P.queue(manifest(), P.new_state(), CFG)), ['FH-A01', 'FH-A02', 'FH-A03', 'T-A1'])

    def test_science_only_after_the_teacher_ok(self):
        st = P.new_state()
        self.assertTrue(P.is_science({'subject': None, 'note_ids': []}))  # unknown = the safe side
        st['science_ok']['T-B1'] = 'x'
        self.assertEqual(ids(P.queue(manifest(), st, CFG))[-2:], ['T-B1', 'T-A1'])
        self.assertNotIn('Q-01', ids(P.queue(manifest(), st, CFG)))

    def test_posted_held_planned_and_offered_today(self):
        st = P.new_state()
        st['posted']['FH-A01'], st['held']['FH-A02'], st['planned'] = 'x', True, {'2026-12-30': {'1300': 'FH-A03'}}
        self.assertEqual(ids(P.queue(manifest(), st, CFG)), ['T-A1'])
        st['offers']['2026-12-22'] = {'1300': ['T-A1']}
        self.assertIsNone(P.pick(manifest(), st, CFG, '2026-12-22'))
        self.assertEqual(P.pick(manifest(), st, CFG, '2026-12-23')['id'], 'T-A1')  # no answer yet: it can come back

    def test_new_videos_come_before_a_second_offer(self):
        st = P.new_state()
        st['offers']['2026-12-21'] = {'1300': ['FH-A01'], '1830': ['FH-A02']}
        self.assertEqual(ids(P.queue(manifest(), st, CFG)), ['FH-A03', 'T-A1', 'FH-A01', 'FH-A02'])

    def test_due_slot_windows(self):
        st = P.new_state()
        at = lambda s: dt.datetime.fromisoformat(s).replace(tzinfo=A)  # noqa: E731
        for t, code in (('12:29', None), ('12:30', '1300'), ('14:50', '1300'), ('15:00', None), ('17:59', None),
                        ('18:00', '1830'), ('20:30', '2100'), ('22:50', '2100'), ('23:30', None), ('09:00', None)):
            got = P.due_slot(CFG, at(f'2026-12-22T{t}'), st)
            self.assertEqual(got and got['code'], code, t)
        st['offers']['2026-12-22'] = {'1300': ['FH-A01']}
        self.assertIsNone(P.due_slot(CFG, at('2026-12-22T12:45'), st))  # once a day

    def test_hashtags_base_plus_three_fixed(self):
        tags = P.hashtags(P.normal(vid('x', 'comedy')), CFG).split()
        self.assertEqual(tags[:2], ['#فهمت', '#test'])
        self.assertEqual((len(tags), len(set(tags))), (5, 5))


class Sending(unittest.TestCase):
    def test_a_draft_has_video_both_captions_and_buttons(self):
        asst, bot, masters, sb, vids = make(at='2026-12-23T12:30')
        log = asst.run()
        self.assertEqual(vids, [('FH-A01.mp4', b'MP4')])
        self.assertEqual(len(bot.sent()), 1)
        m = bot.sent()[0]
        self.assertEqual((m['parse_mode'], m['chat_id']), ('HTML', '42'))
        for part in ('post at 13:00', 'TikTok', '<pre>TEST FR &lt;1&gt; &amp; co\n\n#bac2027', 'needs native check',
                     '<pre>TEST CAPTION FH-A01\n\n#فهمت', 'It means: TEST MEANING FH-A01', '/done FH-A01'):
            self.assertIn(part, m['text'])
        kb = m['reply_markup']['inline_keyboard'][0]
        self.assertEqual([b['text'] for b in kb], ['✅ Posted', '⏭ Skip', '🔁 Another one'])
        self.assertTrue(all(len(b['callback_data'].encode()) <= 64 for b in kb))
        st = state_of(sb)
        self.assertEqual((st['offers']['2026-12-23']['1300'], st['owed']), (['FH-A01'], None))
        self.assertEqual((masters.puts, log['sent']), ([], 1))  # the masters bucket is never written

    def test_every_later_run_of_the_same_slot_sends_nothing(self):
        asst, _, _, sb, _ = make()
        asst.run()
        for t in ('12:31', '12:45', '14:30'):
            a2, bot2, _, _, v2 = make(state=state_of(sb), at=f'2026-12-22T{t}')
            a2.run()
            self.assertEqual((v2, bot2.sent()), ([], []))

    def test_three_slots_three_different_videos(self):
        st, seen = None, []
        for t in ('12:31', '18:01', '20:31'):
            asst, _, _, sb, vids = make(state=st, at=f'2026-12-22T{t}')
            asst.run()
            st = state_of(sb)
            seen += [n for n, _ in vids]
        self.assertEqual(seen, ['FH-A01.mp4', 'FH-A02.mp4', 'FH-A03.mp4'])

    def test_a_clear_no_from_telegram_is_tried_again(self):
        asst, bot, _, sb, vids = make()
        asst.video_sender = lambda *a: {'ok': False, 'error': 'HTTPError', 'code': 500}
        with self.assertRaises(RuntimeError):
            asst.run()
        self.assertEqual((state_of(sb)['offers']['2026-12-22']['1300'], bot.sent()), ([], []))
        a2, _, _, _, v2 = make(state=state_of(sb), at='2026-12-22T12:45')
        a2.run()
        self.assertEqual(v2, [('FH-A01.mp4', b'MP4')])

    def test_a_lost_answer_never_sends_the_video_twice(self):
        asst, bot, _, sb, _ = make()
        asst.video_sender = lambda *a: {'ok': False, 'error': 'TimeoutError', 'code': None}
        asst.run()
        self.assertIn('press Another one', bot.sent()[0]['text'])
        a2, _, _, _, v2 = make(state=state_of(sb), at='2026-12-22T12:45')
        a2.run()
        self.assertEqual(v2, [])

    def test_if_only_the_text_failed_the_next_run_sends_only_the_text(self):
        asst, bot, _, sb, vids = make(at='2026-12-23T12:30')
        real = bot.call
        bot.call = lambda m, b: {'ok': False, 'code': 500, 'error': 'x'} if m == 'sendMessage' else real(m, b)
        with self.assertRaises(RuntimeError):
            asst.run()
        self.assertEqual((len(vids), state_of(sb)['owed']['id']), (1, 'FH-A01'))
        a2, bot2, _, sb2, v2 = make(state=state_of(sb), at='2026-12-23T12:45')
        a2.run()
        self.assertEqual((v2, len(bot2.sent()), state_of(sb2)['owed']), ([], 1, None))

    def test_public_log_has_no_names_or_captions(self):
        asst, _, _, _, _ = make()
        line = P.public_line(asst.run())
        for secret in ('FH-A', 'TEST', '#'):
            self.assertNotIn(secret, line)
        self.assertIn('1 draft(s) sent', line)

    def test_nothing_left_says_so_once_a_week(self):
        man = {'videos': [vid('T-B1', 'toon', 'svt')]}
        asst, bot, _, sb, _ = make(man=man, at='2026-12-23T18:00')
        asst.run()
        self.assertIn('No video draft left', bot.sent()[0]['text'])
        self.assertIn('1 science videos are ready but wait for a teacher', bot.sent()[0]['text'])
        for day, n in (('24', 0), ('30', 1)):  # then once a week
            a2, bot2, _, _, _ = make(man=man, state=state_of(sb), at=f'2026-12-{day}T18:00')
            a2.run()
            self.assertEqual(len(bot2.sent()), n)

    def test_draft_now_counts_as_offered(self):
        asst, _, _, sb, vids = make(at='2026-12-22T22:00')
        asst.run(now_what='draft')
        self.assertEqual((len(vids), state_of(sb)['offers']['2026-12-22']), (1, {'2100': ['FH-A01']}))


class Sound(unittest.TestCase):
    """A video without sound never reaches the founder (video_sound.py itself: test_video_sound.py)."""

    @staticmethod
    def no_sound(bad):
        def f(data, i):
            if i in bad:
                raise S.SilentVideo('it is silent')
            return b'WITH MUSIC ' + data
        return f

    def test_the_founder_gets_the_file_with_music(self):
        asst, _, _, _, vids = make(at='2026-12-23T12:30')
        asst.sound = self.no_sound([])
        asst.run()
        self.assertEqual(vids, [('FH-A01.mp4', b'WITH MUSIC MP4')])

    def test_a_silent_or_missing_video_is_not_sent_the_next_one_is(self):
        asst, bot, masters, sb, vids = make(at='2026-12-23T12:30')
        asst.sound = self.no_sound(['FH-A01'])
        del masters.files['social/FH-A02.mp4']
        log = asst.run()
        self.assertEqual([n for n, _ in vids], ['FH-A03.mp4'])
        self.assertIn('FH-A01 was NOT sent: it is silent', bot.sent()[0]['text'])
        self.assertIn('FH-A02 was NOT sent: the file is missing', bot.sent()[1]['text'])
        self.assertEqual(set(state_of(sb)['bad']), {'FH-A01', 'FH-A02'})
        self.assertIn('2 without sound (not sent)', P.public_line(log))
        self.assertNotIn('FH-A', P.public_line(log))
        a2, bot2, _, sb2, _ = make([{'ok': True, 'result': [say(1, '/unhold FH-A01'), say(2, '/status')]}],
                                   at='2026-12-23T15:00', state=state_of(sb))
        a2.run()
        self.assertEqual(set(state_of(sb2)['bad']), {'FH-A02'})
        self.assertIn('no good sound or no file: FH-A02', bot2.sent()[1]['text'])

    def test_when_the_tool_is_broken_no_video_is_blamed_and_it_tries_again(self):
        def broken():
            raise S.NoTool('x')
        asst, bot, _, sb, vids = make(at='2026-12-23T12:30')
        asst.sound, asst.sound_ok = self.no_sound(['FH-A01']), broken
        log = asst.run()
        self.assertEqual((vids, state_of(sb)['bad'], len(bot.sent()), log['sent']), ([], {}, 1, 0))
        self.assertIn('try again every 15', bot.sent()[0]['text'])
        a2, bot2, _, sb2, _ = make(at='2026-12-23T12:45', state=state_of(sb))
        a2.sound, a2.sound_ok = self.no_sound(['FH-A01']), broken
        a2.run()
        self.assertEqual(bot2.sent(), [])  # said once a day
        a3, _, _, _, v3 = make(at='2026-12-23T13:00', state=state_of(sb))
        a3.run()
        self.assertEqual(len(v3), 1)

    def test_a_broken_tool_never_blocks_the_other_commands(self):
        def broken():
            raise S.NoTool('x')
        asst, bot, _, sb, _ = make([{'ok': True, 'result': [say(1, '/week'), say(2, '/done FH-A01')]}], at='2026-12-23T15:00')
        asst.sound_ok = broken
        log = asst.run()
        self.assertEqual((log['updates']['done'], log['updates']['retry']), (2, 0))
        self.assertIn('FH-A01', state_of(sb)['posted'])
        self.assertEqual(state_of(sb)['planned'], {})

    def test_the_sound_check_sends_and_saves_nothing(self):
        asst, bot, _, sb, vids = make()
        asst.sound = self.no_sound(['T-A1'])
        with mock.patch.object(S, 'is_silent', return_value=True):
            line = asst.check_sound()
        self.assertIn('7 of 8 videos pass with sound; 8 stored files are silent', line)
        self.assertNotIn('T-A1', line)
        self.assertEqual((bot.calls, vids, sb.files), ([], [], {}))


class StockEnds(unittest.TestCase):
    """The real case: nobody touches the code any more. 5 weeks, 36 videos, every run of every day."""

    def weeks(self, days, posts, n=36, start=dt.date(2026, 12, 24)):
        man, st, got, texts = factory(n), None, [], []
        with mock.patch.dict(CFG['repeat'], warn_at=9):
            for d in range(days):
                day = (start + dt.timedelta(days=d)).isoformat()
                for t in ('12:31', '18:01', '20:31', '21:31'):
                    asst, bot, _, sb, vids = make(man=man, state=st, at=f'{day}T{t}')
                    asst.run()
                    st = state_of(sb) if sb.files else st
                    new = [(day, t, name[:-4]) for name, _ in vids]
                    got += new
                    texts += [(day, b['text']) for b in bot.sent()]
                    if posts:
                        for _, _, i in new:
                            st['posted'][i] = f'{day}T{t}+01:00'
        return got, texts, st

    def check(self, posts):
        got, texts, st = self.weeks(50, posts)
        first = [g for g in got if g[0] <= '2027-01-04']
        self.assertEqual((len(first), len({g[2] for g in first})), (36, 36))      # 12 days, 3 a day, all different
        rest = [g for g in got if g[0] > '2027-01-04']
        self.assertEqual(len(rest), 38)                                           # then one a day, no day without
        self.assertEqual({g[1] for g in rest}, {'18:01'})
        self.assertEqual(len({g[2] for g in rest[:36]}), 36)                      # the oldest first, all of them again
        drafts = [t for _, t in texts if 'DRAFT ·' in t and 'LINKEDIN' not in t]
        self.assertEqual(['REPEAT' in t for t in drafts], [False] * 36 + [True] * 38)
        last = {}
        for day, _, i in got:
            if i in last and posts:
                self.assertGreaterEqual((dt.date.fromisoformat(day) - last[i]).days, 10)
            last[i] = dt.date.fromisoformat(day)
        low = [d for d, t in texts if t.startswith('New videos left: 9, enough for about 3 days')]
        end = [d for d, t in texts if t.startswith('That was the last new video')]
        self.assertEqual((low, end), (['2027-01-01'], ['2027-01-04']))            # said once each, 3 days before
        self.assertEqual(sum('No LinkedIn draft left' in t for _, t in texts), 1)
        self.assertFalse(st['bad'])
        return drafts

    def test_founder_marks_everything_as_posted(self):
        self.assertIn('you posted it on 2026-12-24', self.check(True)[36])

    def test_founder_never_presses_a_button(self):
        self.assertIn('I sent it on 2026-12-24 and you did not mark it', self.check(False)[36])

    def test_teacher_ok_gives_new_videos_again_three_a_day(self):
        man = manifest()
        st = P.new_state()
        st['offers'] = {'2026-12-20': {'1300': ['FH-A01', 'FH-A02', 'FH-A03', 'T-A1']}}
        self.assertEqual(P.new_ones(man, st, CFG), [])
        asst, _, _, _, vids = make(man=man, state=st, at='2026-12-23T12:30')
        asst.run()
        self.assertEqual(vids, [])  # repeats only at 18:30
        st['science_ok']['T-B1'] = 'x'
        asst, bot, _, _, vids = make(man=man, state=st, at='2026-12-23T12:30')
        asst.run()
        self.assertEqual(vids[0][0], 'T-B1.mp4')
        self.assertNotIn('REPEAT:', bot.sent()[0]['text'])

    def test_hold_stops_a_repeat_for_good(self):
        st = P.new_state()
        st['posted'] = {'FH-A01': '2026-12-01T13:00+01:00', 'FH-A02': '2026-12-20T13:00+01:00'}
        self.assertEqual(ids(P.repeats(manifest(), st, CFG, '2026-12-22')), ['FH-A01'])
        st['held']['FH-A01'] = True
        self.assertEqual(P.repeats(manifest(), st, CFG, '2026-12-22'), [])


class Buttons(unittest.TestCase):
    def test_posted_marks_it_and_it_never_comes_back(self):
        asst, bot, _, sb, _ = make([{'ok': True, 'result': [press(1, 'pv:p:FH-A01:1300')]}], at='2026-12-22T15:00')
        asst.run()
        self.assertTrue(state_of(sb)['posted']['FH-A01'])
        self.assertEqual(bot.sent('editMessageText'), [])  # the captions stay readable
        self.assertIn('✅ Posted', json.dumps(bot.sent('editMessageReplyMarkup'), ensure_ascii=False))
        self.assertNotIn('FH-A01', ids(P.queue(manifest(), state_of(sb), CFG)))

    def test_skip_leaves_it_in_the_queue(self):
        asst, _, _, sb, _ = make([{'ok': True, 'result': [press(1, 'pv:s:FH-A01:1300')]}], at='2026-12-22T15:00')
        asst.run()
        self.assertIn('FH-A01', ids(P.queue(manifest(), state_of(sb), CFG)))

    def test_another_one_sends_the_next_candidate(self):
        state = P.new_state()
        state['offers']['2026-12-22'] = {'1300': ['FH-A01']}
        asst, _, _, sb, vids = make([{'ok': True, 'result': [press(1, 'pv:a:FH-A01:1300')]}], at='2026-12-22T13:05',
                                    state=state)
        asst.run()
        self.assertEqual(vids, [('FH-A02.mp4', b'MP4')])
        st = state_of(sb)
        self.assertEqual(st['offers']['2026-12-22']['1300'], ['FH-A01', 'FH-A02'])
        self.assertEqual(P.waiting_drafts(st, dt.date(2026, 12, 22)), ['FH-A02'])

    def test_presses_from_others_and_from_groups_are_ignored(self):
        group = say(3, '/done FH-A01')
        group['message']['chat']['id'] = -100
        asst, bot, _, sb, _ = make([{'ok': True, 'result': [press(1, 'pv:p:FH-A01:1300', who=999),
                                                            say(2, '/done FH-A01', who=999), group]}], at='2026-12-23T15:00')
        log = asst.run()
        self.assertEqual((log['updates']['ignored'], bot.sent(), sb.files), (3, [], {}))


class Commands(unittest.TestCase):
    def cmd(self, text, state=None):
        asst, bot, _, sb, _ = make([{'ok': True, 'result': [say(1, text)]}], at='2026-12-22T15:00', state=state)
        asst.run()
        return bot.sent()[0]['text'], (state_of(sb) if sb.files else None)

    def test_done_and_undone(self):
        reply, st = self.cmd('/done fh-a02 li-01, NOPE')
        self.assertEqual(set(st['posted']), {'FH-A02', 'LI-01'})
        self.assertIn('I do not know: NOPE', reply)
        _, st = self.cmd('/undone FH-A02', state=st)
        self.assertEqual(set(st['posted']), {'LI-01'})

    def test_science_ok_in_every_spelling(self):
        for text in ('/science-ok T-B1', '/science_ok t-b1', '/science ok T-B1'):
            self.assertIn('T-B1', self.cmd(text)[1]['science_ok'])

    def test_hold_unhold_and_the_old_hold(self):
        _, st = self.cmd('/hold FH-A01')
        self.assertNotIn('FH-A01', ids(P.queue(manifest(), st, CFG)))
        _, st = self.cmd('/unhold FH-A01', state=st)
        self.assertIn('FH-A01', ids(P.queue(manifest(), st, CFG)))
        st['ready']['FH-A01'] = False  # /hold of the first version
        self.assertNotIn('FH-A01', ids(P.queue(manifest(), st, CFG)))

    def test_status_ready_and_help(self):
        reply, _ = self.cmd('/status')
        self.assertIn('Videos: 8. Posted: 1. Can be sent: 4.', reply)
        self.assertIn('waiting for a teacher: 3 (T-B1, Q-01, Q-02)', reply)
        self.assertIn('Not needed any more', self.cmd('/ready all')[0])
        self.assertIn('/science-ok', self.cmd('/hello')[0])
        self.assertIn('for example /done FH-A02', self.cmd('/done')[0])


class LinkedInAndReport(unittest.TestCase):
    def test_tuesday_and_friday_once(self):  # 22 Dec 2026 = Tuesday
        asst, bot, _, sb, _ = make(at='2026-12-22T09:01')
        asst.run()
        self.assertIn('<pre>TEST EN 1</pre>', bot.sent()[0]['text'])
        self.assertIn('<pre>TEST FR 1</pre>', bot.sent()[0]['text'])
        a2, bot2, _, _, _ = make(state=state_of(sb), at='2026-12-22T09:16')
        a2.run()
        self.assertEqual(bot2.sent(), [])
        a3, bot3, _, sb3, _ = make(state=state_of(sb), at='2026-12-25T09:01')
        a3.run()
        self.assertIn('LI-02', bot3.sent()[0]['text'])
        a4, bot4, _, _, _ = make(state=state_of(sb3), at='2026-12-24T09:01')  # Thursday
        a4.run()
        self.assertEqual(bot4.sent(), [])

    def test_linkedin_button(self):
        asst, _, _, sb, _ = make([{'ok': True, 'result': [press(1, 'pv:l:LI-01')]}], at='2026-12-23T09:01')
        asst.run()
        self.assertIn('LI-01', state_of(sb)['posted'])

    def test_daily_report_once(self):
        st = P.new_state()
        st['offers']['2026-12-22'] = {'1300': ['FH-A01'], '1830': ['FH-A02']}
        st['posted']['FH-A01'] = '2026-12-22T13:02+01:00'
        st['linkedin']['2026-12-22'] = 'LI-01'
        st['offers']['2026-12-22']['2100'] = ['FH-A03']
        asst, bot, _, sb, _ = make(state=st, at='2026-12-22T21:31')
        asst.run()
        t = bot.sent()[0]['text']
        for part in ('13:00 video: FH-A01', 'LinkedIn: LI-01', 'posted today: FH-A01', 'the id: FH-A02, FH-A03',
                     'not marked: LI-01', '2 science videos', 'New videos left: 1, enough for about 1 day.', 'LinkedIn drafts left: 1.'):
            self.assertIn(part, t)
        a2, bot2, _, _, _ = make(state=state_of(sb), at='2026-12-22T21:46')
        a2.run()
        self.assertEqual(bot2.sent(), [])


class FrenchCaption(unittest.TestCase):
    def test_from_the_video_list(self):
        self.assertEqual(P.french({'id': 'N-01', 'caption_fr': ' Un test '}, CFG), 'Un test')
        self.assertEqual(P.french({'id': 'N-01'}, CFG), '')
        i, words = next(iter(CFG['drafts']['fr'].items()))
        self.assertEqual(P.french({'id': i, 'caption_fr': 'autre'}, CFG), words)  # drafts.json wins


class RealWords(unittest.TestCase):
    """drafts.json: the words the founder really gets."""
    D = REAL['drafts']

    def test_rules_for_minors_and_no_numbers_on_linkedin(self):
        text = ' '.join([*self.D['fr'].values(), *(d['en'] + d['fr'] for d in self.D['linkedin'])]).lower()
        for bad in ('meilleur', 'best ', '#1', 'n°1', 'last chance', 'dernière chance', 'jours avant', 'days left',
                    'tu vas rater', "you'll fail", 'kampus store'):
            self.assertNotIn(bad, text)
        for d in self.D['linkedin']:  # the only number allowed is the bac year
            self.assertNotRegex(re.sub(r'bac 2027|bac in 2027|Daily 5', '', d['en'] + d['fr']), r'[0-9]')

    def test_shape(self):
        order = self.D['order']
        self.assertEqual(len(order), len(set(order)))
        # founder, 27 Dec: mixed, one cartoon with its own sound effects, then two videos that only have our music
        new = [x for x in order if x[:3] in ('SC-', 'SA-')]  # they have their own sound and bring their own French caption
        old = [x for x in order if x not in new]
        self.assertEqual([x.startswith('T-A') for x in old], [k % 3 == 0 for k in range(36)])
        self.assertFalse(set(old) - set(self.D['fr']))
        self.assertEqual(order[:4], ['SC-101', 'T-A1', 'SC-01', 'FH-A01'])  # a new one, an old one, ...
        self.assertEqual(len(new), 82)
        li = [d['id'] for d in self.D['linkedin']]
        self.assertEqual(len(li), len(set(li)))
        for d in self.D['linkedin']:
            self.assertLess(len(P.linkedin_text(d)), 4000)  # Telegram's limit is 4096


def factory(n=30):
    return {'videos': [vid(f'V-{i:02d}', 'comedy') for i in range(n)]}


def make_factory(pages=(), man=None, state=None, at='2026-12-24T15:00'):
    return make(pages, at=at, state=state, man=man or factory())


class Week(unittest.TestCase):
    def test_three_a_day_for_seven_days_each_with_its_caption(self):
        asst, bot, masters, sb, vids = make_factory([{'ok': True, 'result': [say(1, '/week')]}])
        log = asst.run(collect_only=True)
        self.assertEqual((len(vids), log['week']), (21, 21))
        self.assertEqual(len({n for n, _ in vids}), 21)
        self.assertTrue(vids[0][0].startswith('2026-12-25_1300_'))
        self.assertTrue(vids[-1][0].startswith('2026-12-31_2100_'))
        self.assertEqual(sum('TEST CAPTION' in b['text'] for b in bot.sent()), 21)
        self.assertEqual(masters.puts, [])
        line = P.public_line(log)
        self.assertIn('weekly batch 21', line)
        self.assertNotIn('V-', line)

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

    def test_it_says_when_short(self):
        man = factory(6)
        man['videos'][0]['subject'] = 'math'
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
        asst, bot, masters, sb, vids = make()
        asst.test_send()
        self.assertEqual(vids[0][0], 'TEST_FH-A01.mp4')
        self.assertEqual(state_of(sb), P.new_state())
        self.assertIn('TEST OK', bot.sent()[-1]['text'])
        self.assertEqual(masters.puts, [])


class SharedReader(unittest.TestCase):
    def test_decisions_and_posting_in_one_read(self):
        god = mock.MagicMock()
        god.ready, god.answer.return_value = True, True
        page = {'ok': True, 'result': [press(1, 'gdq:q1:0'), press(2, 'pv:s:FH-A01:1300'), say(3, '/status')]}
        asst, bot, _, _, _ = make([page], at='2026-12-22T15:00', god=god)
        log = asst.run()
        god.answer.assert_called_once_with('q1', 0, 42)
        self.assertEqual(log['updates']['done'], 3)
        self.assertIn(('getUpdates', {'offset': 4, 'timeout': 0}), bot.calls)  # one confirmation for all

    def test_decision_without_god_mode_stays_queued(self):
        page = {'ok': True, 'result': [press(5, 'pv:s:FH-A01:1300'), press(6, 'gdq:q1:0'), press(7, 'pv:p:FH-A02:1300')]}
        asst, bot, _, sb, _ = make([page], at='2026-12-22T15:00', god=None)
        log = asst.run()
        self.assertEqual((log['updates']['done'], log['updates']['retry']), (1, 1))
        self.assertIn(('getUpdates', {'offset': 6, 'timeout': 0}), bot.calls)  # 6 and 7 stay for the next run
        self.assertNotIn('FH-A02', state_of(sb)['posted'])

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
            self.assertIn('1 draft(s) would be sent', text)
            self.assertNotIn('FH-A01', text)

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
            text = wf.read_text(encoding='utf-8')
            self.assertIn('pipefail', text)
            other = (wf.parent / 'telegram_daily.yml').read_text(encoding='utf-8')  # the job that wakes this one
            self.assertIn('workflows: ["' + re.search(r'^name: (.+)$', other, re.M).group(1).strip() + '"]', text)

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
