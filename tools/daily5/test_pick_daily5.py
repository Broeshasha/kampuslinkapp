"""Tests for the Daily 5 picker on a small made-up CDN (no network).

  python -m unittest discover -s tools/daily5 -p "test_*.py"
"""
import datetime as dt
import json
import shutil
import tempfile
import unittest
from pathlib import Path

import pick_daily5 as p

KIND_OF = {0: 'recall', 1: 'short_calc', 2: 'concept', 3: 'boss'}


def _make_cdn(root: Path, n_per_kind=60) -> dict:
    """One module per subject; each with lessons holding quiz questions and
    a duel pool listing them."""
    mods = []
    for mid, subj, coef in ((9001, 'svt', 6), (9002, 'math', 5), (9003, 'phys', 5)):
        questions, entries = [], []
        qid = mid * 1000
        for k in range(4):
            for i in range(n_per_kind):
                qid += 1
                bad = (i == 0 and k == 0)  # one broken item per module
                questions.append({
                    'id': qid, 'figure': None, 'option_figures': None, 'correct_index': 0,
                    'i18n': {
                        'ar': {'prompt': f'سؤال {qid}', 'options': ['أ', 'ب', 'ج'] if not bad else ['أ', 'أ', 'ج'],
                               'explanation': f'حل {qid}'},
                        'en': {'prompt': f'Q {qid}', 'options': ['a', 'b', 'c'], 'explanation': f'S {qid}'},
                    },
                })
                entries.append({
                    'id': f'q:{qid}', 'src': 'quiz', 'lesson_id': mid, 'question_id': qid,
                    'kind': KIND_OF[k], 'level': 3 if k == 3 else 2, 'correct': 0, 'duel_ok': True,
                    'chapter_ref': f'chapter_0{1 + i % 3}', **({'bac': 2023} if i % 10 == 1 else {}),
                })
        lesson_path = f'v1/b/lesson{mid}.json'
        pool_path = f'v1/b/pool{mid}.json'
        man_path = f'v1/m/{mid}/1-0123456789abcdef/manifest.json'
        for path, data in (
            (lesson_path, {'questions': questions, 'cards': []}),
            (pool_path, {'schema': 1, 'entries': entries}),
            (man_path, {'lessons': [{'id': mid, 'path': lesson_path, 'titles': {'ar': 'درس', 'en': 'Lesson'}}],
                        'extras': {'path': 'v1/b/none.json'},
                        'duels': [{'chapter_ref': f'chapter_0{c}', 'path': pool_path} for c in (1, 2, 3)]}),
        ):
            f = root / path
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_text(json.dumps(data, ensure_ascii=False), encoding='utf-8')
        mods.append({'module_id': mid, 'subject': subj, 'coef': coef, 'cdn_path': man_path})
    return {'streams': {'se': mods}}


class PickerTest(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.cdn = self.tmp / 'cdn'
        src = _make_cdn(self.cdn)
        # duplicate pool entries per chapter: dedupe like real pools (one per id)
        self.sources = self.tmp / 'sources.json'
        self.sources.write_text(json.dumps(src), encoding='utf-8')

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def run_picker(self, out, start='2026-12-14', days=60):
        p.main(['--sources-json', str(self.sources), '--local-cdn', str(self.cdn),
                '--out', str(out), '--start', start, '--days', str(days)])
        d = out / 'v1/daily5/se'
        return {f.stem: json.loads(f.read_text(encoding='utf-8')) for f in sorted(d.glob('2*.json'))}

    def test_missing_extra_subject_never_stops_the_run(self):
        extra = self.tmp / 'extra.json'
        gone = {'subject': 'philo', 'module_id': 9999, 'coef': 1, 'cdn_path': 'v1/none/manifest.json'}
        extra.write_text(json.dumps({'streams': {'ge': [gone]}, 'add': {'se': [gone]}}), encoding='utf-8')
        out = self.tmp / 'ox'
        p.main(['--sources-json', str(self.sources), '--local-cdn', str(self.cdn), '--out', str(out),
                '--start', '2026-12-14', '--days', '3', '--extra', str(extra)])
        self.assertEqual(len(list((out / 'v1/daily5/se').glob('2*.json'))), 3)
        self.assertFalse((out / 'v1/daily5/ge').exists())

    def test_mix_and_weekend_boss(self):
        days = self.run_picker(self.tmp / 'o1')
        self.assertEqual(len(days), 60)
        for key, doc in days.items():
            kinds = [q['kind'] for q in doc['questions']]
            self.assertEqual(len(kinds), 5, key)
            self.assertEqual(kinds.count('recall'), 2, key)
            self.assertEqual(kinds.count('short_calc'), 2, key)
            weekend = dt.date.fromisoformat(key).weekday() in (4, 5)
            self.assertEqual(kinds[-1], 'boss' if weekend else 'concept', key)

    def test_no_repeat_within_42_days(self):
        days = self.run_picker(self.tmp / 'o2')
        last = {}
        for key in sorted(days):
            day = dt.date.fromisoformat(key)
            for q in days[key]['questions']:
                if q['id'] in last:
                    self.assertGreater((day - last[q['id']]).days, 42, q['id'])
                last[q['id']] = day

    def test_max_two_per_subject_and_answers_valid(self):
        for doc in self.run_picker(self.tmp / 'o3').values():
            subj = [q['subject'] for q in doc['questions']]
            self.assertLessEqual(max(subj.count(s) for s in set(subj)), 2)
            for q in doc['questions']:
                self.assertTrue(0 <= q['correct'] < len(q['ar']['options']))
                self.assertEqual(len(q['ar']['options']), len(q['en']['options']))

    def test_deterministic_and_published_days_kept(self):
        a = self.run_picker(self.tmp / 'o4')
        b = self.run_picker(self.tmp / 'o5')
        self.assertEqual({k: v['questions'] for k, v in a.items()},
                         {k: v['questions'] for k, v in b.items()})
        # second run into the same folder a week later: old days untouched
        before = (self.tmp / 'o4/v1/daily5/se/2026-12-20.json').read_text(encoding='utf-8')
        self.run_picker(self.tmp / 'o4', start='2026-12-21', days=60)
        after = (self.tmp / 'o4/v1/daily5/se/2026-12-20.json').read_text(encoding='utf-8')
        self.assertEqual(before, after)
        self.assertTrue((self.tmp / 'o4/v1/daily5/se/2027-02-18.json').exists())

    def test_broken_items_are_swapped_and_logged(self):
        days = self.run_picker(self.tmp / 'o6')
        used = {q['id'] for d in days.values() for q in d['questions']}
        for mid in (9001, 9002, 9003):
            self.assertNotIn(f'q:{mid * 1000 + 1}', used)  # duplicate options
        report = (self.tmp / 'o6/report.md').read_text(encoding='utf-8')
        self.assertIn('options_invalid', report)

    def test_bac_year_only_when_real(self):
        for doc in self.run_picker(self.tmp / 'o7').values():
            for q in doc['questions']:
                if 'bac_year' in q:
                    self.assertEqual(q['bac_year'], 2023)

    def test_checks(self):
        ok = {'ar': {'prompt': 'س', 'options': ['أ', 'ب'], 'solution': 'ح'}, 'correct': 1}
        self.assertIsNone(p.check(ok))
        self.assertEqual(p.check(dict(ok, correct=5)), 'correct_missing')
        self.assertEqual(p.check({**ok, 'ar': {**ok['ar'], 'solution': ''}}), 'solution_missing')
        self.assertEqual(p.check({**ok, 'ar': {**ok['ar'], 'prompt': 'x' * 400}}), 'too_long')
        self.assertEqual(p.check({**ok, 'ar': {**ok['ar'], 'prompt': r'\(a+b'}}), 'math_unbalanced')
        cleaned = p.clean({'ar': {'prompt': 'فهـــم​', 'options': ['أ‌'], 'solution': 'ح'}})
        self.assertEqual(cleaned['ar']['prompt'], 'فهم')

    def test_card_answer_is_first_line(self):
        self.assertEqual(p.card_answer('8\nN = A - Z'), '8')

    def test_progression_by_month(self):
        self.assertEqual(p.allowed_chapter(dt.date(2026, 9, 10), 9), 1)
        self.assertEqual(p.allowed_chapter(dt.date(2027, 5, 10), 9), 9)
        self.assertEqual(p.allowed_chapter(dt.date(2026, 12, 15), 9), 4)

    def test_starter_file(self):
        out = self.tmp / 'o_starter'
        self.run_picker(out, days=3)
        doc = json.loads((out / 'v1/starter/se.json').read_text(encoding='utf-8'))
        qs = doc['questions']
        self.assertEqual(doc['kind'], 'first_match')
        self.assertEqual(len(qs), 5)
        self.assertEqual(len({q['id'] for q in qs}), 5)
        # one per subject first, easy kinds only, answers valid
        subjects = [q['subject'] for q in qs]
        self.assertEqual(len(set(subjects[:len(set(subjects))])), len(set(subjects)))
        for q in qs:
            self.assertIn(q['kind'], ('recall', 'concept'))
            self.assertLessEqual(q.get('level', 2), 2)
            self.assertTrue(0 <= q['correct'] < len(q['ar']['options']))
        # same picks on a second run (fixed seed)
        out2 = self.tmp / 'o_starter2'
        self.run_picker(out2, days=3)
        doc2 = json.loads((out2 / 'v1/starter/se.json').read_text(encoding='utf-8'))
        self.assertEqual([q['id'] for q in qs], [q['id'] for q in doc2['questions']])

    def test_mix_only_subject_in_daily_not_in_first_match(self):
        src = json.loads(self.sources.read_text(encoding='utf-8'))
        mix = src['streams']['se'][-1]
        mix['mix_only'] = True  # SQL 99: e.g. philosophy for M
        self.sources.write_text(json.dumps(src), encoding='utf-8')
        out = self.tmp / 'o_mix'
        days = self.run_picker(out, days=20)
        starter = json.loads((out / 'v1/starter/se.json').read_text(encoding='utf-8'))
        self.assertNotIn(mix['subject'], [q['subject'] for q in starter['questions']])
        self.assertIn(mix['subject'], [q['subject'] for d in days.values() for q in d['questions']])

    def test_quiz_items_carry_question_id(self):
        days = self.run_picker(self.tmp / 'o_qid', days=10)
        quiz = [q for d in days.values() for q in d['questions'] if str(q['id']).startswith('q')]
        for q in quiz:
            self.assertIsInstance(q.get('question_id'), int)
            # the shown right answer maps back to the source's correct_index (0 in the fake CDN)
            self.assertEqual(q['option_order'][q['correct']], 0)


if __name__ == '__main__':
    unittest.main()


class ExtraSourcesTest(unittest.TestCase):
    """founder, 26 Dec 2026: Daily 5 = every subject of the stream; TM also its technology option; GE before it opens."""

    SRC = {'streams': {'se': [{'module_id': 3001, 'subject': 'svt', 'coef': 6, 'cdn_path': 'a'}],
                       'm': [{'module_id': 3006, 'subject': 'philo', 'coef': 2, 'cdn_path': 'b'}],
                       'mtm': [{'module_id': 3012, 'subject': 'phys', 'coef': 1, 'cdn_path': 'c'}]}}

    def test_real_file(self):
        extra = json.loads(Path(p.__file__).with_name('extra_sources.json').read_text(encoding='utf-8'))
        s = p.add_extra(self.SRC, extra)['streams']
        self.assertEqual([m['module_id'] for m in s['se']], [3001, 3006])  # 3006 from the M list; subjects nobody has are left out
        self.assertIn(3015, [m['module_id'] for m in s['mtm']])
        self.assertEqual(s['mtm'][0]['coef'], 3)
        for m in (3016, 3017, 3018, 3019):
            self.assertEqual([x['module_id'] for x in s[f'mtm-{m}'] if x['subject'] == 'tech'], [m])
        self.assertNotIn('tech', [m['subject'] for m in s['mtm']])
        self.assertIn(3021, [m['module_id'] for m in s['ge']])
        self.assertEqual(len(self.SRC['streams']['se']), 1)  # the answer itself is not changed

    def test_lp_before_and_after_it_opens_never_3028(self):
        text = Path(p.__file__).with_name('extra_sources.json').read_text(encoding='utf-8')
        self.assertNotIn('3028', text)  # Islamic sciences stays unseen
        base = {'m': [{'module_id': 3005, 'subject': 'hg', 'coef': 2, 'cdn_path': 'h'}, {'module_id': 3007, 'subject': 'eng', 'coef': 2, 'cdn_path': 'e'}]}
        opened = dict(base, lp=[{'module_id': 3005, 'subject': 'hg', 'coef': 4, 'cdn_path': 'h'}, {'module_id': 3007, 'subject': 'eng', 'coef': 3, 'cdn_path': 'e'}])
        for src in (base, opened):
            lp = p.add_extra({'streams': src}, json.loads(text))['streams']['lp']
            self.assertEqual(sorted(m['module_id'] for m in lp), [3005, 3007, 3009, 3025, 3026, 3027, 3029, 3030, 3031])
            self.assertEqual({m['subject']: m['coef'] for m in lp}, {'arabic': 6, 'philo': 6, 'hg': 4, 'eng': 3, 'french': 3, 'math': 2})

    def test_french_question_has_fr_and_en(self):
        q = {'id': 5, 'correct_index': 1, 'i18n': {'fr': {'prompt': 'Q ?', 'options': ['a', 'b'], 'explanation': 'x'}, 'en': {'prompt': 'Q?', 'options': ['c', 'd'], 'explanation': 'y'}}}
        fetch = type('F', (), {'json': lambda self, path: {'questions': [q]}})()
        out = p.resolve({'src': 'quiz', 'lesson_id': 1, 'question_id': 5}, {'lessons': [{'id': 1, 'path': 'z'}]}, fetch)
        self.assertIsNone(p.check(p.clean(out)))
        self.assertNotIn('ar', out)
        item = {'correct': out['correct'], 'fr': out['fr'], 'en': out['en']}
        p.shuffle_options(item, p.random.Random(1))
        self.assertEqual((item['fr']['options'][item['correct']], item['en']['options'][item['correct']]), ('b', 'd'))

    def test_database_wins_for_ge(self):
        src = {'streams': {'ge': [{'module_id': 3021, 'subject': 'accounting', 'coef': 1, 'cdn_path': 'new'}]}}
        ge = p.add_extra(src, {'streams': {'ge': [{'module_id': 3021, 'subject': 'accounting', 'cdn_path': 'old'}]}})['streams']['ge']
        self.assertEqual([m['cdn_path'] for m in ge], ['new'])


class SupabaseKeyHeadersTest(unittest.TestCase):
    """Key migration (9 Dec): new sb_ keys in `apikey` only; legacy JWT keys also as Bearer."""

    def test_new_publishable_key_is_apikey_only(self):
        h = p.supabase_headers('sb_publishable_FAKE')
        self.assertEqual(h['apikey'], 'sb_publishable_FAKE')
        self.assertNotIn('Authorization', h)

    def test_legacy_jwt_key_also_bearer(self):
        h = p.supabase_headers('eyJFAKE.FAKE.FAKE')
        self.assertEqual(h['apikey'], 'eyJFAKE.FAKE.FAKE')
        self.assertEqual(h['Authorization'], 'Bearer eyJFAKE.FAKE.FAKE')

    def test_load_sources_sends_those_headers(self):
        import os
        from unittest import mock
        seen = []

        class _R:
            def __enter__(self): return self
            def __exit__(self, *a): return False
            def read(self): return b'{"streams": {}}'

        def fake_open(req, timeout=0):
            seen.append({k.lower(): v for k, v in req.header_items()})
            return _R()

        for key, bearer in (('sb_publishable_FAKE', False), ('eyJFAKE.FAKE.FAKE', True)):
            with mock.patch.dict(os.environ, {'SUPABASE_URL': 'https://x.test', 'SUPABASE_ANON_KEY': key}), \
                    mock.patch('urllib.request.urlopen', fake_open):
                self.assertEqual(p.load_sources(type('A', (), {'sources_json': None})()), {'streams': {}})
            self.assertEqual(seen[-1]['apikey'], key)
            self.assertEqual('authorization' in seen[-1], bearer)
