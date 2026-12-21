"""Static blog pages for kampus-site (site.kampus-link.com/blog/). Plain HTML + one small CSS file, no JavaScript,
no web fonts: fast on cheap phones. Arabic pages are right-to-left (CSS uses logical sides only).

Every text from the AI is escaped (html.escape); the AI can never inject HTML or scripts. JSON-LD is escaped too.

  render_article(article, cfg, date)  -> HTML of /blog/<slug>/index.html
  render_index(entries, cfg)          -> HTML of /blog/index.html (all articles, newest first)
  render_sitemap(entries, cfg, pages) -> sitemap.xml (site pages + blog)
  ROBOTS                              -> robots.txt
  foundation_files(cfg, repo)         -> the one-time /blog/ setup files {path: bytes}
UI words below (ar / fr): NEEDS NATIVE CHECK.
"""
from __future__ import annotations

import datetime as dt
import html
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]

UI = {  # NEEDS NATIVE CHECK (ar, fr)
    'ar': {'blog': 'المدونة', 'home': 'الرئيسية', 'faq': 'أسئلة شائعة', 'sources': 'المصادر: ملفات دروس فهمت',
           'try': 'جرّب فهمت مجانًا', 'published': 'نُشر في', 'all': 'كل المقالات', 'privacy': 'الخصوصية',
           'terms': 'الشروط', 'empty': 'أول المقالات قريبًا.', 'intro': 'دروس قصيرة ونصائح مراجعة للباك، من فريق فهمت.',
           'badge_alt': 'احصل عليه من Google Play', 'lang_name': 'العربية'},
    'fr': {'blog': 'Blog', 'home': 'Accueil', 'faq': 'Questions fréquentes', 'sources': 'Sources : fiches de cours Fhemt',
           'try': 'Essaie Fhemt gratuitement', 'published': 'Publié le', 'all': 'Tous les articles',
           'privacy': 'Confidentialité', 'terms': 'Conditions', 'empty': 'Les premiers articles arrivent bientôt.',
           'intro': 'Cours courts et conseils de révision pour le bac, par l\'équipe Fhemt.',
           'badge_alt': 'Disponible sur Google Play', 'lang_name': 'Français'},
    'en': {'blog': 'Blog', 'home': 'Home', 'faq': 'Frequently asked questions', 'sources': 'Sources: Fhemt lesson files',
           'try': 'Try Fhemt for free', 'published': 'Published', 'all': 'All articles', 'privacy': 'Privacy',
           'terms': 'Terms', 'empty': 'The first articles are coming soon.',
           'intro': 'Short lessons and bac revision tips from the Fhemt team.', 'badge_alt': 'Get it on Google Play',
           'lang_name': 'English'},
}
LOCALE = {'ar': 'ar_DZ', 'fr': 'fr_DZ', 'en': 'en_US'}
BADGE = 'https://play.google.com/intl/{l}/badges/static/images/badges/{l}_badge_web_generic.png'
SITE_PAGES = ['/', '/privacy', '/terms', '/community-guidelines', '/delete-account']

e = html.escape


def _ld(obj) -> str:
    return json.dumps(obj, ensure_ascii=False, indent=1).replace('<', '\\u003c').replace('>', '\\u003e')


def url(cfg: dict, path: str) -> str:
    return cfg['site_base'].rstrip('/') + path


def _play(cfg: dict, lang: str) -> str:
    return cfg['play_url'] + ('&hl=' + lang if lang in ('ar', 'fr') else '')


def _head(cfg, lang, title, desc, canonical, og_type, extra='') -> str:
    d = 'rtl' if lang == 'ar' else 'ltr'
    img = url(cfg, f'/blog/og-{lang}.png')
    return f"""<!DOCTYPE html>
<html lang="{lang}" dir="{d}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{e(title)}</title>
<meta name="description" content="{e(desc)}">
<link rel="canonical" href="{e(canonical)}">
<link rel="alternate" hreflang="{lang}" href="{e(canonical)}">
<meta property="og:type" content="{og_type}">
<meta property="og:site_name" content="Fhemt">
<meta property="og:title" content="{e(title)}">
<meta property="og:description" content="{e(desc)}">
<meta property="og:url" content="{e(canonical)}">
<meta property="og:locale" content="{LOCALE[lang]}">
<meta property="og:image" content="{e(img)}">
<meta name="twitter:card" content="summary_large_image">
<meta name="theme-color" content="#14213D">
<link rel="icon" href="/blog/spark.svg" type="image/svg+xml">
<link rel="stylesheet" href="/blog/blog.css">
{extra}</head>
"""


def _header(lang) -> str:
    u = UI[lang]
    return f"""<header class="top"><a class="brand" href="/blog/"><img src="/blog/fhemt-logo.svg" width="32" height="32" alt="">
<span>Fhemt <span class="ar">فهمت</span></span></a><a class="nav" href="/blog/">{e(u['blog'])}</a></header>
"""


def _footer(lang) -> str:
    u = UI[lang]
    return f"""<footer class="foot"><img src="/blog/spark.svg" width="16" height="16" alt="">
<a href="/blog/">{e(u['all'])}</a> · <a href="/privacy">{e(u['privacy'])}</a> · <a href="/terms">{e(u['terms'])}</a>
</footer>
"""


def _cta(cfg, lang, text) -> str:
    u = UI[lang]
    badge_l = lang if lang in ('ar', 'fr') else 'en'
    return f"""<aside class="cta"><img class="spark" src="/blog/spark.svg" width="28" height="28" alt="">
<p>{e(text or u['try'])}</p>
<a href="{e(_play(cfg, lang))}" rel="noopener"><img src="{BADGE.format(l=badge_l)}" alt="{e(u['badge_alt'])}" width="155" height="60" loading="lazy"></a>
</aside>
"""


def render_article(a: dict, cfg: dict, date: dt.date) -> str:
    lang = a['lang']
    u = UI[lang]
    canonical = url(cfg, f"/blog/{a['slug']}/")
    faq = [q for q in a.get('faq') or [] if isinstance(q, dict) and q.get('q') and q.get('a')]
    ld_article = {
        '@context': 'https://schema.org', '@type': 'Article', 'headline': a['title'][:110],
        'description': a['meta_description'], 'inLanguage': lang, 'datePublished': date.isoformat(),
        'dateModified': date.isoformat(), 'mainEntityOfPage': canonical, 'image': url(cfg, f'/blog/og-{lang}.png'),
        'author': {'@type': 'Organization', 'name': 'Fhemt', 'url': cfg['site_base']},
        'publisher': {'@type': 'Organization', 'name': 'Fhemt',
                      'logo': {'@type': 'ImageObject', 'url': url(cfg, '/blog/og-en.png')}},
    }
    ld_faq = {'@context': 'https://schema.org', '@type': 'FAQPage', 'mainEntity': [
        {'@type': 'Question', 'name': q['q'], 'acceptedAnswer': {'@type': 'Answer', 'text': q['a']}} for q in faq]}
    extra = (f'<script type="application/ld+json">\n{_ld(ld_article)}\n</script>\n'
             f'<script type="application/ld+json">\n{_ld(ld_faq)}\n</script>\n')
    body = [f'<!-- Drafted by the Fhemt marketing agent, approved by the founder (merge). '
            f'{"NEEDS NATIVE CHECK" if lang in ("ar", "fr") else ""} sources: {e(", ".join(a.get("sources") or []))} -->\n']
    body.append(f'<h1>{e(a["title"])}</h1>\n<p class="date">{e(u["published"])} '
                f'<time datetime="{date.isoformat()}">{date.isoformat()}</time></p>\n')
    body.append(f'<p class="intro">{e(a["intro"])}</p>\n')
    for s in a.get('sections') or []:
        if not isinstance(s, dict):
            continue
        if s.get('heading'):
            body.append(f'<h2>{e(s["heading"])}</h2>\n')
        for p in s.get('paragraphs') or []:
            body.append(f'<p>{e(p)}</p>\n')
        if s.get('steps'):
            body.append('<ol class="steps">' + ''.join(f'<li>{e(x)}</li>' for x in s['steps']) + '</ol>\n')
        if s.get('bullets'):
            body.append('<ul>' + ''.join(f'<li>{e(x)}</li>' for x in s['bullets']) + '</ul>\n')
    if faq:
        body.append(f'<section class="faq"><h2>{e(u["faq"])}</h2>\n')
        for q in faq:
            body.append(f'<h3>{e(q["q"])}</h3>\n<p>{e(q["a"])}</p>\n')
        body.append('</section>\n')
    body.append(_cta(cfg, lang, a.get('cta')))
    body.append(f'<p class="src">{e(u["sources"])}</p>\n')
    return (_head(cfg, lang, a['meta_title'], a['meta_description'], canonical, 'article', extra)
            + '<body>\n' + _header(lang) + '<main class="post">\n' + ''.join(body) + '</main>\n'
            + _footer(lang) + '</body>\n</html>\n')


def render_index(entries: list[dict], cfg: dict) -> str:
    """Blog home. entries = articles.json items {slug, lang, title, description, date}. Arabic first (main audience)."""
    lang = 'ar'
    u = UI[lang]
    canonical = url(cfg, '/blog/')
    items = sorted(entries, key=lambda x: (x['date'], x['slug']), reverse=True)
    ld = {'@context': 'https://schema.org', '@type': 'Blog', 'name': 'Fhemt', 'url': canonical, 'inLanguage': ['ar', 'fr']}
    lis = []
    for x in items:
        d = 'rtl' if x['lang'] == 'ar' else 'ltr'
        lis.append(f'<li lang="{x["lang"]}" dir="{d}"><a href="/blog/{e(x["slug"])}/">{e(x["title"])}</a>'
                   f'<p>{e(x["description"])}</p><span class="meta">{e(UI[x["lang"]]["lang_name"])} · '
                   f'<time datetime="{x["date"]}">{x["date"]}</time></span></li>\n')
    listing = ('<ul class="list">\n' + ''.join(lis) + '</ul>\n') if lis else f'<p class="empty">{e(u["empty"])}</p>\n'
    title = 'مدونة فهمت · Fhemt — دروس ونصائح للباك'  # NEEDS NATIVE CHECK
    desc = u['intro'] + ' ' + UI['fr']['intro']
    return (_head(cfg, lang, title, desc, canonical, 'website',
                  f'<script type="application/ld+json">\n{_ld(ld)}\n</script>\n')
            + '<body>\n' + _header(lang) + '<main class="post">\n'
            + f'<h1>{e(u["blog"])} <img src="/blog/spark.svg" width="24" height="24" alt=""></h1>\n'
            + f'<p class="intro">{e(u["intro"])}</p>\n<p class="intro" lang="fr" dir="ltr">{e(UI["fr"]["intro"])}</p>\n'
            + listing + _cta(cfg, lang, None) + '</main>\n' + _footer(lang) + '</body>\n</html>\n')


def merge_journey(old: list[dict], snap: dict) -> list[dict]:
    """The public timeline grows: old items kept, this week's milestones + decisions added (no duplicates)."""
    items = [x for x in old if isinstance(x, dict) and x.get('title')]
    seen = {(x.get('date', ''), x['title']) for x in items}
    for kind in ('milestones', 'decisions'):
        for x in snap.get(kind) or []:
            key = (x.get('date', ''), x['title'])
            if key not in seen:
                seen.add(key)
                items.append({'kind': kind[:-1], 'date': x.get('date', ''), 'title': x['title'],
                              **({'why': x['why']} if x.get('why') else {})})
    return sorted(items, key=lambda x: (x.get('date', ''), x['title']))


def render_journey(items: list[dict], cfg: dict) -> str:
    """Public "Our journey" page: milestones and decisions the founder marked public, newest first.
    Texts are the founder's own words (escaped); English layout (texts keep their own direction via dir=auto)."""
    canonical = url(cfg, '/blog/journey/')
    title = 'Building Fhemt: our journey'
    desc = 'The milestones and decisions behind Fhemt, the free bac study app built in Algeria. Told honestly, week by week.'
    lis = []
    for x in sorted(items, key=lambda x: (x.get('date', ''), x['title']), reverse=True):
        tag = 'Decision' if x.get('kind') == 'decision' else 'Milestone'
        why = f'<p dir="auto">Why: {e(x["why"])}</p>' if x.get('why') else ''
        lis.append(f'<li><span class="meta">{e(x.get("date", ""))} · {tag}</span>'
                   f'<p dir="auto"><strong>{e(x["title"])}</strong></p>{why}</li>\n')
    body = ('<ul class="list">\n' + ''.join(lis) + '</ul>\n') if lis else '<p class="empty">The first milestones are coming soon.</p>\n'
    return (_head(cfg, 'en', title, desc, canonical, 'website')
            + '<body>\n' + _header('en') + '<main class="post">\n'
            + f'<h1>Our journey <img src="/blog/spark.svg" width="24" height="24" alt=""></h1>\n'
            + f'<p class="intro">{e(desc)}</p>\n' + body + _cta(cfg, 'en', None) + '</main>\n'
            + _footer('en') + '</body>\n</html>\n')


def render_sitemap(entries: list[dict], cfg: dict, today: dt.date, journey: str | None = None) -> str:
    rows = [(url(cfg, p), None) for p in SITE_PAGES]
    last = max([x['date'] for x in entries], default=today.isoformat())
    rows.append((url(cfg, '/blog/'), last))
    if journey:
        rows.append((url(cfg, '/blog/journey/'), journey))
    rows += [(url(cfg, f"/blog/{x['slug']}/"), x['date']) for x in sorted(entries, key=lambda x: (x['date'], x['slug']))]
    out = ['<?xml version="1.0" encoding="UTF-8"?>', '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">']
    for loc, mod in rows:
        out.append(f'  <url><loc>{e(loc)}</loc>' + (f'<lastmod>{mod}</lastmod>' if mod else '') + '</url>')
    out.append('</urlset>')
    return '\n'.join(out) + '\n'


def robots(cfg: dict) -> str:
    return f'User-agent: *\nAllow: /\n\nSitemap: {url(cfg, "/sitemap.xml")}\n'


# Files the Cloudflare deploy must NOT publish (the weekly pack drafts, notes).
ASSETSIGNORE = 'packs\n*.md\n.assetsignore\n.github\ntools\n'  # same as kampus-site; its CI guard checks it

CSS = """/* Fhemt blog: one small file, system fonts, logical sides (works RTL and LTR). */
:root{--navy:#14213D;--spark:#FFB703;--brand:#3A5CC8;--bg:#F5F6F9;--card:#FFFFFF;--text:#1A1C21;--soft:#525764;--line:#DFE2E8}
@media (prefers-color-scheme:dark){:root{--bg:#131417;--card:#1A1B1F;--text:#E3E5EA;--soft:#A6AAB3;--line:#2E3036;--brand:#A2B6F2}}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--text);font:17px/1.7 system-ui,-apple-system,"Segoe UI",Tahoma,Roboto,sans-serif}
.top{background:var(--navy);display:flex;align-items:center;justify-content:space-between;padding:10px 16px}
.brand{display:flex;align-items:center;gap:10px;color:#fff;text-decoration:none;font-weight:700}
.brand img{border-radius:8px}.brand .ar{color:var(--spark)}
.nav{color:#fff;text-decoration:none;opacity:.9}
.post{max-width:720px;margin:0 auto;padding:24px 16px 48px}
h1{font-size:1.7rem;line-height:1.3;margin:.2em 0 .3em}
h2{font-size:1.25rem;margin:1.6em 0 .4em;padding-inline-start:10px;border-inline-start:4px solid var(--spark)}
h3{font-size:1.05rem;margin:1.2em 0 .2em}
p{margin:.5em 0}.intro{color:var(--soft);font-size:1.05rem}.date,.meta,.src{color:var(--soft);font-size:.85rem}
a{color:var(--brand)}
ol.steps{padding-inline-start:1.4em}ol.steps li{margin:.4em 0}
.faq{background:var(--card);border:1px solid var(--line);border-radius:14px;padding:4px 16px 12px;margin-top:2em}
.cta{display:flex;flex-wrap:wrap;align-items:center;gap:12px;background:var(--card);border:1px solid var(--line);
border-inline-start:5px solid var(--spark);border-radius:14px;padding:14px 16px;margin:2em 0}
.cta p{flex:1 1 200px;margin:0;font-weight:600}
.list{list-style:none;padding:0}.list li{background:var(--card);border:1px solid var(--line);border-radius:14px;padding:12px 16px;margin:12px 0}
.list a{font-weight:700;text-decoration:none;font-size:1.08rem}.list p{margin:.3em 0;color:var(--soft)}
.empty{background:var(--card);border-radius:14px;padding:16px}
.foot{max-width:720px;margin:0 auto;padding:16px;color:var(--soft);font-size:.9rem;border-top:1px solid var(--line)}
.foot a{color:var(--soft)}
"""


def foundation_files(cfg: dict, repo: Path = REPO, store_listing: Path | None = None) -> dict:
    """The one-time /blog/ setup for kampus-site: css, spark, logo, OG images, empty index, articles.json,
    sitemap.xml, robots.txt, .assetsignore."""
    today = dt.date.today()
    files = {
        'blog/blog.css': CSS.encode(),
        'blog/spark.svg': (repo / 'assets' / 'brand' / 'sparkle.svg').read_bytes(),
        'blog/fhemt-logo.svg': (repo / 'assets' / 'brand' / 'icon_full.svg').read_bytes(),
        'blog/articles.json': b'[]\n',
        'blog/index.html': render_index([], cfg).encode(),
        'sitemap.xml': render_sitemap([], cfg, today).encode(),
        'robots.txt': robots(cfg).encode(),
        '.assetsignore': ASSETSIGNORE.encode(),
    }
    sl = store_listing or Path('C:/kampuslink/store_listing')
    for lang in ('ar', 'fr', 'en'):
        f = sl / f'feature_graphic_{lang}.png'
        if f.exists():
            files[f'blog/og-{lang}.png'] = f.read_bytes()
    return files


if __name__ == '__main__':  # python tools/marketing/site_pages.py foundation <kampus-site folder>
    import sys
    if len(sys.argv) == 3 and sys.argv[1] == 'foundation':
        cfg = json.loads((HERE / 'config.json').read_text(encoding='utf-8'))
        root = Path(sys.argv[2])
        for p, b in foundation_files(cfg).items():
            (root / p).parent.mkdir(parents=True, exist_ok=True)
            (root / p).write_bytes(b)
            print('wrote', p)
    else:
        print(__doc__)
