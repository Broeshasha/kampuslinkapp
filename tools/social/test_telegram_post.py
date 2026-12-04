"""Tests for the Telegram post builder (no network, no token).

  python -m unittest discover -s tools/social -p "test_*.py"
"""
import datetime as dt
import unittest

import telegram_post as t


def _items(n, prefix='q'):
    return [{'id': f'{prefix}:{i}', 'subject': 'phys', 'prompt': f'سؤال {i}',
             'options': ['أ', 'ب', 'ج'], 'correct': 0, 'explanation': 'شرح قصير هنا', 'bac': None}
            for i in range(n)]


class TelegramTest(unittest.TestCase):
    def test_plain_math(self):
        self.assertEqual(t.plain_math(r'\(\tau = R\cdot C\)'), 'τ = R·C')
        self.assertEqual(t.plain_math(r'\(\frac{1}{2}\)'), '(1)/(2)')
        self.assertEqual(t.plain_math(r'\(x^{2}\)'), 'x²')
        self.assertIsNone(t.plain_math(r'\(\int_0^1 f\)'))  # leftover -> skipped
        self.assertIsNone(t.plain_math('e^{a+b}'))

    def test_no_repeat_within_42_days_and_deterministic(self):
        streams = {'se': _items(300)}
        seen = {}
        start = dt.date(2026, 12, 1)
        for k in range(120):
            day = start + dt.timedelta(days=k)
            _, item = t.pick_for(day, streams)
            if item['id'] in seen:
                self.assertGreater((day - seen[item['id']]).days, 42)
            seen[item['id']] = day
            self.assertEqual(t.pick_for(day, streams)[1], item)  # same day = same post

    def test_streams_alternate(self):
        streams = {'se': _items(100, 'se'), 'm': _items(100, 'm')}
        a = t.pick_for(dt.date(2026, 12, 1), streams)[0]
        b = t.pick_for(dt.date(2026, 12, 2), streams)[0]
        self.assertNotEqual(a, b)

    def test_poll_payload_fits_telegram(self):
        stream, item = t.pick_for(dt.date(2026, 12, 1), {'se': _items(60)})
        p = t.poll_payload(stream, dict(item, bac=2023), '@test')
        self.assertLessEqual(len(p['question']), 300)
        self.assertEqual(p['type'], 'quiz')
        self.assertTrue(p['is_anonymous'])
        self.assertIn('بكالوريا 2023', p['question'])
        self.assertTrue(0 <= p['correct_option_id'] < len(p['options']))
        self.assertEqual(p['options'][p['correct_option_id']]['text'], 'أ')  # right answer kept
        no_year = t.poll_payload(stream, item, '@test')
        self.assertNotIn('بكالوريا', no_year['question'])

    def test_too_long_question_is_refused(self):
        item = dict(_items(1)[0], prompt='س' * 400)
        with self.assertRaises(ValueError):
            t.poll_payload('se', item, '@test')

    def test_channel_forms(self):
        for raw in ('@fhemt', 'fhemt', ' fhemt' + chr(10), 't.me/fhemt', 'https://t.me/fhemt/'):
            self.assertEqual(t.normalize_channel(raw), '@fhemt', raw)
        self.assertEqual(t.normalize_channel('-1001234567890'), '-1001234567890')

    WED, SUN, MON = dt.date(2026, 12, 2), dt.date(2026, 12, 6), dt.date(2026, 12, 7)

    def test_solution_reply_and_link_only_on_sunday(self):
        p = t.solution_payload('شرح قصير هنا', '@test', 10, self.MON)
        self.assertEqual(p['text'], 'شرح قصير هنا')  # unchanged, no link on Monday
        self.assertEqual(p['reply_parameters']['message_id'], 10)
        self.assertFalse(p['reply_parameters']['allow_sending_without_reply'])
        sun = t.solution_payload('شرح قصير هنا', '@test', 10, self.SUN)['text']
        self.assertTrue(sun.startswith('شرح قصير هنا\n\n'))
        self.assertIn('com.kampuslink.kampuslink', sun)

    def test_card_of_the_day_has_no_link(self):
        card = {'id': 'c:1', 'subject': 'svt', 'front': 'ما هو الإنزيم؟', 'back': 'وسيط حيوي بروتيني\nيسرّع التفاعل'}
        for d in (self.MON, self.WED, self.SUN):
            p = t.card_payload('se', card, '@test')
            self.assertTrue(p['text'].startswith('بطاقة اليوم · علوم الطبيعة والحياة · علوم تجريبية'))
            self.assertIn('ما هو الإنزيم؟', p['text'])
            self.assertIn('وسيط حيوي بروتيني\nيسرّع التفاعل', p['text'])
            self.assertNotIn('http', p['text'])

    def test_card_pick_no_repeat_and_alternates(self):
        cards = {'se': [{'id': f'se:{i}', 'subject': 'svt', 'front': 'f', 'back': 'b'} for i in range(60)],
                 'm': [{'id': f'm:{i}', 'subject': 'math', 'front': 'f', 'back': 'b'} for i in range(60)]}
        seen = {}
        for k in range(90):
            day = self.MON + dt.timedelta(days=k)
            stream, item = t.pick_for(day, cards, salt='telegram-card')
            self.assertEqual(stream, t.pick_for(day, {'se': _items(60), 'm': _items(60)})[0])  # same as the poll
            if item['id'] in seen:
                self.assertGreater((day - seen[item['id']]).days, 42)
            seen[item['id']] = day

    def test_only_science_subjects(self):
        class P:  # shared subjects (philosophy, history-geography...) never reach the channel
            pool = {'philo': [{'id': 'x', 'src': 'card', 'card_id': 1, 'kind': 'recall'}],
                    'hg': [{'id': 'y', 'src': 'quiz', 'kind': 'concept'}]}
            manifests, fetch = {}, None
        self.assertEqual(t.eligible_cards(P()), [])
        self.assertEqual(t.eligible(P()), [])

    def test_plain_lines(self):
        self.assertEqual(t.plain_lines('سطر 1\n\\(x^{2}\\)'), 'سطر 1\nx²')
        self.assertIsNone(t.plain_lines('\\(\\int_0^1 f\\)'))

    def test_link_only_on_sunday_solution_and_rotates(self):
        lines = {t.link_line(self.SUN + dt.timedelta(weeks=w), 'solution') for w in range(5)}
        self.assertEqual(len(lines), len(t.LINK_LINES))
        links_per_week = sum(t.link_line(self.MON + dt.timedelta(days=k), kind) is not None
                             for k in range(7) for kind in ('poll', 'card', 'solution'))
        self.assertEqual(links_per_week, 1)
        self.assertIsNone(t.link_line(self.WED, 'card'))

    def test_due_slot_windows(self):
        hm = lambda h, m: h * 60 + m  # noqa: E731
        self.assertIsNone(t.due_slot(hm(12, 59), {}))
        self.assertEqual(t.due_slot(hm(13, 0), {}), 'poll')
        self.assertEqual(t.due_slot(hm(17, 59), {}), 'poll')  # late cron: catch-up
        self.assertIsNone(t.due_slot(hm(13, 30), {'poll': {}}))  # never twice
        self.assertIsNone(t.due_slot(hm(18, 0), {}))  # poll window passed: skipped
        self.assertEqual(t.due_slot(hm(20, 0), {}), 'card')
        self.assertEqual(t.due_slot(hm(21, 29), {}), 'card')
        self.assertEqual(t.due_slot(hm(21, 30), {'card': {}}), 'solution')
        self.assertIsNone(t.due_slot(hm(22, 0), {}))  # nothing after 22:00
        self.assertIsNone(t.due_slot(hm(6, 0), {}))


    def test_long_solution_points_to_2130(self):
        item = dict(_items(1)[0], explanation='ش' * 350)
        p = t.poll_payload('se', item, '@test')
        self.assertEqual(p['explanation'], t.SOLUTION_LATER)


class AutoRunTest(unittest.TestCase):
    """main() in auto mode, with send() and the question picker faked."""

    def setUp(self):
        import tempfile
        self.tmp = tempfile.TemporaryDirectory()
        self.sent = []
        self.msg = 100
        self._saved = t.send, t.build_poll, t.build_card

        def fake_send(method, payload):
            self.msg += 1
            self.sent.append((method, payload))
            return {'message_id': self.msg}

        def fake_build(args, day, channel):
            item = dict(_items(1)[0], explanation='الحل الكامل هنا')
            return t.poll_payload('se', item, channel), item

        def fake_card(args, day, channel):
            item = {'id': 'c:1', 'subject': 'phys', 'front': 'ما هي الدورة؟', 'back': 'زمن اهتزازة كاملة'}
            return t.card_payload('se', item, channel), item
        t.send, t.build_poll, t.build_card = fake_send, fake_build, fake_card

    def tearDown(self):
        t.send, t.build_poll, t.build_card = self._saved
        self.tmp.cleanup()

    def run_at(self, when, *extra):
        return t.main(['--now', when, '--state-dir', self.tmp.name, *extra])

    def test_a_full_day_with_late_and_repeated_runs(self):
        for when in ('2026-12-07T09:02', '2026-12-07T13:47', '2026-12-07T14:02', '2026-12-07T17:47',
                     '2026-12-07T20:17', '2026-12-07T20:32', '2026-12-07T21:47', '2026-12-07T21:59',
                     '2026-12-07T22:05'):
            self.assertEqual(self.run_at(when), 0, when)
        self.assertEqual([m for m, _ in self.sent], ['sendPoll', 'sendMessage', 'sendMessage'])
        sol = self.sent[2][1]
        self.assertEqual(sol['reply_parameters']['message_id'], 101)  # reply to the poll
        self.assertEqual(sol['text'], 'الحل الكامل هنا')  # Monday: no link
        self.assertTrue(self.sent[1][1]['text'].startswith('بطاقة اليوم'))
        self.assertNotIn('play.google', self.sent[1][1]['text'])

    def test_missed_poll_alarm_once_and_no_solution(self):
        self.assertEqual(self.run_at('2026-12-07T18:02'), 1)  # red once (email)
        self.assertEqual(self.run_at('2026-12-07T18:17'), 0)  # then quiet
        self.assertEqual(self.run_at('2026-12-07T20:02'), 0)  # card still goes out
        self.assertEqual(self.run_at('2026-12-07T21:32'), 0)  # solution skipped
        self.assertEqual([m for m, _ in self.sent], ['sendMessage'])

    def test_dry_run_sends_and_saves_nothing(self):
        import os
        self.assertEqual(self.run_at('2026-12-07T13:05', '--dry-run'), 0)
        self.assertEqual(self.sent, [])
        self.assertFalse(os.path.exists(os.path.join(self.tmp.name, 'sent.json')))

    def test_by_hand_still_once_a_day(self):
        self.assertEqual(self.run_at('2026-12-07T10:00', '--kind', 'card'), 0)
        with self.assertRaises(SystemExit):
            self.run_at('2026-12-07T20:05', '--kind', 'card')
        self.assertEqual(self.run_at('2026-12-07T20:05'), 1)  # auto: already sent (red only for the missing poll)
        self.assertEqual(len(self.sent), 1)

    def test_failed_send_records_nothing(self):
        def boom(method, payload):
            raise SystemExit('Telegram refused')
        t.send = boom
        with self.assertRaises(SystemExit):
            self.run_at('2026-12-07T13:02')
        t.send = lambda m, p: {'message_id': 7}
        self.assertEqual(self.run_at('2026-12-07T13:17'), 0)  # next run catches up


if __name__ == '__main__':
    unittest.main()
