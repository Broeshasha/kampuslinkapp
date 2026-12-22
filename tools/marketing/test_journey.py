"""Build in public: public snapshot only (whitelisted fields, "<10", off switch), chart, journey page, investor draft,
Monday decision questions (buttons; Option B answer polling: only the founder's presses, failures kept for retry)."""
import argparse
import json
import re
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import agent as A  # noqa: E402
import chart as C  # noqa: E402
import decisions as D  # noqa: E402
import journey as J  # noqa: E402
import rules as R  # noqa: E402
import site_pages as S  # noqa: E402

RAW = json.loads((HERE / 'testdata' / 'journey_snapshot.json').read_text(encoding='utf-8'))
CFG = json.loads((HERE / 'config.json').read_text(encoding='utf-8'))


class Snapshot(unittest.TestCase):
    def test_only_contract_fields_survive(self):
        snap = J.clean(RAW)
        text = json.dumps(snap)
        for leak in ('private_stuff', 'x@example.com', 'secret_field', 'not_public', '999', '_note'):
            self.assertNotIn(leak, text)
        self.assertEqual([n['id'] for n in snap['numbers']], ['weekly_active', 'lessons_done'])  # 'bad' dropped
        self.assertEqual(snap['numbers'][1]['value'], '<10')

    def test_off_and_errors_give_nothing(self):
        self.assertIsNone(J.clean({'ok': False, 'error': 'off'}))
        self.assertIsNone(J.clean(None))
        self.assertIsNone(J.clean({'numbers': []}))  # no ok:true
        self.assertEqual(J.clean({'ok': True, 'numbers': [{'id': 'a', 'value': '12'}]})['numbers'], [])  # text numbers refused

    def test_god_mode_call_and_reasons(self):
        self.assertEqual(J.GodMode(env={}).snapshot(), (None, 'JOURNEY_KEY or SUPABASE_SECRET_KEY not set'))
        env = {'SUPABASE_URL': 'https://s.example', 'SUPABASE_SECRET_KEY': 'sb_secret_x', 'JOURNEY_KEY': 'k'}
        g = J.GodMode(env=env)
        with mock.patch.object(g, '_rpc', return_value={'ok': False, 'error': 'off'}) as rpc:
            self.assertEqual(g.snapshot(), (None, 'switched off in Eagle Eye'))
            rpc.assert_called_once_with('god_journey_public', {'p_key': 'k'})

    def test_facts_cite_ids(self):
        f = J.facts(J.clean(RAW))
        self.assertIn('journey#number:weekly_active', f)
        self.assertIn('120', f['journey#number:weekly_active'])
        self.assertIn('Why: Arabic pronunciation', f['journey#decisions:0'])


class ChartAndPages(unittest.TestCase):
    def test_chart_uses_only_snapshot_values(self):
        snap = J.clean(RAW)
        svg = C.svg(snap, 3)
        self.assertIn('Building Fhemt · Week 3', svg)
        self.assertIn('>120<', svg)
        self.assertIn('&lt;10', svg)  # shown as text, never a made-up number
        self.assertNotIn('999', svg)
        self.assertEqual([p[1] for p in C.series(snap)[0]['points']], [40, 95, 120])

    def test_png_when_pillow_exists(self):
        b = C.png(J.clean(RAW), 3)
        if b is not None:
            self.assertTrue(b.startswith(b'\x89PNG'))

    def test_journey_page_grows_without_duplicates(self):
        snap = J.clean(RAW)
        t1 = S.merge_journey([], snap)
        t2 = S.merge_journey(t1, snap)
        self.assertEqual(t1, t2)
        self.assertEqual({x['kind'] for x in t1}, {'milestone', 'decision'})
        page = S.render_journey(t1, CFG)
        self.assertIn('Videos off for launch', page)
        self.assertIn('https://site.kampus-link.com/blog/journey/', page)
        evil = S.render_journey([{'kind': 'decision', 'date': 'x', 'title': '<script>x</script>'}], CFG)
        self.assertNotIn('<script>x', evil)


class Rules(unittest.TestCase):
    def ctx(self):
        return R.RuleContext.load(CFG, J.facts(J.clean(RAW)))

    def test_internal_details_rejected(self):
        for t in ('Our Supabase bill went up', 'We fixed a vulnerability in the token check', 'FSRS stability tuned'):
            codes = {p['code'] for p in R.check_item({'text': t, 'sources': ['journey#milestones:0']}, 'linkedin',
                                                     self.ctx())}
            self.assertIn('internal_detail', codes, t)

    def test_public_number_cited_passes_uncited_fails(self):
        ok = {'text': '120 students were active this week.', 'sources': ['journey#number:weekly_active']}
        self.assertNotIn('invented_number', {p['code'] for p in R.check_item(ok, 'linkedin', self.ctx())})
        bad = {'text': '500 students were active this week.', 'sources': ['journey#number:weekly_active']}
        self.assertIn('invented_number', {p['code'] for p in R.check_item(bad, 'linkedin', self.ctx())})

    def test_decision_shape(self):
        q = {'question': 'Which subject next?', 'options': ['Maths'], 'why': 'x', 'sources': ['journey#milestones:0']}
        self.assertIn('bad_field', {p['code'] for p in R.check_item(q, 'decision', self.ctx())})
        q['options'] = ['Maths', 'Physics']
        self.assertEqual(R.check_item(q, 'decision', self.ctx()), [])


class FakeBot:
    def __init__(self, pages, chat='42'):
        self.pages, self.chat, self.calls = list(pages), chat, []
        self.ready = True
        self.token = 't'

    def call(self, method, body):
        self.calls.append((method, body))
        if method == 'getUpdates':
            return self.pages.pop(0) if self.pages else {'ok': True, 'result': []}
        return {'ok': True}


def press(uid, data, who=42, mid=7):
    return {'update_id': uid, 'callback_query': {'id': f'c{uid}', 'data': data, 'from': {'id': who},
            'message': {'message_id': mid, 'text': 'Q?', 'reply_markup': {'inline_keyboard': [
                [{'text': 'Maths', 'callback_data': 'gdq:q1:0'}], [{'text': 'Physics', 'callback_data': 'gdq:q1:1'}]]}}}}


class Decisions(unittest.TestCase):
    def test_send_buttons(self):
        bot = FakeBot([])
        n = D.send_questions(bot, [{'question': 'Q?', 'options': ['Maths', 'Physics'], 'why': 'w'}], ['q1'], 3)
        self.assertEqual(n, 1)
        kb = bot.calls[0][1]['reply_markup']['inline_keyboard']
        self.assertEqual([b[0]['callback_data'] for b in kb], ['gdq:q1:0', 'gdq:q1:1'])
        self.assertTrue(all(len(b[0]['callback_data'].encode()) <= 64 for b in kb))

    def test_collect_only_founder_presses(self):
        god = mock.MagicMock()
        god.answer.return_value = True
        bot = FakeBot([{'ok': True, 'result': [press(1, 'gdq:q1:1'), press(2, 'gdq:q1:0', who=999),
                                               press(3, 'hello'), press(4, 'gdq:../x:0')]}])
        r = D.collect(bot, god)
        self.assertEqual((r['recorded'], r['ignored']), (1, 3))
        god.answer.assert_called_once_with('q1', 1, 42)
        edits = [b for m, b in bot.calls if m == 'editMessageText']
        self.assertIn('Recorded: Physics', edits[0]['text'])
        self.assertEqual(bot.calls[-1], ('getUpdates', {'offset': 5, 'timeout': 0}))  # all acknowledged

    def test_failed_answer_stays_in_the_queue(self):
        god = mock.MagicMock()
        god.answer.return_value = False
        page = {'ok': True, 'result': [press(10, 'gdq:q1:0'), press(11, 'gdq:q1:1')]}
        bot = FakeBot([page, page])
        r = D.collect(bot, god)
        self.assertEqual(r['failed'], 1)
        self.assertEqual(bot.calls[-1], ('getUpdates', {'offset': 10, 'timeout': 0}))  # 10 not acknowledged
        self.assertFalse([m for m, _ in bot.calls if m == 'editMessageText'])

    def test_webhook_conflict_is_a_note(self):
        bot = FakeBot([{'ok': False, 'code': 409, 'error': 'HTTPError'}])
        self.assertIn('webhook', D.collect(bot, mock.MagicMock())['note'])

    def test_collect_answers_without_secrets_is_quiet(self):
        self.assertEqual(A.collect_answers(env={}), 0)


class AgentWithJourney(unittest.TestCase):
    def args(self, t, **kw):
        cfg = dict(CFG, subjects=['math'])
        (t / 'c.json').write_text(json.dumps(cfg), encoding='utf-8')
        a = dict(dry_run=True, fake_ai=True, local_cdn=str(HERE / 'testdata' / 'cdn'), out=str(t / 'out'),
                 date='2026-12-21', final=False, manual=False, rebuild=False, config=str(t / 'c.json'),
                 journey_json=str(HERE / 'testdata' / 'journey_snapshot.json'), investor=True, collect_answers=False)
        a.update(kw)
        return argparse.Namespace(**a)

    def test_dry_run_with_snapshot(self):
        with tempfile.TemporaryDirectory() as t:
            t = Path(t)
            self.assertEqual(A.run(self.args(t)), 0)
            site = t / 'out' / 'site'
            self.assertTrue((site / 'blog' / 'journey' / 'index.html').exists())
            self.assertTrue((site / 'packs' / 'INVESTOR_UPDATE_2026-12.md').exists())
            self.assertTrue((site / 'packs' / 'charts' / 'building-fhemt-week-3.svg').exists())
            self.assertIn('/blog/journey/', (site / 'sitemap.xml').read_text(encoding='utf-8'))
            md = (site / 'packs' / 'PACK_2026-12-21.md').read_text(encoding='utf-8')
            self.assertIn('Building Fhemt - Week 3', md)
            self.assertIn('Monday decision questions', md)
            sent = (t / 'out' / 'PROMPTS_SENT.txt').read_text(encoding='utf-8')
            for leak in ('x@example.com', 'secret_field', '999', 'private_stuff'):
                self.assertNotIn(leak, sent)
            ids = set(re.findall(r'^\[([^\]\n]+)\]$', sent, re.M))
            self.assertTrue(all(i.startswith(('v2/brain/', 'journey#')) for i in ids), ids)

    def test_no_snapshot_skips_with_a_note(self):
        with tempfile.TemporaryDirectory() as t:
            t = Path(t)
            self.assertEqual(A.run(self.args(t, journey_json=None)), 0)
            site = t / 'out' / 'site'
            self.assertFalse((site / 'blog' / 'journey' / 'index.html').exists())
            self.assertIn('Building Fhemt part skipped: dry run', (site / 'packs' / 'PACK_2026-12-21.md').read_text(
                encoding='utf-8'))

    def test_questions_need_god_mode_and_telegram(self):
        pack = A.Pack()
        pack.items = [{'kind': 'decision', 'item': {'question': 'Q?', 'options': ['a', 'b']}, 'facts': {},
                       'problems_fixed': []}]
        with mock.patch.object(A.notify, 'send') as send:
            A.ask_decisions(pack, A.dt.date(2026, 12, 21), 3, env={})
            send.assert_not_called()  # secrets missing: skipped quietly
        env = {'SUPABASE_URL': 'u', 'SUPABASE_SECRET_KEY': 's', 'JOURNEY_KEY': 'k', 'TELEGRAM_BOT_TOKEN': 't',
               'FOUNDER_CHAT_ID': '42'}
        with mock.patch.object(J.GodMode, 'propose', return_value=['q1']) as prop, \
                mock.patch.object(D, 'send_questions', return_value=1) as sq:
            A.ask_decisions(pack, A.dt.date(2026, 12, 21), 3, env=env)
            prop.assert_called_once_with('2026-12-21', [{'question': 'Q?', 'options': ['a', 'b'], 'why': ''}])
            sq.assert_called_once()


if __name__ == '__main__':
    unittest.main()


class SecretKeyHeaders(unittest.TestCase):
    """Advisor 21 Dec: the journey functions are service_role only -> SUPABASE_SECRET_KEY, never the anon key."""

    def call(self, key):
        seen = []

        def opener(req, timeout=None):
            seen.append(req)
            resp = mock.MagicMock()
            resp.read.return_value = b'{"ok": false, "error": "off"}'
            resp.__enter__.return_value = resp
            return resp
        g = J.GodMode(env={'SUPABASE_URL': 'https://s.example/', 'SUPABASE_SECRET_KEY': key,
                           'SUPABASE_ANON_KEY': 'ANON-MUST-NOT-BE-USED', 'JOURNEY_KEY': 'jk'}, opener=opener)
        out = g.snapshot()
        return seen[0], out

    def test_new_secret_key_in_apikey_only(self):
        req, out = self.call('sb_secret_abc')
        self.assertEqual(req.get_header('Apikey'), 'sb_secret_abc')
        self.assertIsNone(req.get_header('Authorization'))
        self.assertEqual(req.full_url, 'https://s.example/rest/v1/rpc/god_journey_public')
        self.assertNotIn('sb_secret_abc', req.full_url)
        self.assertEqual(out, (None, 'switched off in Eagle Eye'))

    def test_legacy_jwt_also_as_bearer(self):
        req, _ = self.call('eyJhbGciOi.x.y')
        self.assertEqual(req.get_header('Authorization'), 'Bearer eyJhbGciOi.x.y')

    def test_anon_key_alone_is_not_enough(self):
        g = J.GodMode(env={'SUPABASE_URL': 'u', 'SUPABASE_ANON_KEY': 'a', 'JOURNEY_KEY': 'k'})
        self.assertFalse(g.ready)

    def test_errors_never_contain_the_keys(self):
        def boom(req, timeout=None):
            raise OSError('sb_secret_abc jk')  # even if a library put the key in its message
        g = J.GodMode(env={'SUPABASE_URL': 'u', 'SUPABASE_SECRET_KEY': 'sb_secret_abc', 'JOURNEY_KEY': 'jk'}, opener=boom)
        with self.assertRaises(J.JourneyError) as e:
            g.snapshot()
        self.assertNotIn('sb_secret_abc', str(e.exception))
        self.assertNotIn('jk', str(e.exception).replace('god_journey_public', ''))


class PacksNeverPublic(unittest.TestCase):
    """Advisor 21 Dec: drafts (packs/, *.md) must never be served. Every file the agent writes into the site PR is
    either a public page (blog/, sitemap.xml) or hidden by the site's .assetsignore (the same rules Cloudflare uses;
    kampus-site's CI guard tools/check_private.py checks the live config and the live 404s)."""
    PUBLIC = re.compile(r'^(blog/([a-z0-9-]+/)?(index\.html|articles\.json|journey\.json|[a-z0-9-]+\.(css|svg|png))'
                        r'|blog/journey/index\.html|sitemap\.xml)$')

    @staticmethod
    def hidden(rel, pats):
        import fnmatch
        parts = rel.split('/')
        return any(fnmatch.fnmatch(rel, p) or any(fnmatch.fnmatch(x, p) for x in parts) for p in pats)

    def test_every_written_file_is_public_page_or_hidden(self):
        pats = [p for p in S.ASSETSIGNORE.split('\n') if p]
        for p in ('packs', '*.md'):
            self.assertIn(p, pats)
        with tempfile.TemporaryDirectory() as t:
            t = Path(t)
            self.assertEqual(A.run(AgentWithJourney.args(self, t)), 0)
            site = t / 'out' / 'site'
            written = [f.relative_to(site).as_posix() for f in site.rglob('*') if f.is_file()]
            self.assertTrue(any(w.startswith('packs/') for w in written))
            for rel in written:
                if rel.startswith('packs/') or rel.endswith('.md'):
                    self.assertTrue(self.hidden(rel, pats), f'{rel} would be public')
                else:
                    self.assertRegex(rel, self.PUBLIC)
                    self.assertFalse(self.hidden(rel, pats), f'{rel} is a page but hidden')
            for f in site.rglob('*.html'):  # no public page links to a draft
                self.assertNotIn('/packs/', f.read_text(encoding='utf-8'))
            self.assertNotIn('/packs/', (site / 'sitemap.xml').read_text(encoding='utf-8'))

    def test_foundation_matches_kampus_site(self):
        self.assertEqual(S.foundation_files(CFG)['.assetsignore'].decode(), S.ASSETSIGNORE)
