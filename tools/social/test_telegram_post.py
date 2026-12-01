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

    def test_solution_reply(self):
        stream, item = t.pick_for(dt.date(2026, 12, 1), {'se': _items(60)})
        p = t.solution_payload(item, '@test', 10)
        self.assertTrue(p['text'].startswith(item['explanation']))  # unchanged
        self.assertIn('أسئلة أخرى مثل هذا في التطبيق', p['text'])
        self.assertIn('com.kampuslink.kampuslink', p['text'])
        self.assertEqual(p['reply_parameters']['message_id'], 10)
        self.assertFalse(p['reply_parameters']['allow_sending_without_reply'])

    def test_long_solution_points_to_2130(self):
        item = dict(_items(1)[0], explanation='ش' * 350)
        p = t.poll_payload('se', item, '@test')
        self.assertEqual(p['explanation'], t.SOLUTION_LATER)

    def test_solution_needs_the_saved_poll(self):
        import tempfile
        with tempfile.TemporaryDirectory() as d:
            with self.assertRaises(SystemExit):  # no state file, no --reply-to
                t.main(['--kind', 'solution', '--dry-run', '--day', '2026-12-01', '--state-dir', d,
                        '--sources-json', 'missing.json'])

    def test_session_message(self):
        p = t.session_payload('@test')
        self.assertIn('حصة المراجعة الآن', p['text'])
        self.assertIn('com.kampuslink.kampuslink', p['text'])


if __name__ == '__main__':
    unittest.main()
