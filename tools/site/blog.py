"""The blog of kampus-link.com: /blog/ (Arabic) and /fr/blog/ (French). Plain code, no AI.

Two kinds of articles, both listed in published.json (id + date):
  - written by hand: articles.py
  - weekly: made from queue.json (our checked public lesson files) with the fixed sentences below
check() refuses a broken page; the weekly job (weekly.py) publishes nothing when it finds a problem.
Arabic and French sentences: NEEDS NATIVE CHECK.
"""
import html
import json
import re
import sys
import unicodedata
from datetime import date
from html.parser import HTMLParser
from pathlib import Path

import build as b
from articles import ARTICLES
from mathtext import fmt

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'marketing'))
import rules  # noqa: E402  (same word lists as the marketing texts)

LANGS = ('ar', 'fr')
e = html.escape
LINK = re.compile(r'\[([^\]]+)\]\(((?:https://|/)[^)\s]+)\)')
MONTHS = {'fr': 'janvier février mars avril mai juin juillet août septembre octobre novembre décembre'.split(),
          'ar': 'جانفي فيفري مارس أفريل ماي جوان جويلية أوت سبتمبر أكتوبر نوفمبر ديسمبر'.split()}
SUBJECT = {'math': ('الرياضيات', 'mathématiques'), 'phy': ('الفيزياء', 'physique'), 'chem': ('الكيمياء', 'chimie'),
           'svt': ('علوم الطبيعة والحياة', 'sciences naturelles'), 'philo': ('الفلسفة', 'philosophie')}
W = {
    'ar': {'title': 'مدونة فهمت: المراجعة لبكالوريا 2027', 'h1': 'المدونة', 'lede': 'طرق مراجعة، منهجيات وملخصات فصول لتلاميذ السنة الثالثة ثانوي.',
           'desc': 'مقالات مجانية لتلاميذ الثالثة ثانوي: خطة المراجعة، منهجية المقالة، المعاملات، وملخصات فصول مع أخطاء شائعة وتمارين محلولة.',
           'sources': 'المصادر', 'own': 'المحتوى الدراسي من دروس فهمت، التي روجعت قبل نشرها.', 'cta': 'تدرّب على هذه الدروس مجانًا في تطبيق فهمت، دون إشهار.',
           'answer': 'الحل', 'hint': 'مساعدة', 'all': 'كل المقالات', 'years': 'سنة من 19', 'years2': 'سنوات من 19', 'part': 'الجزء',
           'wtitle': '{c}: ملخص وأخطاء شائعة', 'wdesc': 'ملخص فصل «{c}» في {s} للبكالوريا: الأفكار الأساسية، مثال محلول، أخطاء شائعة وثلاثة تمارين مع الحل.',
           'intro': 'هذا ملخص لفصل «{c}» في مادة {s}. وهو موجّه إلى الشعب التالية: {st}. اقرأ الأفكار الأساسية أولًا، ثم حاول حلّ التمارين الثلاثة قبل فتح الحل.',
           'intro2': 'هذا هو الجزء {n} من فصل «{c}» في مادة {s}. وهو موجّه إلى الشعب التالية: {st}. اقرأ الأفكار الأساسية أولًا، ثم حاول حلّ التمارين الثلاثة قبل فتح الحل.',
           'ideas': 'الأفكار الأساسية', 'method': 'مثال محلول خطوة بخطوة', 'mistakes': 'أخطاء شائعة', 'wrong': 'الخطأ', 'right': 'التصحيح',
           'try': 'تدرّب: ثلاثة تمارين', 'ex': 'التمرين', 'result': 'النتيجة'},
    'fr': {'title': 'Blog Fhemt : réviser le Bac 2027 en Algérie', 'h1': 'Blog', 'lede': 'Des méthodes de révision et des résumés de chapitres pour les élèves de 3AS.',
           'desc': 'Articles gratuits pour les 3AS : plan de révision, méthode de la dissertation, coefficients et résumés de chapitres avec exercices corrigés.',
           'sources': 'Sources', 'own': 'Le contenu scolaire vient des leçons de Fhemt, relues avant leur publication.', 'cta': "Entraîne-toi sur ces leçons gratuitement dans l'application Fhemt, sans publicité.",
           'answer': 'Solution', 'hint': 'Aide', 'all': 'Tous les articles', 'years': 'années sur 19', 'years2': 'années sur 19', 'part': 'partie',
           'wtitle': '{c} : résumé et erreurs fréquentes', 'wdesc': 'Résumé du chapitre « {c} » en {s} pour le bac : idées clés, exemple corrigé, erreurs fréquentes et trois exercices avec solution.',
           'intro': "Voici un résumé du chapitre « {c} » en {s}. Il concerne ces filières : {st}. Lis d'abord les idées clés, puis essaie les trois exercices avant d'ouvrir la solution.",
           'intro2': "Voici la partie {n} du chapitre « {c} » en {s}. Elle concerne ces filières : {st}. Lis d'abord les idées clés, puis essaie les trois exercices avant d'ouvrir la solution.",
           'ideas': 'Les idées clés', 'method': 'Un exemple corrigé pas à pas', 'mistakes': 'Erreurs fréquentes', 'wrong': 'Erreur', 'right': 'Correction',
           'try': 'Entraîne-toi : trois exercices', 'ex': 'Exercice', 'result': 'Résultat'},
}
CSS = """
.art{max-width:760px;overflow-wrap:break-word}.art h1{margin-top:32px}.art li{margin:4px 0}.art .date{margin:0 0 18px}.scroll{overflow-x:auto}
table{border-collapse:collapse;width:100%;background:var(--card);margin:12px 0}th,td{border:1px solid var(--line);padding:8px 12px;text-align:start}
.warn{border-inline-start:4px solid var(--spark);padding:4px 14px;background:var(--card)}.art details>:last-child{margin-bottom:14px}
.cta{background:var(--card);border:1px solid var(--line);border-radius:16px;padding:16px 18px;margin-top:36px}.cta p{margin:0 0 12px}
.list{list-style:none;padding:0;display:grid;gap:12px;margin:24px 0}.list h2{font-size:1.15rem;margin:0}.list p{margin:4px 0 0}sup,sub{line-height:0}"""


def load(name):
    return json.loads((HERE / name).read_text(encoding='utf-8'))


def url(lang, slug=''):
    return b.BLOG[lang] + (slug + '/' if slug else '')


def day(iso, lang):
    d = date.fromisoformat(iso)
    return f'{d.day} {MONTHS[lang][d.month - 1]} {d.year}'


def rich(text, lang):
    """Text with [links](address) and formulas -> HTML."""
    if lang == 'fr':  # French ":" "?" "»" never start a line
        text = re.sub(r' ([:;?!»])', '\u00a0\\1', text).replace('« ', '«\u00a0')
    out, at = '', 0
    for m in LINK.finditer(text):
        out += fmt(text[at:m.start()], lang) + f'<a href="{e(m.group(2))}">{fmt(m.group(1), lang)}</a>'
        at = m.end()
    return out + fmt(text[at:], lang)


def cell(text, lang):
    out = rich(text, lang)
    if lang == 'ar' and text and not rules.ARABIC.search(text) and '<bdi' not in out[:4]:
        return f'<bdi dir="ltr">{fmt(text, "fr")}</bdi>'
    return out


def render(blocks, lang, queue):
    w, out = W[lang], []
    for kind, v in blocks:
        if kind == 'h':
            out.append(f'<h2>{rich(v, lang)}</h2>')
        elif kind == 'h3':
            out.append(f'<h3>{rich(v, lang)}</h3>')
        elif kind == 'p':
            out.append(f'<p>{rich(v, lang)}</p>')
        elif kind == 'warn':
            out.append(f'<p class="warn">{rich(v, lang)}</p>')
        elif kind in ('ul', 'ol'):
            out.append(f'<{kind}>' + ''.join(f'<li>{rich(x, lang)}</li>' for x in v) + f'</{kind}>')
        elif kind == 'table':
            out.append('<div class="scroll"><table><thead><tr>' + ''.join(f'<th scope="col">{cell(x, lang)}</th>' for x in v[0]) + '</tr></thead><tbody>'
                       + ''.join('<tr>' + ''.join(f'<td>{cell(x, lang)}</td>' for x in r) + '</tr>' for r in v[1]) + '</tbody></table></div>')
        elif kind == 'freq':
            out.append('<ul>' + ''.join(f'<li>{rich(x["name"][lang], lang)} ({x["years"]} {w["years2"] if x["years"] < 11 else w["years"]})</li>'
                                        for x in queue['freq'][v][:5]) + '</ul>')
        elif kind == 'answer':
            v = [('p', v)] if isinstance(v, str) else v
            out.append(f'<details><summary>{e(w["answer"])}</summary>{render(v, lang, queue)}</details>')
        else:
            raise ValueError(kind)
    return '\n'.join(out)


def slugify(text):
    t = unicodedata.normalize('NFKD', text.lower()).encode('ascii', 'ignore').decode()
    return re.sub(r'[^a-z0-9]+', '-', t.replace("'", '-')).strip('-')


def weekly(a):
    """A queue entry -> the same shape as an article of articles.py."""
    examples = [s for s in a['skills'] if s['example']]
    main = max(examples, key=lambda s: len(s['example']['steps']))
    tries = [s for s in examples if s is not main][:3]
    out = {'slug': 'resume-' + slugify(a['title']['fr']) + (f'-{a["part"]}' if a['part'] else ''), 'sources': []}
    for i, lang in enumerate(LANGS):
        w, c = W[lang], a['title'][lang]
        words = {'c': c, 's': SUBJECT[a['subject']][i], 'n': a['part'],
                 'st': ('، ' if lang == 'ar' else ', ').join(b.STREAMS[x][lang] for x in a['streams'])}
        blocks = [('p', w['intro2' if a['part'] else 'intro'].format(**words)), ('h', w['ideas'])]
        for s in a['skills']:
            blocks += [('h3', s['title'][lang]), ('p', s['idea'][lang])]
        x = main['example']
        blocks += [('h', w['method']), ('p', x['problem'][lang]), ('ol', [y[lang] for y in x['steps']]),
                   ('p', f'{w["result"]}{" :" if lang == "fr" else ":"} {x["answer"][lang]}'), ('h', w['mistakes'])]
        # one mistake per skill, 5 at most
        for m in [s['mistakes'][0] for s in a['skills'] if s['mistakes']][:5]:
            sep = ' : ' if lang == 'fr' else ': '
            blocks.append(('ul', [w['wrong'] + sep + m['wrong'][lang], w['right'] + sep + m['fix'][lang]]))
        blocks.append(('h', w['try']))
        for n, s in enumerate(tries, 1):
            sep = ' : ' if lang == 'fr' else ': '
            blocks += [('h3', f'{w["ex"]} {n}{sep}{s["title"][lang]}'), ('p', s['example']['problem'][lang]), ('p', w['hint'] + sep + s['hint'][lang]),
                       ('answer', [('ol', [y[lang] for y in s['example']['steps']]), ('p', w['result'] + sep + s['example']['answer'][lang])])]
        part = f' ({w["part"]} {a["part"]})' if a['part'] else ''
        out[lang] = {'title': w['wtitle'].format(c=c + part), 'desc': w['wdesc'].format(**words), 'blocks': blocks}
    return out


def article_page(a, iso, lang, queue):
    w, x = W[lang], a[lang]
    urls = {c: url(c, a['slug']) for c in LANGS}
    org = {'@type': 'Organization', '@id': f'{b.ROOT}/#org', 'name': 'Fhemt', 'url': f'{b.ROOT}/',
           'logo': {'@type': 'ImageObject', 'url': f'{b.ROOT}/icons/Icon-512.png'}}
    ld = {'@context': 'https://schema.org', '@type': 'BlogPosting', 'headline': x['title'], 'description': x['desc'], 'datePublished': iso,
          'dateModified': iso, 'inLanguage': lang, 'mainEntityOfPage': b.ROOT + urls[lang], 'url': b.ROOT + urls[lang],
          'image': f'{b.ROOT}/site/og-{lang}.png', 'author': org, 'publisher': org, 'isAccessibleForFree': True}
    src = ''.join(f'<li><a href="{e(s)}" dir="ltr">{e(s.split("/")[2])}</a></li>' for s in a['sources'])
    body = f"""<main class="w art"><article>
<h1>{rich(x['title'], lang)}</h1>
<p class="soft date"><time datetime="{iso}">{day(iso, lang)}</time> · Fhemt</p>
{render(x['blocks'], lang, queue)}
<h2>{e(w['sources'])}</h2>
<p class="soft">{e(w['own'])}</p>
{f'<ul>{src}</ul>' if src else ''}
<div class="cta"><p>{e(w['cta'])}</p><a class="btn a" href="{e(b.PLAY)}&amp;hl={lang}">{e(b.T[lang]['play'])}</a></div>
</article><p><a href="{url(lang)}">{e(w['all'])}</a></p></main>"""
    return b.shell(lang, urls, x['title'] + ' | Fhemt', x['desc'], dumps(ld), body, og='article', css=CSS)


def dumps(ld):
    return json.dumps(ld, ensure_ascii=False, indent=1).replace('</', '<\\/')


def index_page(posts, lang):
    w = W[lang]
    items = '\n'.join(f'<li class="card"><h2><a href="{url(lang, a["slug"])}">{rich(a[lang]["title"], lang)}</a></h2><p>{e(a[lang]["desc"])}</p>'
                      f'<p class="soft"><time datetime="{iso}">{day(iso, lang)}</time></p></li>' for iso, a in posts)
    ld = {'@context': 'https://schema.org', '@type': 'Blog', 'name': w['title'], 'description': w['desc'], 'url': b.ROOT + url(lang),
          'inLanguage': lang, 'publisher': {'@type': 'Organization', '@id': f'{b.ROOT}/#org', 'name': 'Fhemt', 'url': f'{b.ROOT}/'},
          'blogPost': [{'@type': 'BlogPosting', 'headline': a[lang]['title'], 'datePublished': iso, 'url': b.ROOT + url(lang, a['slug'])}
                       for iso, a in posts[:20]]}
    body = f'<main class="w art"><h1>{e(w["h1"])}</h1><p>{e(w["lede"])}</p>\n<ul class="list">\n{items}\n</ul></main>'
    return b.shell(lang, {c: url(c) for c in LANGS}, w['title'], w['desc'], dumps(ld), body, css=CSS)


def site(published=None, queue=None):
    """All blog files {path under web/: text} and the sitemap lines."""
    queue = queue or load('queue.json')
    known = {a['slug']: a for a in ARTICLES}
    known |= {a['id']: a for a in queue['articles']}
    posts = []
    for p in published or load('published.json'):
        a = known[p['id']]
        posts.append((p['date'], a if 'slug' in a else weekly(a)))
    posts = [x for _, x in sorted(enumerate(posts), key=lambda y: (y[1][0], y[0]), reverse=True)]  # newest first
    files = {url(c)[1:] + 'index.html': index_page(posts, c) for c in LANGS}
    for iso, a in posts:
        files |= {url(c, a['slug'])[1:] + 'index.html': article_page(a, iso, c, queue) for c in LANGS}
    urls = [(posts[0][0], {c: url(c) for c in LANGS})] + [(iso, {c: url(c, a['slug']) for c in LANGS}) for iso, a in posts]
    return files, urls


class _Tags(HTMLParser):
    VOID = {'meta', 'link', 'img', 'br', 'hr', 'input'}

    def __init__(self):
        super().__init__()
        self.stack, self.bad, self.text, self.links, self.h1, self.skip = [], [], [], [], 0, 0

    def handle_starttag(self, tag, attrs):
        if tag not in self.VOID:
            self.stack.append(tag)
        self.h1 += tag == 'h1'
        if tag == 'a':
            self.links.append(dict(attrs).get('href') or '')

    def handle_endtag(self, tag):
        if not self.stack or self.stack.pop() != tag:
            self.bad.append(tag)

    def handle_data(self, data):
        if not {'script', 'style', 'header', 'footer'} & set(self.stack) and 'body' in self.stack:
            self.text.append(data)


# Never in an article: closed streams, subjects that are not open, official-link claims, promises.
NEVER = ['العلوم الإسلامية', 'sciences islamiques', 'gestion et économie', 'lettres et philosophie', 'تسيير واقتصاد', 'آداب وفلسفة',
         'tu auras 20', 'réussite garantie', 'sujet probable', 'موضوع متوقع', 'النجاح مضمون', 'agréé par le ministère', 'whatsapp', 'واتساب']


def check(page, lang, paths):
    """Problems of one article page (empty list = good). paths = every address of the site."""
    p, bad = _Tags(), []
    p.feed(page)
    text = ' '.join(p.text)
    words = len(text.split())
    if p.bad or p.stack:
        bad.append(f'broken HTML {p.bad[:3]} {p.stack[:3]}')
    if p.h1 != 1:
        bad.append(f'{p.h1} h1')
    if not 240 <= words <= 4000:
        bad.append(f'{words} words')
    title, desc = (html.unescape(re.search(x, page).group(1)) for x in (r'<title>(.*?)</title>', r'<meta name="description" content="(.*?)">'))
    if not 15 <= len(title) <= 80 or not 60 <= len(desc) <= 200:
        bad.append(f'title {len(title)} or description {len(desc)} length')
    if sum('play.google.com' in x for x in p.links) != 1:
        bad.append('not exactly one Play Store link')
    for x in p.links:
        if x.startswith('/') and x not in paths:
            bad.append(f'dead link {x}')
        elif not x.startswith(('/', 'https://', 'mailto:')):
            bad.append(f'link {x}')
    letters, ar = len(re.findall(r'[^\W\d_]', text)), len(rules.ARABIC.findall(text))
    if (lang == 'ar') != (ar > letters * .5) or (lang == 'fr' and ar):
        bad.append('wrong language')
    if re.search(r'[\\^]|_\{|undefined|\bNone\b|\bTODO\b|�', text):
        bad.append('raw code in the text')
    ctx = json.loads((HERE.parent / 'marketing/rules/words.json').read_text(encoding='utf-8'))
    n = rules.norm(text)
    # Only whole phrases: single words like "faster", "fear" or "the only" are normal in a science or philosophy lesson.
    for w in [*[x for g in ('pressure', 'superlatives') for x in ctx[g][lang] if ' ' in x and x not in ('le seul', 'la seule')], *NEVER]:
        if rules._phrase_hit(n, w):
            bad.append(f'banned word: {w}')
    for ld in re.findall(r'<script type="application/ld\+json">(.*?)</script>', page, re.S):
        json.loads(ld)
    return bad
