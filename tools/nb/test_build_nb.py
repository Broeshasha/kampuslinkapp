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


class RamadanTest(unittest.TestCase):
    """Ramadan: 21:45 from the Ramadan config; a published day is re-timed (same questions) when the dates move."""

    def setUp(self):
        self.saved = b.day_sim.RAMADAN
        self.tmp = Path(tempfile.mkdtemp())
        self.cdn = self.tmp / 'cdn'
        self.src = self.tmp / 'sources.json'
        self.src.write_text(json.dumps(make_cdn(self.cdn)), encoding='utf-8')
        sched = dict(REAL)
        sched['subjects'] = dict(REAL['subjects'], physics={'src': 'phys', 'modules': [9003, 9013]},
                                 chemistry={'src': 'phys', 'modules': [9004, 9014]})
        self.sched = self.tmp / 'nb.json'
        self.sched.write_text(json.dumps(sched), encoding='utf-8')

    def tearDown(self):
        b.day_sim.RAMADAN = self.saved
        shutil.rmtree(self.tmp, ignore_errors=True)

    def build(self, out, cdn, now_ms=None):
        args = ['--sources-json', str(self.src), '--local-cdn', str(cdn), '--out', str(out),
                '--start', '2027-02-06', '--days', '4', '--schedule', str(self.sched)]
        b.main(args + (['--now-ms', str(now_ms)] if now_ms is not None else []))

    @staticmethod
    def at(y, mo, d, h, mi):
        return int(dt.datetime(y, mo, d, h, mi, tzinfo=b.ALGIERS).timestamp() * 1000)

    def test_ramadan_start_and_retime(self):
        b.day_sim.RAMADAN = dict(self.saved, **{'from': '2027-02-08', 'to': '2027-03-09'})
        out = self.tmp / 'o1'
        self.build(out, self.cdn, now_ms=self.at(2027, 2, 1, 9, 0))
        day = lambda o, d: json.loads((o / f'public/v1/nb/{d}.json').read_text(encoding='utf-8'))  # noqa: E731
        self.assertTrue(all(g['starts_at'] == self.at(2027, 2, 6, 20, 30) for g in day(out, '2027-02-06')['games']))
        mon = day(out, '2027-02-08')['games']                                   # 1 Ramadan (estimate)
        self.assertTrue(mon and all(g['starts_at'] == self.at(2027, 2, 8, 21, 45) for g in mon))
        self.assertTrue(all(g['replay_until'] == g['starts_at'] + 24 * 3600000 for g in mon))
        game = json.loads((out / f'private/live/games/{mon[0]["id"]}.json').read_text(encoding='utf-8'))
        self.assertEqual(game['starts_at'], self.at(2027, 2, 8, 21, 45))
        sched = json.loads((out / 'private/live/schedule.json').read_text(encoding='utf-8'))
        self.assertIn(self.at(2027, 2, 8, 21, 45), {g['starts_at'] for g in sched['games']})

        # published; then the moon sighting moves 1 Ramadan to 9 Feb -> 8 Feb back to 20:30, 9 Feb at 21:45
        cdn2 = self.tmp / 'cdn2'
        shutil.copytree(self.cdn, cdn2)
        shutil.copytree(out / 'public/v1/nb', cdn2 / 'v1/nb')
        b.day_sim.RAMADAN = dict(self.saved, **{'from': '2027-02-09', 'to': '2027-03-10'})
        out2 = self.tmp / 'o2'
        self.build(out2, cdn2, now_ms=self.at(2027, 2, 7, 21, 0))
        mon2 = day(out2, '2027-02-08')['games']
        self.assertEqual([g['id'] for g in mon2], [g['id'] for g in mon])        # same games, same questions
        self.assertTrue(all(g['starts_at'] == self.at(2027, 2, 8, 20, 30) for g in mon2))
        self.assertIn('2027-02-08', (out2 / 'report.md').read_text(encoding='utf-8'))
        idx = json.loads((out2 / 'public/v1/nb/index.json').read_text(encoding='utf-8'))
        idx1 = json.loads((out / 'public/v1/nb/index.json').read_text(encoding='utf-8'))
        self.assertEqual(idx['days']['2027-02-08'], idx1['days']['2027-02-08'])
        sched2 = json.loads((out2 / 'private/live/schedule.json').read_text(encoding='utf-8'))
        self.assertIn(self.at(2027, 2, 8, 20, 30), {g['starts_at'] for g in sched2['games']})
        self.assertIn(self.at(2027, 2, 9, 21, 45), {g['starts_at'] for g in sched2['games']})

        # a game that starts within 15 min is never re-timed
        out3 = self.tmp / 'o3'
        b.day_sim.RAMADAN = dict(self.saved, **{'from': '2027-02-08', 'to': '2027-03-09'})
        cdn3 = self.tmp / 'cdn3'
        shutil.copytree(self.cdn, cdn3)
        shutil.copytree(out2 / 'public/v1/nb', cdn3 / 'v1/nb')
        self.build(out3, cdn3, now_ms=self.at(2027, 2, 8, 20, 20))
        self.assertFalse((out3 / 'public/v1/nb/2027-02-08.json').exists())


class ArmTest(unittest.TestCase):
    def test_rearm_only_when_the_time_moved(self):
        import arm_nb
        g = {'id': 'nb-x', 'starts_at': 2000}
        self.assertTrue(arm_nb.needs_arm({}, g))                                         # not armed
        self.assertFalse(arm_nb.needs_arm({'id': 'nb-x', 'steps': 40}, g))               # old kl-live: no starts_at
        self.assertFalse(arm_nb.needs_arm({'id': 'nb-x', 'steps': 40, 'starts_at': 2000, 'step': 0}, g))
        self.assertTrue(arm_nb.needs_arm({'id': 'nb-x', 'steps': 40, 'starts_at': 1000, 'step': 0}, g))
        self.assertFalse(arm_nb.needs_arm({'id': 'nb-x', 'steps': 40, 'starts_at': 1000, 'step': 3}, g))  # running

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


class SupabaseKeyHeadersTest(unittest.TestCase):
    """Key migration (9 Dec): new sb_ keys in `apikey` only; legacy JWT keys also as Bearer."""

    def test_both_key_kinds(self):
        self.assertEqual(b.supabase_headers('sb_publishable_FAKE'), {'apikey': 'sb_publishable_FAKE'})
        self.assertEqual(b.supabase_headers('eyJFAKE.FAKE.FAKE'),
                         {'apikey': 'eyJFAKE.FAKE.FAKE', 'authorization': 'Bearer eyJFAKE.FAKE.FAKE'})

    def test_load_ramadan_sends_those_headers(self):
        import os
        from unittest import mock
        seen = []

        class _R:
            def __enter__(self): return self
            def __exit__(self, *a): return False
            def read(self): return b'[]'

        def fake_open(req, timeout=0):
            seen.append({k.lower(): v for k, v in req.header_items()})
            return _R()

        for key, bearer in (('sb_publishable_FAKE', False), ('eyJFAKE.FAKE.FAKE', True)):
            with mock.patch.dict(os.environ, {'SUPABASE_URL': 'https://x.test', 'SUPABASE_ANON_KEY': key}), \
                    mock.patch('urllib.request.urlopen', fake_open):
                b.load_ramadan([])
            self.assertEqual(seen[-1]['apikey'], key)
            self.assertEqual('authorization' in seen[-1], bearer)
