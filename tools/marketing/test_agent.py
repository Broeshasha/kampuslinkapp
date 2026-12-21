"""Agent: dry run with the fake AI, redraft once / drop, quota -> "pack delayed" only on the last try, only public CDN
paths, Gemini client (429 -> fallback -> quota, key never in the URL), GitHub PR flow (never merges, cleans up)."""
import argparse
import datetime as dt
import io
import json
import sys
import tempfile
import unittest
import urllib.error
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import agent as A  # noqa: E402
import ai as ai_mod  # noqa: E402
import facts as F  # noqa: E402
import github_site as G  # noqa: E402
import rules as R  # noqa: E402

LOCAL = HERE / 'testdata' / 'cdn'


def test_config(tmp: Path) -> str:
    cfg = json.loads((HERE / 'config.json').read_text(encoding='utf-8'))
    cfg['subjects'] = ['math']
    p = tmp / 'config.json'
    p.write_text(json.dumps(cfg), encoding='utf-8')
    return str(p)


def args(tmp: Path, **kw):
    a = dict(dry_run=True, fake_ai=True, local_cdn=str(LOCAL), out=str(tmp / 'out'), date='2026-12-21', final=False,
             manual=False, rebuild=False, config=test_config(tmp))
    a.update(kw)
    return argparse.Namespace(**a)


def setup_pack(answer):
    cfg = json.loads((HERE / 'config.json').read_text(encoding='utf-8'))
    cfg['subjects'] = ['math']
    cdn = F.Cdn(cfg['cdn_base'], cfg['cdn_allowed_prefixes'], LOCAL)
    topics = F.pick_topics(cdn, cfg, dt.date(2026, 12, 21))
    fake = ai_mod.FakeAI(answer)
    pack = A.draft(fake, cfg, 'PLAYBOOK', topics, F.social_facts(cdn, topics), F.english_facts(cdn, topics), [],
                   R.RuleContext.load(cfg))
    return pack, fake


class DryRun(unittest.TestCase):
    def test_full_dry_run_with_fake_ai(self):
        with tempfile.TemporaryDirectory() as t:
            t = Path(t)
            with mock.patch.object(A.notify, 'send') as send:
                self.assertEqual(A.run(args(t)), 0)
                send.assert_not_called()  # a dry run never messages
            out = t / 'out'
            pack = (out / 'site' / 'packs' / 'PACK_2026-12-21.md').read_text(encoding='utf-8')
            self.assertIn('12 items ready, 0 flagged', pack)
            self.assertIn('NEEDS NATIVE CHECK', pack)
            entries = json.loads((out / 'site' / 'blog' / 'articles.json').read_text(encoding='utf-8'))
            self.assertEqual(len(entries), 2)
            for e in entries:
                self.assertTrue((out / 'site' / 'blog' / e['slug'] / 'index.html').exists())
            self.assertIn('/blog/', (out / 'site' / 'sitemap.xml').read_text(encoding='utf-8'))
            self.assertIn('12 items, 0 flagged', (out / 'TELEGRAM.txt').read_text(encoding='utf-8'))

    def test_only_public_facts_reach_the_ai(self):
        with tempfile.TemporaryDirectory() as t:
            t = Path(t)
            A.run(args(t))
            sent = (t / 'out' / 'PROMPTS_SENT.txt').read_text(encoding='utf-8')
            ids = set(__import__('re').findall(r'^\[([^\]\n]+)\]$', sent, __import__('re').M))
            self.assertTrue(ids)
            self.assertTrue(all(i.startswith('v2/brain/') for i in ids), ids)
            for word in ('user_id', 'email', 'supabase', 'SERVICE', 'student_id'):
                self.assertNotIn(word, sent)

    def test_cdn_refuses_other_paths(self):
        cdn = F.Cdn('https://files.kampus-link.com/', ['v2/brain/'], LOCAL)
        for bad in ('v1/m/3004/x/manifest.json', '../secrets.json', 'v2/brain/../../x', '/etc/passwd', 'v2/brain/a?x=1'):
            with self.assertRaises(F.FactsError):
                cdn.json(bad)

    def test_rotation_changes_weekly(self):
        cfg = json.loads((HERE / 'config.json').read_text(encoding='utf-8'))
        w = [F.week_index(F.monday_of(dt.date(2026, 12, 21) + dt.timedelta(days=7 * i)), cfg['rotation_start'])
             for i in range(3)]
        self.assertEqual(w, [0, 1, 2])
        kinds = [cfg['article_kinds'][(x) % 3] for x in w]
        self.assertEqual(len(set(kinds)), 3)


class RedraftAndDrop(unittest.TestCase):
    def test_flagged_item_is_redrafted_once_then_kept(self):
        def answer(system, prompt):
            if 'TASK=telegram' in prompt:
                out = A.fake_answer(system, prompt)
                out['posts'][0]['text'] = '87% من التلاميذ فهمو! آخر فرصة'
                return out
            return A.fake_answer(system, prompt)

        def fixing(system, prompt):
            if 'TASK=redraft' in prompt:
                items = json.loads(prompt.split('ITEMS:\n', 1)[1].split('\n\nReturn JSON', 1)[0])
                fixed = []
                for x in items:
                    it = dict(x['item'])
                    it['text'] = 'Spark ✨: فالجداء نجمعو الأسس. فهمت؟'
                    fixed.append({'n': x['n'], 'item': it})
                return {'items': fixed}
            return answer(system, prompt)

        pack, fake = setup_pack(fixing)
        self.assertEqual(pack.flagged, 1)
        self.assertEqual(pack.dropped, [])
        self.assertEqual(len(pack.kept('telegram')), 5)
        fixed = [x for x in pack.items if x['problems_fixed']]
        self.assertEqual(len(fixed), 1)
        self.assertEqual(sum('TASK=redraft' in p for p in fake.prompts), 1)  # one redraft call for all

    def test_still_failing_after_redraft_is_dropped_with_reason(self):
        def answer(system, prompt):
            out = A.fake_answer(system, prompt)
            if 'TASK=linkedin' in prompt:
                out['posts'][1]['text'] = 'Fhemt is the best app: 10,000 students already!'
            return out  # the fake redraft returns the item unchanged -> still bad

        pack, fake = setup_pack(answer)
        self.assertEqual(pack.flagged, 1)
        self.assertEqual(len(pack.kept('linkedin')), 1)
        self.assertEqual(len(pack.dropped), 1)
        reasons = ' '.join(pack.dropped[0]['reasons'])
        self.assertIn('superlative', reasons)
        self.assertIn('people count', reasons)
        md = A.pack_markdown(pack, json.loads((HERE / 'config.json').read_text(encoding='utf-8')), dt.date(2026, 12, 21))
        self.assertIn('Dropped by the rule checker (1)', md)

    def test_quota_during_redraft_keeps_clean_items(self):
        def answer(system, prompt):
            if 'TASK=redraft' in prompt:
                raise ai_mod.QuotaError('quota')
            out = A.fake_answer(system, prompt)
            if 'TASK=telegram' in prompt:
                out['posts'][0]['text'] = 'Hurry!'
            return out
        pack, _ = setup_pack(answer)
        self.assertEqual(len(pack.kept('telegram')), 4)
        self.assertIn('redraft failed', pack.dropped[0]['reasons'][0])


class FailuresAreCalm(unittest.TestCase):
    def _run(self, exc, final, manual=False):
        with tempfile.TemporaryDirectory() as t, mock.patch.object(A, 'fake_answer', side_effect=exc), \
                mock.patch.object(A.notify, 'send') as send, mock.patch.object(G, 'SiteRepo', FakeSite):
            FakeSite.reset()
            code = A.run(args(Path(t), dry_run=False, final=final, manual=manual))
        return code, send

    def test_quota_on_an_early_try_is_quiet(self):
        code, send = self._run(ai_mod.QuotaError('429'), final=False)
        self.assertEqual(code, 0)
        send.assert_not_called()

    def test_quota_on_the_last_try_says_pack_delayed_once(self):
        code, send = self._run(ai_mod.QuotaError('429'), final=True)
        self.assertEqual(code, 0)
        send.assert_called_once()
        self.assertIn('Pack delayed', send.call_args[0][0])

    def test_other_failure_on_manual_run_sends_one_line(self):
        code, send = self._run(ai_mod.AIError('HTTP 400'), final=False, manual=True)
        self.assertEqual(code, 0)
        send.assert_called_once()
        self.assertIn('failed', send.call_args[0][0])
        self.assertEqual(FakeSite.prs, [])  # nothing published

    def test_week_already_done_does_nothing(self):
        with tempfile.TemporaryDirectory() as t, mock.patch.object(G, 'SiteRepo', FakeSite), \
                mock.patch.object(A.notify, 'send') as send:
            FakeSite.reset(branches={'pack/2026-12-21'})
            self.assertEqual(A.run(args(Path(t), dry_run=False)), 0)
            send.assert_not_called()
            self.assertEqual(FakeSite.prs, [])

    def test_real_run_opens_one_pr_and_tells_the_founder(self):
        with tempfile.TemporaryDirectory() as t, mock.patch.object(G, 'SiteRepo', FakeSite), \
                mock.patch.object(A.notify, 'send') as send:
            FakeSite.reset()
            self.assertEqual(A.run(args(Path(t), dry_run=False)), 0)
            self.assertEqual(len(FakeSite.prs), 1)
            branch, files, title, body = FakeSite.prs[0]
            self.assertEqual(branch, 'pack/2026-12-21')
            self.assertIn('packs/PACK_2026-12-21.md', files)
            self.assertIn('blog/articles.json', files)
            self.assertIn('Merge = publish', body)
            msg = send.call_args[0][0]
            self.assertTrue(msg.startswith('Your weekly pack is ready: https://github.com/x/pull/7, 12 items, 0 flagged'))


class FakeSite:
    prs, branches, open_prs = [], set(), []

    @classmethod
    def reset(cls, branches=None, open_prs=None):
        cls.prs, cls.branches, cls.open_prs = [], set(branches or ()), list(open_prs or ())

    def __init__(self, repo, token=None):
        pass

    def open_pack_prs(self):
        return self.open_prs

    def branch_exists(self, name):
        return name in self.branches

    def read_text(self, path, ref='main'):
        return '[]' if path == 'blog/articles.json' else None

    def open_pr(self, branch, files, title, body, message):
        FakeSite.prs.append((branch, files, title, body))
        return {'number': 7, 'html_url': 'https://github.com/x/pull/7'}

    def close_pr(self, number, comment):
        pass


class Http:
    """Fake urlopen: answers in order; records requests."""

    def __init__(self, answers):
        self.answers, self.reqs = list(answers), []

    def __call__(self, req, timeout=None):
        self.reqs.append(req)
        a = self.answers.pop(0)
        if isinstance(a, Exception):
            raise a
        resp = mock.MagicMock()
        resp.read.return_value = json.dumps(a).encode()
        resp.status = 200
        resp.__enter__.return_value = resp
        return resp


def http_error(code):
    return urllib.error.HTTPError('u', code, 'x', {'retry-after': '5'}, io.BytesIO(b''))


class Gemini(unittest.TestCase):
    CFG = {'model': 'm-main', 'fallback_model': 'm-lite', 'ai_wait_seconds_max': 60}

    def test_answer_is_parsed_and_key_only_in_header(self):
        ok = {'candidates': [{'content': {'parts': [{'text': '```json\n{"posts": []}\n```'}]}}]}
        h = Http([ok])
        g = ai_mod.GeminiAI(self.CFG, key='SECRET-KEY', opener=h, sleep=lambda s: None)
        self.assertEqual(g.generate('sys', 'TASK=x'), {'posts': []})
        req = h.reqs[0]
        self.assertNotIn('SECRET-KEY', req.full_url)
        self.assertEqual(req.get_header('X-goog-api-key'), 'SECRET-KEY')
        self.assertIn('/models/m-main:generateContent', req.full_url)

    def test_quota_waits_once_then_fallback_then_quota_error(self):
        sleeps = []
        h = Http([http_error(429)] * 4)
        g = ai_mod.GeminiAI(self.CFG, key='k', opener=h, sleep=sleeps.append)
        with self.assertRaises(ai_mod.QuotaError):
            g.generate('s', 'p')
        self.assertEqual(len(h.reqs), 4)  # 2 per model, never more
        self.assertEqual(sleeps, [5, 5])
        self.assertIn('m-lite', h.reqs[2].full_url)

    def test_quota_on_main_model_uses_fallback(self):
        ok = {'candidates': [{'content': {'parts': [{'text': '{"a": 1}'}]}}]}
        g = ai_mod.GeminiAI(self.CFG, key='k', opener=Http([http_error(429), http_error(429), ok]), sleep=lambda s: None)
        self.assertEqual(g.generate('s', 'p'), {'a': 1})
        self.assertEqual(g.used_model, 'm-lite')

    def test_bad_request_is_not_retried(self):
        h = Http([http_error(400), http_error(400)])
        g = ai_mod.GeminiAI(self.CFG, key='k', opener=h, sleep=lambda s: None)
        with self.assertRaises(ai_mod.AIError) as e:
            g.generate('s', 'p')
        self.assertNotIsInstance(e.exception, ai_mod.QuotaError)
        self.assertEqual(len(h.reqs), 2)  # one per model

    def test_no_key_no_call(self):
        with self.assertRaises(ai_mod.AIError):
            ai_mod.GeminiAI(self.CFG, key='')


class GitHubFlow(unittest.TestCase):
    def test_open_pr_new_branch_from_main_never_merge(self):
        h = Http([urllib.error.HTTPError('u', 404, 'x', {}, io.BytesIO(b'')),  # branch does not exist
                  {'object': {'sha': 'MAIN'}}, {'tree': {'sha': 'T0'}}, {'sha': 'B1'}, {'sha': 'T1'}, {'sha': 'C1'},
                  {'ref': 'x'}, {'number': 9, 'html_url': 'https://github.com/o/r/pull/9'}])
        s = G.SiteRepo('o/r', token='tok', opener=h)
        pr = s.open_pr('pack/2026-12-21', {'a.txt': b'x'}, 'T', 'B', 'M')
        self.assertEqual(pr['number'], 9)
        methods = [(r.get_method(), r.full_url.split('/repos/o/r')[1]) for r in h.reqs]
        self.assertIn(('POST', '/git/refs'), methods)
        self.assertEqual(methods[-1], ('POST', '/pulls'))
        self.assertFalse(any('merge' in u for _, u in methods))
        self.assertFalse(any(m == 'PATCH' for m, _ in methods))  # never moves main or forces a ref
        commit = json.loads(h.reqs[5].data)
        self.assertEqual(commit['parents'], ['MAIN'])

    def test_failed_pr_removes_the_new_branch(self):
        h = Http([urllib.error.HTTPError('u', 404, 'x', {}, io.BytesIO(b'')),
                  {'object': {'sha': 'MAIN'}}, {'tree': {'sha': 'T0'}}, {'sha': 'B1'}, {'sha': 'T1'}, {'sha': 'C1'},
                  {'ref': 'x'}, http_error(422), {}])
        s = G.SiteRepo('o/r', token='tok', opener=h)
        with self.assertRaises(G.GitHubError):
            s.open_pr('pack/2026-12-21', {'a.txt': b'x'}, 'T', 'B', 'M')
        self.assertEqual(h.reqs[-1].get_method(), 'DELETE')
        self.assertIn('/git/refs/heads/pack/2026-12-21', h.reqs[-1].full_url)


if __name__ == '__main__':
    unittest.main()
