"""python -m unittest discover -s tools/site   (no internet, writes nothing)"""
import datetime as dt
import re
import unittest
from pathlib import Path

import blog
import build as b
import weekly
from mathtext import MathError, fmt

QUEUE, PUBLISHED = blog.load('queue.json'), blog.load('published.json')
WEB = Path(__file__).resolve().parents[2] / 'web'


class Text(unittest.TestCase):
    def test_math(self):
        self.assertEqual(fmt('e^{2x} + u_C', 'fr'), 'e<sup>2x</sup> + u<sub>C</sub>')
        self.assertEqual(fmt(r'\(\frac{1}{2}kx^2\)', 'fr'), '1/2kx<sup>2</sup>')
        self.assertEqual(fmt('نحسب f(x) = 2x', 'ar'), 'نحسب <bdi dir="ltr">f(x) = 2x</bdi>')
        self.assertEqual(fmt('على ]0 ; +∞[ فقط', 'ar'), 'على <bdi dir="ltr">]0 ; +∞[</bdi> فقط')
        self.assertIn('&lt;b&gt;', fmt('<b>', 'fr'))

    def test_unknown_math_is_refused(self):
        for bad in (r'\(\unknown{x}\)', r'a \beta', 'x^{2'):
            with self.assertRaises(MathError):
                fmt(bad, 'fr')


class Articles(unittest.TestCase):
    def test_every_article_and_the_whole_queue_pass(self):
        done = {p['id'] for p in PUBLISHED}
        every = PUBLISHED + [{'id': a['id'], 'date': '2027-01-01'} for a in QUEUE['articles'] if a['id'] not in done]
        files, urls = blog.site(every, QUEUE)
        paths = {'/app', *b.HOME.values(), *b.FAQ.values(), *[u for _, g in urls for u in g.values()]}
        self.assertEqual(len(urls), len({g['ar'] for _, g in urls}))
        for name, page in files.items():
            if name not in ('blog/index.html', 'fr/blog/index.html'):
                with self.subTest(name):
                    self.assertEqual(blog.check(page, 'fr' if name.startswith('fr/') else 'ar', paths), [])

    def test_check_refuses(self):
        files, urls = blog.site(PUBLISHED, QUEUE)
        paths = {u for _, g in urls for u in g.values()}
        page = next(v for k, v in files.items() if k.startswith('fr/blog/meth'))
        for old, new in (('</article>', ''), ('<article>', '<article>dernière chance'), ('<article>', '<article><a href="/nothing/">x</a>'),
                         ('<article>', '<article>Sciences islamiques'), ('<article>', r'<article>\frac')):
            self.assertTrue(blog.check(page.replace(old, new), 'fr', paths), new)
        self.assertTrue(blog.check(page, 'ar', paths))

    def test_queue_uses_only_open_modules(self):
        for a in QUEUE['articles']:
            self.assertNotIn('3028', a['id'])
            self.assertTrue(set(a['streams']) <= {'SE', 'M', 'TM'})

    def test_pages_in_web_are_up_to_date(self):
        files, urls = blog.site()
        for name, text in {**files, 'sitemap.xml': b.sitemap(urls)}.items():
            self.assertEqual((WEB / name).read_text(encoding='utf-8'), text, name)


class Weekly(unittest.TestCase):
    def test_one_a_week_never_twice_until_the_end(self):
        published, day, seen = list(PUBLISHED), dt.date(2030, 1, 2), set()
        for _ in QUEUE['articles']:
            entry, _ = weekly.pick(published, QUEUE, day)
            if entry is None:
                break
            self.assertNotIn(entry['id'], seen)
            seen.add(entry['id'])
            published.append({'id': entry['id'], 'date': day.isoformat()})
            self.assertEqual(weekly.pick(published, QUEUE, day + dt.timedelta(1)), (None, 'too early'))
            day += dt.timedelta(7)
        self.assertEqual(weekly.pick(published, QUEUE, day), (None, 'empty'))

    def test_make_adds_two_pages_and_keeps_the_others(self):
        by_hand = [p for p in PUBLISHED if p['id'] not in {a['id'] for a in QUEUE['articles']}]
        slug, new, files, problems, _ = weekly.make(by_hand, QUEUE, dt.date(2030, 1, 2))
        self.assertEqual(problems, [])
        self.assertEqual(new[:-1], by_hand)
        self.assertIn(f'blog/{slug}/index.html', files)
        self.assertIn(f'/fr/blog/{slug}/', files['sitemap.xml'])
        self.assertTrue(all(n == 'sitemap.xml' or n.startswith(('blog/', 'fr/blog/')) for n in files))


class WorkflowFiles(unittest.TestCase):
    def test_one_line_run_has_no_colon(self):
        """`run: x "A: b"` without quotes makes GitHub refuse the whole file (26 Dec 2026)."""
        root = Path(__file__).resolve().parents[2] / '.github' / 'workflows'
        for f in root.glob('*.yml'):
            for n, line in enumerate(f.read_text(encoding='utf-8').splitlines(), 1):
                m = re.match(r'\s*(?:- )?(?:run|if|name): ([^|>\'"].*)', line)
                if m:
                    self.assertNotRegex(re.sub(r' #.*', '', m[1]), r':(\s|$)', f'{f.name}:{n}')


if __name__ == '__main__':
    unittest.main()
