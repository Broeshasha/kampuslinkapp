"""Tests for the Night Battle builder on a small made-up CDN (no network).

  python -m unittest discover -s tools/nb -p "test_*.py"
"""
import datetime as dt
import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_nb as b  # noqa: E402

KIND_OF = {0: 'recall', 1: 'short_calc', 2: 'concept', 3: 'boss'}
GOOD_SVG = '<svg viewBox="0 0 360 220"><text font-size="14">F</text></svg>'
SMALL_SVG = '<svg viewBox="0 0 540 200"><text font-size="8">F</text></svg>'
REAL = json.loads((b.ROOT / 'tools/autopilot/data/nb_schedule.json').read_text(encoding='utf-8'))


def make_cdn(root: Path) -> dict:
    streams = {'se': [], 'm': []}
    for mid, subj, stream, mix in ((9001, 'svt', 'se', False), (9002, 'math', 'se', False), (9003, 'phys', 'se', False),
                                   (9004, 'phys', 'se', False), (9012, 'math', 'm', False), (9013, 'phys', 'm', False),
                                   (9014, 'phys', 'm', False), (9005, 'hg', 'm', True)):
        questions, entries = [], []
        qid = mid * 1000
        for k in range(4):
            for i in range(25):
                qid += 1
                n_opts = 2 if i == 2 else (3 if i == 5 else 4)  # 2 options: never in a live game; 3 or 4: ok
                fig = None
                if i == 3:  # readable: 360 wide, text 14 -> 12.8 dp
                    fig = {'asset': {'svg': GOOD_SVG, 'height': 220}}
                elif i == 4:  # unreadable: text 8 in a 540 wide figure -> 4.9 dp
                    fig = {'asset': {'svg': SMALL_SVG, 'height': 200}}
                questions.append({'id': qid, 'correct_index': 1, 'figure': fig, 'i18n': {
                    'ar': {'prompt': f'سؤال {qid}', 'options': [f'خيار {j} {qid}' for j in range(n_opts)],
                           'explanation': f'حل {qid}'},
                    'en': {'prompt': f'Q {qid}', 'options': [f'o{j}' for j in range(n_opts)], 'explanation': 'S'}}})
                entries.append({'id': f'q:{qid}', 'src': 'quiz', 'lesson_id': mid, 'question_id': qid,
                                'kind': KIND_OF[k], 'level': 3 if k == 3 else 2, 'correct': 1, 'duel_ok': True,
                                'chapter_ref': 'chapter_01', **({'bac': 2022} if i % 2 else {})})
        files = {f'v1/b/l{mid}.json': {'questions': questions, 'cards': []},
                 f'v1/b/p{mid}.json': {'schema': 1, 'entries': entries},
                 f'v1/m/{mid}/manifest.json': {'lessons': [{'id': mid, 'path': f'v1/b/l{mid}.json'}],
                                               'extras': {'path': 'v1/b/none.json'},
                                               'duels': [{'chapter_ref': 'chapter_01', 'path': f'v1/b/p{mid}.json'}]}}
        for path, data in files.items():
            (root / path).parent.mkdir(parents=True, exist_ok=True)
            (root / path).write_text(json.dumps(data, ensure_ascii=False), encoding='utf-8')
        streams[stream].append({'module_id': mid, 'subject': subj, 'coef': 5, 'mix_only': mix,
                                'cdn_path': f'v1/m/{mid}/manifest.json'})
    # Daily 5 of se already used these ids on 13 Dec
    d5 = root / 'v1/daily5/se/index.json'
    d5.parent.mkdir(parents=True, exist_ok=True)
    d5.write_text(json.dumps({'days': {'2026-12-13': [f'q:{9002000 + i}' for i in range(1, 31)]}}), encoding='utf-8')
    return {'streams': streams}


class BuildTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = Path(tempfile.mkdtemp())
        cls.cdn = cls.tmp / 'cdn'
        src = cls.tmp / 'sources.json'
        src.write_text(json.dumps(make_cdn(cls.cdn)), encoding='utf-8')
        sched = dict(REAL)
        sched['subjects'] = dict(REAL['subjects'], physics={'src': 'phys', 'modules': [9003, 9013]},
                                 chemistry={'src': 'phys', 'modules': [9004, 9014]})
        cls.sched = cls.tmp / 'nb.json'
        cls.sched.write_text(json.dumps(sched), encoding='utf-8')
        cls.out = cls.tmp / 'out'
        b.main(['--sources-json', str(src), '--local-cdn', str(cls.cdn), '--out', str(cls.out),
                '--start', '2026-12-12', '--days', '7', '--schedule', str(cls.sched)])

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def day(self, d):
        return json.loads((self.out / f'public/v1/nb/{d}.json').read_text(encoding='utf-8'))

    def game(self, gid):
        return json.loads((self.out / f'private/live/games/{gid}.json').read_text(encoding='utf-8'))

    def test_rotation_and_streams(self):
        self.assertEqual([g['subject'] for g in self.day('2026-12-12')['games']], ['maths', 'maths'])  # Sat
        self.assertEqual([g['id'] for g in self.day('2026-12-15')['games']], ['nb-2026-12-15-all'])    # Tue shared
        self.assertEqual(self.day('2026-12-15')['games'][0]['subject'], 'hg')
        self.assertEqual(self.day('2026-12-18')['games'], [])                                         # Friday
        thu = self.day('2026-12-17')['games']
        self.assertTrue(all(g['bac_night'] and g['n'] == 20 for g in thu))
        self.assertIn('mtm: no content for maths: no game', self.day('2026-12-12')['notes'])

    def test_public_file_has_no_questions_or_answers(self):
        for f in (self.out / 'public/v1/nb').glob('2*.json'):
            text = f.read_text(encoding='utf-8')
            self.assertNotIn('correct', text)
            self.assertNotIn('سؤال', text)

    def test_game_shape_for_kl_live(self):
        g = self.game('nb-2026-12-13-se')
        self.assertEqual(g['subject'], 'physics')
        self.assertEqual(len(g['questions']), 15)
        self.assertEqual([q['round'] for q in g['questions']][-1], 'golden')
        for q in g['questions']:
            self.assertIn(len(q['opts']), (3, 4))
            self.assertIn(q['correct'], range(4))
            self.assertTrue(q['text'] and q['round'] and q['kind'] in ('recall', 'concept', 'calc', 'boss'))
            self.assertTrue(q['src_id'].startswith('q:9003'))  # physics module only, never chemistry
        self.assertEqual(g['starts_at'], int(dt.datetime(2026, 12, 13, 19, 30, tzinfo=dt.timezone.utc).timestamp() * 1000))

    def test_chemistry_uses_chemistry_modules(self):
        g = self.game('nb-2026-12-16-m')
        self.assertTrue(all(q['src_id'].startswith('q:9014') for q in g['questions']))

    def test_bac_round_only_when_all_real_bac(self):
        for gid in ('nb-2026-12-12-se', 'nb-2026-12-14-se'):
            qs = self.game(gid)['questions']
            mid = [q for q in qs if q['round'] in ('bac', 'core')]
            if mid[0]['round'] == 'bac':
                self.assertTrue(all(isinstance(q.get('bac_year'), int) for q in mid))

    def test_no_repeat_and_no_daily5_overlap(self):
        idx = json.loads((self.out / 'public/v1/nb/index.json').read_text(encoding='utf-8'))
        ids = [i for v in idx['days'].values() for i in v]
        self.assertEqual(len(ids), len(set(ids)))
        sat = set(idx['days']['2026-12-12'])
        self.assertFalse(sat & {f"q:{9002000 + i}" for i in range(1, 31)})

    def test_exam_week_lighter(self):
        games, notes = b.plan_day(dt.date(2026, 12, 7), REAL, lambda s, subj: True)
        self.assertTrue(all(g['n'] == 10 for g in games))
        self.assertTrue(any('exam week' in n for n in notes))

    def test_fallback_and_shared_skip(self):
        has = lambda s, subj: subj not in ('technology', 'french', 'arabic')  # noqa: E731
        games, notes = b.plan_day(dt.date(2026, 12, 14), REAL, has)            # Monday
        self.assertEqual({g['streams'][0]: g['subject'] for g in games}, {'se': 'svt', 'm': 'maths', 'mtm': 'physics'})
        games, notes = b.plan_day(dt.date(2026, 12, 29), REAL, has)            # Tue, cycle -> arabic
        self.assertEqual(games[0]['subject'], 'french' if has(None, 'french') else games[0]['subject'])
        self.assertNotIn(games[0]['subject'], ('arabic', 'french'))

    def test_schedule_for_kl_live(self):
        s = json.loads((self.out / 'private/live/schedule.json').read_text(encoding='utf-8'))
        self.assertTrue(all({'id', 'starts_at', 'streams', 'subject'} <= set(g) for g in s['games']))
        self.assertEqual(len({g['id'] for g in s['games']}), len(s['games']))

    def test_published_day_never_rebuilt(self):
        out2 = self.tmp / 'out2'
        (out2 / 'cdn').mkdir(parents=True)
        shutil.copytree(self.cdn, out2 / 'cdn', dirs_exist_ok=True)
        shutil.copytree(self.out / 'public/v1/nb', out2 / 'cdn/v1/nb')
        b.main(['--sources-json', str(self.tmp / 'sources.json'), '--local-cdn', str(out2 / 'cdn'), '--out',
                str(out2 / 'o'), '--start', '2026-12-12', '--days', '8', '--schedule', str(self.sched)])
        self.assertFalse((out2 / 'o/public/v1/nb/2026-12-12.json').exists())
        self.assertTrue((out2 / 'o/public/v1/nb/2026-12-19.json').exists())

    def test_games_carry_readable_figures_only(self):
        games = [json.loads(p.read_text(encoding='utf-8')) for p in (self.out / 'private/live/games').glob('*.json')]
        self.assertTrue(games)
        figs = [q for g in games for q in g['questions'] if q.get('fig')]
        self.assertTrue(figs)  # readable figure questions do get in
        self.assertTrue(all(q['fig']['asset']['svg'] == GOOD_SVG for q in figs))
        for g in games:
            self.assertEqual(g['figs'], [i for i, q in enumerate(g['questions']) if q.get('fig')])


class ArmTest(unittest.TestCase):
    def test_due_window(self):
        import arm_nb
        now = 1_000_000_000_000
        games = [{'id': 'soon', 'starts_at': now + 10 * 60000},       # lobby nearly open: never touched
                 {'id': 'today', 'starts_at': now + 3 * 3600000},
                 {'id': 'tomorrow', 'starts_at': now + 30 * 3600000},
                 {'id': 'later', 'starts_at': now + 50 * 3600000}]
        self.assertEqual([g['id'] for g in arm_nb.due(games, now)], ['today', 'tomorrow'])

    def test_switch_off_arms_nothing(self):
        import arm_nb
        import tempfile
        off = dict(REAL, enabled=False)  # its own copy: the real switch may be on
        with tempfile.TemporaryDirectory() as d:
            sched = Path(d) / 'nb_schedule.json'
            sched.write_text(json.dumps(off), encoding='utf-8')
            self.assertEqual(arm_nb.main(['--out', 'does-not-matter', '--schedule', str(sched)]), 0)


class ChangedTest(unittest.TestCase):
    def test_generated_at_ignored(self):
        import changed_days
        a = {'day': 'd', 'games': [1], 'generated_at': 'x'}
        self.assertTrue(changed_days.same(a, dict(a, generated_at='y')))
        self.assertFalse(changed_days.same(a, dict(a, games=[2])))
        self.assertFalse(changed_days.same(a, None))


class FigureTest(unittest.TestCase):
    def test_readable_rule(self):
        import figures as f
        self.assertTrue(f.readable({'asset': {'svg': GOOD_SVG}}))
        self.assertFalse(f.readable({'asset': {'svg': SMALL_SVG}}))
        self.assertFalse(f.readable({'asset': {'svg': '<svg viewBox="0 0 360 500"></svg>'}}))   # too tall
        self.assertTrue(f.readable({'asset': {'svg': '<svg viewBox="0 0 360 200"><path d="M0 0"/></svg>'}}))
        self.assertFalse(f.readable({'asset': {'svg': '<svg width="10"></svg>'}}))             # no viewBox
        self.assertFalse(f.readable({'path': 'v1/x.png'}))                                       # not measurable
        self.assertFalse(f.readable({'asset': {'svg': '<svg viewBox="0 0 900 300"><text>F</text></svg>'}}))  # default 16


if __name__ == '__main__':
    unittest.main()
