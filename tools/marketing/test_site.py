"""Blog HTML: RTL, meta tags, canonical / hreflang / Open Graph, structured data (Article + FAQPage) checked against
the fields Google's rich results need, escaping of AI text, sitemap XML, robots, the one-time foundation files."""
import datetime as dt
import html.parser
import json
import sys
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import site_pages as S  # noqa: E402

CFG = json.loads((Path(__file__).resolve().parent / 'config.json').read_text(encoding='utf-8'))
DAY = dt.date(2026, 12, 21)


def art(lang='ar', **over):
    a = {'lang': lang, 'slug': 'jadwal-taghayyurat', 'title': 'جدول التغيرات خطوة بخطوة',
         'meta_title': 'جدول التغيرات للباك', 'meta_description': 'كيف تبني جدول التغيرات دون أخطاء شائعة.',
         'main_query': 'جدول التغيرات', 'intro': 'مقدمة قصيرة.',
         'sections': [{'heading': 'الفكرة', 'paragraphs': ['فقرة.'], 'steps': ['خطوة 1', 'خطوة 2'], 'bullets': ['نقطة']}],
         'faq': [{'q': 'سؤال 1؟', 'a': 'جواب 1.'}, {'q': 'سؤال 2؟', 'a': 'جواب 2.'}, {'q': 'سؤال 3؟', 'a': 'جواب 3.'}],
         'cta': 'جرّب فهمت مجانًا.', 'sources': ['v2/brain/math/ladder.json#M-STU-05'], 'native_check': 'NEEDS NATIVE CHECK'}
    a.update(over)
    return a


class Parse(html.parser.HTMLParser):
    def __init__(self):
        super().__init__()
        self.tags, self.ld, self._in_ld, self.scripts, self.text = [], [], False, 0, []

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        self.tags.append((tag, a))
        if tag == 'script':
            self.scripts += 1
            self._in_ld = a.get('type') == 'application/ld+json'

    def handle_endtag(self, tag):
        if tag == 'script':
            self._in_ld = False

    def handle_data(self, data):
        if self._in_ld:
            self.ld.append(json.loads(data))
        else:
            self.text.append(data)

    def find(self, tag, **want):
        return [a for t, a in self.tags if t == tag and all(a.get(k.replace('_', ':')) == v for k, v in want.items())]

    def meta(self, key):
        for t, a in self.tags:
            if t == 'meta' and (a.get('name') == key or a.get('property') == key):
                return a.get('content')


def parse(page):
    p = Parse()
    p.feed(page)
    return p


class ArticlePage(unittest.TestCase):
    def setUp(self):
        self.page = S.render_article(art(), CFG, DAY)
        self.p = parse(self.page)

    def test_rtl_for_arabic_ltr_for_french(self):
        html_tag = self.p.find('html')[0]
        self.assertEqual((html_tag['lang'], html_tag['dir']), ('ar', 'rtl'))
        fr = parse(S.render_article(art('fr'), CFG, DAY)).find('html')[0]
        self.assertEqual((fr['lang'], fr['dir']), ('fr', 'ltr'))

    def test_meta_tags(self):
        canonical = 'https://site.kampus-link.com/blog/jadwal-taghayyurat/'
        self.assertEqual(self.p.meta('description'), 'كيف تبني جدول التغيرات دون أخطاء شائعة.')
        self.assertEqual(self.p.find('link', rel='canonical')[0]['href'], canonical)
        self.assertEqual(self.p.find('link', rel='alternate')[0]['hreflang'], 'ar')
        self.assertEqual(self.p.meta('og:url'), canonical)
        self.assertEqual(self.p.meta('og:type'), 'article')
        self.assertEqual(self.p.meta('og:locale'), 'ar_DZ')
        self.assertTrue(self.p.meta('og:image').startswith('https://site.kampus-link.com/blog/og-ar.png'))
        self.assertIn('width=device-width', self.p.meta('viewport'))
        self.assertIn('<title>جدول التغيرات للباك</title>', self.page)

    def test_structured_data(self):
        types = {d['@type']: d for d in self.p.ld}
        a = types['Article']
        for k in ('headline', 'datePublished', 'author', 'publisher', 'image', 'mainEntityOfPage', 'inLanguage'):
            self.assertIn(k, a)
        self.assertLessEqual(len(a['headline']), 110)
        self.assertEqual(a['datePublished'], '2026-12-21')
        faq = types['FAQPage']['mainEntity']
        self.assertEqual(len(faq), 3)
        for q in faq:
            self.assertEqual(q['@type'], 'Question')
            self.assertTrue(q['name'])
            self.assertEqual(q['acceptedAnswer']['@type'], 'Answer')
            self.assertTrue(q['acceptedAnswer']['text'])
        # the FAQ in the data is also visible on the page (Google rule)
        self.assertIn('سؤال 1؟', ''.join(self.p.text))

    def test_only_json_ld_scripts_and_no_web_fonts(self):
        self.assertEqual(self.p.scripts, 2)
        self.assertNotIn('fonts.googleapis', self.page)
        self.assertLess(len(self.page.encode()), 30000)

    def test_ai_text_is_escaped(self):
        evil = art(title='<script>alert(1)</script>', intro='"><img src=x onerror=alert(1)>',
                   faq=[{'q': '</script><script>alert(2)</script>', 'a': 'x'}] * 3)
        page = S.render_article(evil, CFG, DAY)
        p = parse(page)
        self.assertEqual(p.scripts, 2)  # still only the 2 JSON-LD blocks
        self.assertNotIn('<script>alert', page)
        self.assertNotIn('<img src=x', page)
        self.assertEqual([d['@type'] for d in p.ld], ['Article', 'FAQPage'])

    def test_play_badge_and_steps(self):
        self.assertTrue(any('play.google.com/store/apps/details?id=com.kampuslink.kampuslink' in a.get('href', '')
                            for t, a in self.p.tags if t == 'a'))
        self.assertTrue(any('badge' in a.get('src', '') for t, a in self.p.tags if t == 'img'))
        self.assertIn('<ol class="steps">', self.page)


class IndexSitemapRobots(unittest.TestCase):
    ENTRIES = [{'slug': 'a-one', 'lang': 'ar', 'title': 'واحد', 'description': 'd1', 'date': '2026-12-21'},
               {'slug': 'b-two', 'lang': 'fr', 'title': 'Deux', 'description': 'd2', 'date': '2026-12-28'}]

    def test_index_lists_newest_first_with_own_direction(self):
        page = S.render_index(self.ENTRIES, CFG)
        self.assertLess(page.index('/blog/b-two/'), page.index('/blog/a-one/'))
        self.assertIn('<li lang="fr" dir="ltr">', page)
        self.assertEqual(parse(page).find('link', rel='canonical')[0]['href'], 'https://site.kampus-link.com/blog/')

    def test_empty_index(self):
        self.assertIn('class="empty"', S.render_index([], CFG))

    def test_sitemap_is_valid_xml_with_every_page(self):
        root = ET.fromstring(S.render_sitemap(self.ENTRIES, CFG, DAY))
        ns = {'s': 'http://www.sitemaps.org/schemas/sitemap/0.9'}
        locs = [u.find('s:loc', ns).text for u in root.findall('s:url', ns)]
        self.assertIn('https://site.kampus-link.com/blog/', locs)
        self.assertIn('https://site.kampus-link.com/blog/b-two/', locs)
        self.assertIn('https://site.kampus-link.com/privacy', locs)
        self.assertEqual(len(locs), len(set(locs)))

    def test_robots_points_to_sitemap(self):
        r = S.robots(CFG)
        self.assertIn('Allow: /', r)
        self.assertIn('Sitemap: https://site.kampus-link.com/sitemap.xml', r)

    def test_foundation_files(self):
        f = S.foundation_files(CFG)
        for p in ('blog/blog.css', 'blog/spark.svg', 'blog/fhemt-logo.svg', 'blog/index.html', 'blog/articles.json',
                  'sitemap.xml', 'robots.txt', '.assetsignore'):
            self.assertIn(p, f)
        self.assertIn('packs', f['.assetsignore'].decode())  # the weekly drafts are never served
        self.assertEqual(json.loads(f['blog/articles.json']), [])
        css = f['blog/blog.css'].decode()
        self.assertNotRegex(css, r'(margin|padding|border)-(left|right)|text-align:\s*(left|right)')  # RTL-safe


if __name__ == '__main__':
    unittest.main()


class IndexEmptyMessage(unittest.TestCase):
    """Advisor 22 Dec: the "first articles coming soon" message shows ONLY when there is no article."""

    def test_no_empty_message_when_articles_exist(self):
        cfg = json.loads((Path(__file__).resolve().parent / 'config.json').read_text(encoding='utf-8'))
        one = [{'slug': 'a-b', 'lang': 'ar', 'title': 'T', 'description': 'D', 'date': '2026-12-21'}]
        page = S.render_index(one, cfg)
        for lang in ('ar', 'fr', 'en'):
            self.assertNotIn(S.UI[lang]['empty'], page)
        self.assertNotIn('class="empty"', page)
        self.assertIn('class="empty"', S.render_index([], cfg))
