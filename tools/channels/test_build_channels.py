"""Tests for the channel post builder on a small made-up CDN (no network).

  python -m unittest discover -s tools/channels -p "test_*.py"
"""
import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'daily5'))
import build_channels as b  # noqa: E402


def _cdn(root: Path) -> dict:
    """SE: svt / math / phys + one mix_only module (philosophy). Each: 1 lesson with 12 quiz questions and 6 cards,
    one duel pool listing them."""
    mods = []
    for mid, subj, mix in ((9001, 'svt', False), (9002, 'math', False), (9003, 'phys', False), (9006, 'philo', True)):
        qs, cards, entries = [], [], []
        for i in range(12):
            qid = mid * 100 + i
            qs.append({'id': qid, 'correct_index': 0, 'i18n': {
                'ar': {'prompt': f'سؤال رقم {qid}؟', 'options': ['أ', 'ب', 'ج'], 'explanation': f'الشرح الكامل للسؤال {qid}'},
                'en': {'prompt': f'Question {qid}?', 'options': ['a', 'b', 'c'], 'explanation': f'Full explanation {qid}'}}})
            entries.append({'id': f'q:{qid}', 'src': 'quiz', 'lesson_id': mid, 'question_id': qid, 'kind': 'concept',
                            'level': 2, 'correct': 0, 'duel_ok': True, 'chapter_ref': f'chapter_0{1 + i % 3}',
                            **({'bac': 2023} if i == 1 else {})})
        for i in range(6):
            cid = mid * 10 + i
            cards.append({'id': cid, 'i18n': {'ar': {'front': f'ما هو المفهوم {cid}؟', 'back': f'الجواب {cid}\nشرح'},
                                              'en': {'front': f'What is concept {cid}?', 'back': f'Answer {cid}\nwhy'}}})
        for i in range(6):
            cid = mid * 10 + i
            others = [mid * 10 + (i + 1) % 6, mid * 10 + (i + 2) % 6]
            entries.append({'id': f'c:{cid}', 'src': 'card', 'card_id': cid, 'option_cards': [cid] + others,
                            'kind': 'recall', 'level': 1, 'correct': 0, 'duel_ok': True, 'chapter_ref': 'chapter_01'})
        lesson_path, pool_path = f'v1/b/l{mid}.json', f'v1/b/p{mid}.json'
        man_path = f'v1/m/{mid}/manifest.json'
        files = {
            lesson_path: {'questions': qs, 'cards': cards, 'titles': {'ar': f'درس {mid}', 'en': f'Lesson {mid}'}},
            pool_path: {'schema': 1, 'entries': entries},
            man_path: {'lessons': [{'id': mid, 'path': lesson_path, 'titles': ['ar', 'en'], 'position': 1,
                                    'unit': {'number': 1, 'ref': 'chapter_01', 'title': {'ar': 'وحدة', 'en': 'Unit'}}}],
                       'extras': {'path': 'v1/b/none.json'}, 'duels': [{'chapter_ref': 'chapter_01', 'path': pool_path}]},
        }
        for path, data in files.items():
            f = root / path
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_text(json.dumps(data, ensure_ascii=False), encoding='utf-8')
        mods.append({'module_id': mid, 'subject': subj, 'coef': 2, 'cdn_path': man_path, 'mix_only': mix})
    return {'streams': {'se': mods}}


class BuildChannelsTest(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.cdn = self.tmp / 'cdn'
        (self.tmp / 's.json').write_text(json.dumps(_cdn(self.cdn)), encoding='utf-8')
        self.manual = self.tmp / 'manual.json'
        self.manual.write_text(json.dumps({'posts': [
            {'channel': 'official', 'id': 'o1', 'type': 'simple', 'at': '2026-12-15T10:00:00+01:00',
             'concept': {'ar': 'مرحبا', 'en': 'Welcome'}, 'text': {'ar': 'نص', 'en': 'Text'}},
            {'channel': 'official', 'id': 'o2', 'type': 'advert', 'at': '2026-12-15T10:00:00+01:00'},
            {'channel': 'official', 'id': 'o3', 'type': 'simple', 'at': '2027-05-01T10:00:00+01:00'},
        ]}), encoding='utf-8')

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def run_build(self, out):
        b.main(['--sources-json', str(self.tmp / 's.json'), '--local-cdn', str(self.cdn),
                '--manual-json', str(self.manual), '--out', str(out), '--start', '2026-12-14'])
        index = json.loads((out / 'v1/channels/index.json').read_text(encoding='utf-8'))
        feeds = {c['id']: json.loads((out / f'v1/channels/{c["id"]}/feed.json').read_text(encoding='utf-8'))['posts']
                 for c in index['channels']}
        return index, feeds

    def test_channels_and_daily_posts(self):
        index, feeds = self.run_build(self.tmp / 'o1')
        ids = [c['id'] for c in index['channels']]
        self.assertEqual(ids, ['official', 'countdown', 'se-maths', 'se-physics', 'se-svt'])  # no philosophy channel
        posts = feeds['se-physics']
        self.assertEqual(len(posts), (b.BACK_DAYS + b.AHEAD_DAYS + 1) * 4)
        day = [p for p in posts if p['at'].startswith('2026-12-14')]
        self.assertEqual([p['type'] for p in day], ['poll', 'lesson', 'simple', 'reveal'])
        poll, reveal = day[0], day[3]
        self.assertEqual(reveal['poll_id'], poll['id'])
        self.assertEqual(reveal['answer'], poll['options'][poll['correct']])
        self.assertEqual(day[1]['title'], {'ar': 'درس 9003', 'en': 'Lesson 9003'})
        self.assertEqual([p['at'] for p in posts], sorted(p['at'] for p in posts))

    def test_same_input_same_posts_and_founder_posts(self):
        _, a = self.run_build(self.tmp / 'o2')
        _, c = self.run_build(self.tmp / 'o3')
        self.assertEqual(a, c)
        self.assertEqual([p['id'] for p in a['official']], ['o1'])  # unknown type and out-of-window dropped
        self.assertEqual(a['countdown'], [])

    def test_tm_gets_its_physics_channel_and_note_posts_pass(self):
        s = json.loads((self.tmp / 's.json').read_text(encoding='utf-8'))
        s['streams']['mtm'] = [m for m in s['streams']['se'] if m['subject'] == 'phys']
        (self.tmp / 's.json').write_text(json.dumps(s), encoding='utf-8')
        self.manual.write_text(json.dumps({'posts': [
            {'channel': 'countdown', 'id': 'cd1', 'type': 'note', 'at': '2026-12-20T09:00:00+01:00',
             'title': {'ar': 'عنوان', 'en': 'Title'}, 'text': {'ar': 'نص', 'en': 'Text'}}]}), encoding='utf-8')
        index, feeds = self.run_build(self.tmp / 'o5')
        tm = [c for c in index['channels'] if c.get('stream') == 'mtm']
        self.assertEqual([c['id'] for c in tm], ['mtm-physics'])
        self.assertEqual(tm[0]['name']['en'], 'Physical sciences · Technical mathematics')
        self.assertTrue(feeds['mtm-physics'])
        self.assertEqual([p['id'] for p in feeds['countdown']], ['cd1'])

    def test_polls_change_day_to_day_without_quick_repeats(self):
        _, f = self.run_build(self.tmp / 'o4')
        sources = [p['source'] for p in f['se-maths'] if p['type'] == 'poll']
        self.assertEqual(len(set(sources[:12])), 12)  # 12 eligible questions: all used before any repeat


if __name__ == '__main__':
    unittest.main()


class FounderPostsTest(unittest.TestCase):
    def test_posts_are_complete_and_honest(self):
        import make_founder_posts as m
        d = m.build(m.BAC_PROVISIONAL, False)
        ids = [p['id'] for p in d['posts']]
        self.assertEqual(len(ids), len(set(ids)))
        for p in d['posts']:
            self.assertEqual(p['type'], 'note')
            for key in ('title', 'text'):
                self.assertEqual(set(p[key]), {'ar', 'fr', 'en'})
                self.assertTrue(all(v.strip() for v in p[key].values()))
        cd = [p for p in d['posts'] if p['channel'] == 'countdown']
        self.assertTrue(all(m.NOT_CONFIRMED['en'] in p['text']['en'] for p in cd))  # says the date is not official
        self.assertTrue(all(p['title']['en'].startswith('About ') for p in cd))
        self.assertEqual(cd[-1]['title']['en'], 'About 1 week to the bac')
        self.assertTrue(all(p['at'] < m.BAC_PROVISIONAL for p in cd))
        # confirmed date -> exact days, no "not announced" line
        c = [p for p in m.build('2027-06-13T08:30:00+01:00', True)['posts'] if p['channel'] == 'countdown']
        self.assertTrue(c[0]['title']['en'].endswith('days to the bac'))
        self.assertNotIn(m.NOT_CONFIRMED['en'], c[0]['text']['en'])

    def test_pinned_posts_stay_after_7_days(self):
        posts = [{'channel': 'official', 'id': 'w', 'type': 'note', 'pinned': True, 'at': '2026-12-05T10:00:00+01:00'},
                 {'channel': 'official', 'id': 'old', 'type': 'note', 'at': '2026-12-05T10:00:00+01:00'}]
        import datetime as dt
        out = b.manual_posts({'posts': posts}, 'official', dt.date(2027, 1, 10), dt.date(2027, 2, 10))
        self.assertEqual([p['id'] for p in out], ['w'])
