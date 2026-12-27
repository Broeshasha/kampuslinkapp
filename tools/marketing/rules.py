"""Rule checker for the weekly marketing pack. Plain code, no AI. Runs on every drafted item BEFORE the founder sees it.

check_item(item, kind, ctx) -> list of problems (empty = clean). A problem is {"code": ..., "detail": ...}.
Codes: invented_number, internal_detail, pressure_word, superlative, competitor, missing_source, unknown_source, too_long, too_short,
       native_check_missing, real_student, bad_link, bad_field.

ctx (RuleContext) holds the word lists, the founder's whitelist of real numbers, the competitor list, the limits and
the facts sent to the AI (by source id). A number or a name that appears word for word in a fact the item cites is
not "invented" (it comes from our own public content); everything else needs the founder's whitelist.
"""
from __future__ import annotations

import json
import re
import unicodedata
from dataclasses import dataclass, field
from pathlib import Path

import mathcheck

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
NATIVE_MARK = 'NEEDS NATIVE CHECK'
ARABIC = re.compile(r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]')
URL = re.compile(r'(?:https?://|www\.)[^\s<>"\')\]]+', re.I)
_DIACRITICS = re.compile(r'[\u064B-\u065F\u0670\u0640]')  # harakat, superscript alef, tatweel
_DIGITS = str.maketrans('٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789')


def norm(text: str) -> str:
    """Lower case, Arabic/Persian digits -> 0-9, no Arabic diacritics, one kind of apostrophe and space."""
    t = unicodedata.normalize('NFKC', text or '').translate(_DIGITS)
    t = _DIACRITICS.sub('', t).replace('\u2019', "'").replace('\u00a0', ' ').replace('\u202f', ' ')
    t = re.sub(r'[إأآ]', 'ا', t)
    return re.sub(r'\s+', ' ', t).lower()


def _read_list(path: Path) -> list[str]:
    if not path.exists():
        return []
    out = []
    for line in path.read_text(encoding='utf-8').splitlines():
        line = line.strip()
        if line and not line.startswith('#'):
            out.append(line)
    return out


@dataclass
class RuleContext:
    words: dict
    limits: dict
    whitelist: list[str] = field(default_factory=list)
    competitors: list[str] = field(default_factory=list)
    allowed_domains: list[str] = field(default_factory=list)
    facts: dict = field(default_factory=dict)  # source id -> fact text (what the AI was given)

    @classmethod
    def load(cls, config: dict, facts: dict | None = None, repo: Path = REPO) -> 'RuleContext':
        words = json.loads((HERE / 'rules' / 'words.json').read_text(encoding='utf-8'))
        return cls(words=words, limits=config['limits'],
                   whitelist=_read_list(repo / 'docs' / 'marketing' / 'NUMBERS_WHITELIST.txt'),
                   competitors=_read_list(repo / 'docs' / 'marketing' / 'COMPETITORS.txt'),
                   allowed_domains=config.get('allowed_link_domains', []), facts=facts or {})


def _all_words(group: dict) -> list[str]:
    return [w for k, ws in group.items() if not k.startswith('_') for w in ws]


def _phrase_hit(text_n: str, phrase: str) -> bool:
    """Phrase match on word edges (so 'lazy' does not hit 'blazy', 'آية' needs to stand alone)."""
    p = norm(phrase)
    if not p:
        return False
    left = r'(?<![\w])' if p[0].isalnum() or p[0] == '_' else ''
    right = r'(?![\w])' if p[-1].isalnum() or p[-1] == '_' else ''
    # Arabic: allow the common one-letter prefixes و ف ب ل ك ال (wa-, fa-, bi-, li-, ka-, al-)
    if ARABIC.search(p):
        left = r'(?<![\w])(?:و|ف|ب|ل|ك|ال|وال|بال|لل)?'
    return re.search(left + re.escape(p) + right, text_n) is not None


def competitor_hit(text_n: str, name: str) -> bool:
    """A competitor name, tolerant to spaces / dashes / dots / camel case inside it ("Bac dz" = "Bac-DZ" = "BacDZ",
    "DeepBac" = "Deep Bac"), on word edges; Arabic names allow the one-letter prefixes (و ف ب ل ك ال)."""
    parts = [p for p in re.split(r'[\s\-_.]+|(?<=[a-z])(?=[A-Z])', name.strip()) if p]
    toks = [norm(p) for p in parts if norm(p)]
    if not toks:
        return False
    body = r'[\s\-_.]*'.join(re.escape(t) for t in toks)
    if ARABIC.search(toks[0]):
        left = r'(?<![\w])(?:و|ف|ب|ل|ك|ال|وال|بال|لل)?'
    else:
        left = r'(?<![\w])'
    return re.search(left + body + r'(?![\w])', text_n) is not None


def item_texts(item) -> list[str]:
    """Every human-readable string of an item (not ids, slugs, sources or flags)."""
    skip = {'sources', 'native_check', 'slug', 'lang', 'kind', 'id'}
    out: list[str] = []

    def walk(v, key=None):
        if key in skip:
            return
        if isinstance(v, str):
            out.append(v)
        elif isinstance(v, list):
            for x in v:
                walk(x)
        elif isinstance(v, dict):
            for k, x in v.items():
                walk(x, k)
    walk(item)
    return out


def _cited_text(item, ctx: RuleContext) -> str:
    return norm(' '.join(ctx.facts.get(s, '') for s in item.get('sources') or [] if isinstance(s, str)))


NUM = r'\d+(?:[.,]\d+)?'
PERCENT = re.compile(rf'({NUM})\s*(?:%|٪|pour ?cent|percent|per cent|بالمائة|بالمئة|في المائة|في المئة)', re.I)
# "X students", "plus de 1000 élèves", "10k users", "آلاف التلاميذ"
BIG_WORDS = r'(?:k|m|mille|milliers|thousand|thousands|million|millions|الف|الاف|آلاف|ألف|مليون)'


def _numbers_with_people(text_n: str, ctx: RuleContext) -> list[str]:
    people = sorted({norm(w) for w in _all_words(ctx.words['people_words'])}, key=len, reverse=True)
    alt = '|'.join(re.escape(p) for p in people)
    pat = re.compile(rf'(?:\+?\s*{NUM}\s*{BIG_WORDS}?|{BIG_WORDS})\s*(?:de |d\'|of |من )?(?:ال)?(?:{alt})(?![\w])', re.I)
    return [m.group(0).strip() for m in pat.finditer(text_n)]


def check_numbers(text_n: str, cited_n: str, ctx: RuleContext) -> list[dict]:
    allowed = [norm(w) for w in ctx.whitelist]
    probs = []
    for m in PERCENT.finditer(text_n):
        claim = m.group(0)
        if any(claim in a or a in claim for a in allowed if a):
            continue
        if claim in cited_n or re.search(rf'(?<![\d.,]){re.escape(m.group(1))}\s*(?:%|٪)', cited_n):
            continue
        probs.append({'code': 'invented_number', 'detail': f'percentage not in the whitelist or the source: "{claim}"'})
    for claim in _numbers_with_people(text_n, ctx):
        if any(a and (a in claim or claim in a) for a in allowed):
            continue
        num = re.search(NUM, claim)
        if num and re.search(rf'(?<![\d.,]){re.escape(num.group(0))}(?![\d.,])', cited_n):
            continue  # a founder-ticked public number, cited
        probs.append({'code': 'invented_number', 'detail': f'people count not in the whitelist: "{claim}"'})
    return probs


# "only 12 days left", "J-30", "باقي 10 أيام" (norm() already turned Arabic digits into 0-9)
COUNTDOWN = [re.compile(r'\b\d+\s*(?:days?|weeks?|jours?|semaines?)\s*(?:left|to go|remaining|restante?s?|avant le bac)\b'),
             re.compile(r'(?<![\w])j\s*-\s*\d+\b'),
             re.compile(r'\b(?:countdown|compte a rebours|compte à rebours)\b'),
             re.compile(r'\d+\s*(?:يوم|ايام|نهار|اسبوع|اسابيع|سيمانة)\s*(?:متبقي|متبقيه|متبقية|باقي|باقيه|باقية|على الباك|قبل الباك)'),
             re.compile(r'(?:باقي|بقات|بقاو|تبقى|يتبقى)\s*\d+\s*(?:يوم|ايام|نهار|اسبوع|اسابيع|سيمانة)'),
             re.compile(r'العد التنازلي')]


# an exercise named after a real session: "session 2017", "bac 2017", "sujet 2019", "دورة 2017", "باك 2017".
# Plain year ranges from the facts ("used in the bac between 2008 and 2026") stay allowed.
SESSION_CLAIM = [re.compile(r'\b(?:session|sujet|epreuve|épreuve|exam|paper)\s+(?:du\s+bac\s+)?(?:de\s+)?(?:19|20)\d\d\b'),
                 re.compile(r'\bbac(?:calaureat|calauréat)?\s+(?:19|20)\d\d\b'),
                 re.compile(r'(?:دوره|دورة|باك|بكالوريا|البكالوريا|موضوع)\s+(?:جوان\s+)?(?:19|20)\d\d')]


def check_mistakes(item: dict, ctx: RuleContext) -> list[dict]:
    """In a "common mistakes" section, every bullet must give the correction too (not only the mistake)."""
    m = ctx.words.get('mistakes', {})
    out = []
    for sec in item.get('sections') or []:
        if not isinstance(sec, dict) or not any(_phrase_hit(norm(str(sec.get('heading', ''))), h) for h in m.get('heading', [])):
            continue
        for b in (sec.get('bullets') or []):
            bn = norm(str(b))
            if not any((w in bn) if not w.isalpha() else _phrase_hit(bn, w) for w in m.get('fix', [])):
                out.append({'code': 'mistake_without_fix', 'detail': f'a mistake without its correction: "{str(b)[:60]}"'})
    return out


def check_item(item: dict, kind: str, ctx: RuleContext) -> list[dict]:
    if not isinstance(item, dict):
        return [{'code': 'bad_field', 'detail': 'item is not an object'}]
    probs: list[dict] = []
    texts = item_texts(item)
    raw = '\n'.join(texts)
    text_n = norm(raw)
    cited_n = _cited_text(item, ctx)

    probs += check_numbers(text_n, cited_n, ctx)

    for w in _all_words(ctx.words['pressure']):
        if _phrase_hit(text_n, w) and not _phrase_hit(cited_n, w):
            probs.append({'code': 'pressure_word', 'detail': f'fear/guilt/pressure word: "{w}"'})
    for w in _all_words(ctx.words['superlatives']):
        if _phrase_hit(text_n, w) and not _phrase_hit(cited_n, w):
            probs.append({'code': 'superlative', 'detail': f'superlative / ranking: "{w}"'})
    for w in _all_words(ctx.words.get('internal', {})):
        if _phrase_hit(text_n, w):
            probs.append({'code': 'internal_detail', 'detail': f'security / cost / engine detail: "{w}"'})
    for w in _all_words(ctx.words.get('rewards', {})):
        if _phrase_hit(text_n, w):
            probs.append({'code': 'reward_offer', 'detail': f'prize / money / reward (none for downloads, reviews or invites): "{w}"'})
    for rx in COUNTDOWN:
        m = rx.search(text_n)
        if m:
            probs.append({'code': 'pressure_word', 'detail': f'countdown: "{m.group(0)}"'})
    for w in _all_words(ctx.words.get('founder_face', {})):
        if _phrase_hit(text_n, w):
            probs.append({'code': 'founder_face', 'detail': f'never ask for or describe the founder\'s face: "{w}"'})
    paid = item.get('sponsored') is True or any(_phrase_hit(text_n, w) for w in _all_words(ctx.words.get('sponsored', {})))
    if paid and norm('#إشهار') not in text_n:
        probs.append({'code': 'sponsored_tag_missing', 'detail': 'a sponsored post must carry #إشهار'})
    bac = ctx.words.get('bac_style', {})
    for w in bac.get('real_claim', []):
        if _phrase_hit(text_n, w):
            probs.append({'code': 'real_bac_claim', 'detail': f'never claim a real bac paper: "{w}"'})
    for rx in SESSION_CLAIM:  # "bac 2017", "session 2019", "دورة 2017": an exercise never names a real session
        m = rx.search(text_n)
        if m:
            probs.append({'code': 'real_bac_claim', 'detail': f'never suggest a real bac paper or session: "{m.group(0)}"'})
    if item.get('lang') == 'fr':
        for w in ctx.words.get('french_vous', {}).get('fr', []):
            if _phrase_hit(text_n, w):
                probs.append({'code': 'french_vous', 'detail': f'French uses "tu", never "vous": "{w}"'})
    if kind == 'article':
        probs += check_mistakes(item, ctx)
    probs += mathcheck.check(texts)
    if kind == 'article' and item.get('kind') == 'bac_style' and bac.get('marker') and \
            not any(_phrase_hit(text_n, w) for w in bac['marker']):
        probs.append({'code': 'bac_style_missing', 'detail': 'a bac article must say "in the style of the bac" '
                                                             '(على نمط البكالوريا / dans le style du bac)'})
    for c in ctx.competitors:
        if competitor_hit(text_n, c):
            probs.append({'code': 'competitor', 'detail': f'competitor name: "{c}"'})

    rs = ctx.words['real_students']
    for w in rs['phrases'] + rs.get('places_next_to_person', []):
        if _phrase_hit(text_n, w):
            probs.append({'code': 'real_student', 'detail': f'points at a real student / review: "{w}"'})
    for name in rs['first_names']:
        if _phrase_hit(text_n, name) and not _phrase_hit(cited_n, name):
            probs.append({'code': 'real_student', 'detail': f'a first name (users are minors, no real people): "{name}"'})

    # sources
    srcs = item.get('sources')
    if not isinstance(srcs, list) or not [s for s in srcs if isinstance(s, str) and s.strip()]:
        probs.append({'code': 'missing_source', 'detail': 'no source id'})
    elif ctx.facts:
        unknown = [s for s in srcs if s not in ctx.facts]
        if unknown:
            probs.append({'code': 'unknown_source', 'detail': f'source ids not given to the AI: {unknown[:3]}'})

    # links: only our own domains and Google Play
    for u in URL.findall(raw):
        host = re.sub(r'^(?:https?://)?(?:www\.)?', '', u, flags=re.I).split('/')[0].lower()
        if not any(host == d or host.endswith('.' + d) for d in ctx.allowed_domains):
            probs.append({'code': 'bad_link', 'detail': f'link to an unknown site: {host}'})

    # native check: Arabic letters, or an Arabic / French / Darija item
    needs = bool(ARABIC.search(raw)) or item.get('lang') in ('ar', 'fr', 'darija')
    if needs and str(item.get('native_check', '')).strip().upper() != NATIVE_MARK:
        probs.append({'code': 'native_check_missing', 'detail': f'Arabic/French text must be marked {NATIVE_MARK}'})

    probs += check_lengths(item, kind, ctx.limits)
    # one problem per detail
    seen, out = set(), []
    for p in probs:
        if p['detail'] not in seen:
            seen.add(p['detail'])
            out.append(p)
    return out


SLUG = re.compile(r'^[a-z0-9]+(?:-[a-z0-9]+)*$')


def article_body(item: dict) -> str:
    parts = [item.get('title', ''), item.get('intro', '')]
    for s in item.get('sections') or []:
        if isinstance(s, dict):
            parts.append(s.get('heading', ''))
            parts += [p for p in s.get('paragraphs') or [] if isinstance(p, str)]
            parts += [p for p in s.get('steps') or [] if isinstance(p, str)]
            parts += [p for p in s.get('bullets') or [] if isinstance(p, str)]
    return '\n'.join(p for p in parts if isinstance(p, str))


def check_lengths(item: dict, kind: str, lim: dict) -> list[dict]:
    p = []

    def too_long(what, text, n):
        if len(text or '') > n:
            p.append({'code': 'too_long', 'detail': f'{what} is {len(text)} characters (max {n})'})

    if kind == 'article':
        for f in ('main_query', 'meta_title', 'meta_description', 'slug', 'title', 'intro', 'cta'):
            if not isinstance(item.get(f), str) or not item.get(f).strip():
                p.append({'code': 'bad_field', 'detail': f'missing {f}'})
        too_long('meta title', item.get('meta_title', ''), lim['meta_title'])
        too_long('meta description', item.get('meta_description', ''), lim['meta_description'])
        slug = item.get('slug', '') or ''
        if not SLUG.match(slug) or len(slug) > lim['slug']:
            p.append({'code': 'bad_field', 'detail': f'slug must be lowercase latin letters, digits and dashes (max {lim["slug"]})'})
        body = article_body(item)
        too_long('article', body, lim['article_body_max'])
        if len(body) < lim['article_body_min']:
            p.append({'code': 'too_short', 'detail': f'article is {len(body)} characters (min {lim["article_body_min"]})'})
        faq = item.get('faq')
        if not isinstance(faq, list) or not (lim['faq_min'] <= len(faq) <= lim['faq_max']) or \
                not all(isinstance(q, dict) and q.get('q') and q.get('a') for q in faq):
            p.append({'code': 'bad_field', 'detail': f'FAQ must have {lim["faq_min"]}-{lim["faq_max"]} questions with answers'})
        if item.get('lang') not in ('ar', 'fr', 'en'):
            p.append({'code': 'bad_field', 'detail': 'lang must be ar, fr or en'})
    elif kind == 'investor':
        too_long('investor update', item.get('text', ''), lim.get('investor', 3500))
    elif kind == 'decision':
        opts = item.get('options')
        if not item.get('question') or not isinstance(opts, list) or not 2 <= len(opts) <= 3 or \
                not all(isinstance(o, str) and o.strip() for o in opts):
            p.append({'code': 'bad_field', 'detail': 'a decision needs a question and 2-3 options'})
        else:
            too_long('question', item['question'], 250)
            for o in opts:
                too_long('option', o, 40)
    elif kind == 'linkedin':
        too_long('LinkedIn post', item.get('text', ''), lim['linkedin'])
    elif kind == 'telegram':
        too_long('Telegram post', item.get('text', ''), lim['telegram'])
    elif kind == 'caption':
        too_long('caption', item.get('caption', ''), lim['caption'])
        tags = item.get('hashtags') or []
        if len(tags) > lim['hashtags']:
            p.append({'code': 'too_long', 'detail': f'{len(tags)} hashtags (max {lim["hashtags"]})'})
    if kind in ('linkedin', 'telegram', 'investor') and not (item.get('text') or '').strip():
        p.append({'code': 'bad_field', 'detail': 'empty text'})
    return p
