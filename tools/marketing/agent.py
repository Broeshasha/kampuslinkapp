#!/usr/bin/env python3
"""FHEMT MARKETING AGENT - the weekly pack (Monday 07:00 Algiers, GitHub Actions; also "Run workflow" by hand).

  1. read docs/marketing/PLAYBOOK.md (+ NUMBERS_WHITELIST.txt, COMPETITORS.txt, VIDEOS_THIS_WEEK.txt)
  2. read real facts from the PUBLIC CDN only (facts.py)
  3. the free AI (Gemini, ai.py) drafts: 2 SEO articles, 2 LinkedIn posts, 5 Telegram posts, video captions
  4. the rule checker (rules.py, plain code) checks every item; a flagged item is redrafted ONCE (one AI call for all),
     still failing -> dropped with the reason
  5. ONE Pull Request on kampus-site: blog pages + blog index + sitemap + packs/PACK_<date>.md (merge = publish;
     the agent never merges)
  6. ONE Telegram line to the founder: "Your weekly pack is ready: <PR link>, N items, M flagged."

Runs: --dry-run (no GitHub, no Telegram, writes everything to --out), --fake-ai (no AI call; tests / dry runs).
Failure: on the LAST try of the day (--final, or a manual run) the founder gets one Telegram line; earlier tries
stay quiet because a later try comes. Never a loop: at most 3 scheduled tries on Monday, each one small.

  python tools/marketing/agent.py --dry-run --fake-ai --out _marketing_out
  python tools/marketing/agent.py --dry-run --fake-ai --local-cdn C:/kampuslink-content/_cdn_out --out _mk
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import ai as ai_mod  # noqa: E402
import facts as F  # noqa: E402
import notify  # noqa: E402
import prompts as P  # noqa: E402
import rules as R  # noqa: E402
import chart as C  # noqa: E402
import decisions as D  # noqa: E402
import journey as J  # noqa: E402
import site_pages as S  # noqa: E402

REPO = HERE.parents[1]
ALGIERS = dt.timezone(dt.timedelta(hours=1))


def algiers_today() -> dt.date:
    return dt.datetime.now(ALGIERS).date()


def load_config(path=None) -> dict:
    return json.loads(Path(path or HERE / 'config.json').read_text(encoding='utf-8'))


def read_playbook(repo: Path = REPO) -> str:
    p = repo / 'docs' / 'marketing' / 'PLAYBOOK.md'
    text = p.read_text(encoding='utf-8')
    return re.sub(r'<!--.*?-->', '', text, flags=re.S).strip()


def read_videos(repo: Path = REPO) -> list[str]:
    p = repo / 'docs' / 'marketing' / 'VIDEOS_THIS_WEEK.txt'
    return R._read_list(p)[:6] if p.exists() else []


# ------------------------------------------------------------------ drafting + checking

class Pack:
    def __init__(self):
        self.items: list[dict] = []     # {"kind", "item", "facts", "problems_fixed": [...]}
        self.dropped: list[dict] = []   # {"kind", "title", "reasons": [...]}
        self.flagged = 0
        self.notes: list[str] = []

    def kept(self, kind):
        return [x for x in self.items if x['kind'] == kind]


def _title_of(kind, item) -> str:
    if not isinstance(item, dict):
        return kind
    t = item.get('title') or item.get('text') or item.get('caption') or kind
    return (t[:70] + '…') if len(t) > 70 else t


def draft(ai, config: dict, playbook: str, topics: list, social: dict, english: dict, videos: list[str],
          ctx_base: R.RuleContext, journey_in: dict | None = None) -> Pack:
    """journey_in (build in public, only when God mode gave a public snapshot):
    {"facts": {...}, "week": N, "month": "December 2026" or None (monthly investor update)}."""
    system = P.system_text(playbook)
    lim, cnt = config['limits'], config['counts']
    pack = Pack()
    drafts: list[dict] = []  # {"kind", "item", "facts"}

    def ask(prompt, what):
        try:
            return ai.generate(system, prompt)
        except ai_mod.QuotaError:
            raise
        except ai_mod.AIError as e:
            pack.dropped.append({'kind': what, 'title': what, 'reasons': [f'the AI failed: {e}']})
            return None

    for t in topics:
        name = config['subject_names'][t.subject][t.lang]
        a = ask(P.article_prompt(t, name, config['play_url'], lim), 'article')
        if isinstance(a, dict):
            a.setdefault('lang', t.lang)
            a['_topic'] = {'subject': t.subject, 'skill': t.skill, 'kind': t.kind}
            drafts.append({'kind': 'article', 'item': a, 'facts': t.facts})
    li = ask(P.linkedin_prompt(english, cnt['linkedin'], lim['linkedin']), 'linkedin')
    for x in (li or {}).get('posts', [])[:cnt['linkedin']] if isinstance(li, dict) else []:
        drafts.append({'kind': 'linkedin', 'item': x, 'facts': english})
    tg = ask(P.telegram_prompt(social, cnt['telegram'], lim['telegram'], config['play_url']), 'telegram')
    for x in (tg or {}).get('posts', [])[:cnt['telegram']] if isinstance(tg, dict) else []:
        drafts.append({'kind': 'telegram', 'item': x, 'facts': social})
    cap = ask(P.captions_prompt(social, videos, cnt['captions_default'], lim), 'captions')
    for x in (cap or {}).get('videos', [])[:max(len(videos), cnt['captions_default'])] if isinstance(cap, dict) else []:
        drafts.append({'kind': 'caption', 'item': x, 'facts': social})
    if journey_in:
        jf = journey_in['facts']
        jr = ask(P.journey_prompt(jf, journey_in['week'], lim), 'journey')
        if isinstance(jr, dict):
            for key, kind in (('linkedin', 'journey_linkedin'), ('telegram', 'journey_telegram')):
                if isinstance(jr.get(key), dict):
                    drafts.append({'kind': kind, 'item': jr[key], 'facts': jf})
        if journey_in.get('month'):
            inv = ask(P.investor_prompt(jf, journey_in['month'], lim['investor']), 'investor')
            if isinstance(inv, dict):
                drafts.append({'kind': 'investor', 'item': inv, 'facts': jf})
        dq = ask(P.decisions_prompt(jf), 'decisions')
        for x in (dq or {}).get('questions', [])[:3] if isinstance(dq, dict) else []:
            drafts.append({'kind': 'decision', 'item': x, 'facts': jf})

    def check(d):
        ctx = R.RuleContext(**{**ctx_base.__dict__, 'facts': d['facts']})
        item = {k: v for k, v in d['item'].items() if not k.startswith('_')} if isinstance(d['item'], dict) else d['item']
        return R.check_item(item, BASE_KIND.get(d['kind'], d['kind']), ctx)

    flagged = []
    for d in drafts:
        probs = check(d)
        if probs:
            flagged.append({**d, 'problems': probs})
        else:
            pack.items.append({**d, 'problems_fixed': []})
    pack.flagged = len(flagged)

    if flagged:
        all_facts = {}
        for f in flagged:
            all_facts.update(f['facts'])
        fixed = {}
        try:
            ans = ai.generate(system, P.redraft_prompt(
                [{'kind': f['kind'], 'item': {k: v for k, v in f['item'].items() if not k.startswith('_')},
                  'problems': f['problems']} for f in flagged], all_facts))
            for x in (ans or {}).get('items', []) if isinstance(ans, dict) else []:
                if isinstance(x, dict) and isinstance(x.get('n'), int) and isinstance(x.get('item'), dict):
                    fixed[x['n']] = x['item']
            err = None
        except ai_mod.AIError as e:  # quota too: the clean items still go out
            err = f'redraft failed: {e}'
        for n, f in enumerate(flagged):
            new = fixed.get(n)
            if new is None:
                pack.dropped.append({'kind': f['kind'], 'title': _title_of(f['kind'], f['item']),
                                     'reasons': [err or 'the AI gave no redraft'] + [p['detail'] for p in f['problems']]})
                continue
            if f['kind'] == 'article':
                new.setdefault('lang', f['item'].get('lang'))
                new['_topic'] = f['item'].get('_topic')
            d2 = {'kind': f['kind'], 'item': new, 'facts': f['facts']}
            probs2 = check(d2)
            if probs2:
                pack.dropped.append({'kind': f['kind'], 'title': _title_of(f['kind'], new),
                                     'reasons': [p['detail'] for p in probs2]})
            else:
                pack.items.append({**d2, 'problems_fixed': [p['detail'] for p in f['problems']]})
    pack.items.sort(key=lambda x: ORDER[x['kind']])
    return pack


BASE_KIND = {'journey_linkedin': 'linkedin', 'journey_telegram': 'telegram'}  # same length rules
ORDER = {'article': 0, 'linkedin': 1, 'telegram': 2, 'caption': 3, 'journey_linkedin': 4, 'journey_telegram': 5,
         'investor': 6, 'decision': 7}


# ------------------------------------------------------------------ site files + pack markdown

def unique_slug(slug: str, taken: set) -> str:
    s, n = slug, 2
    while s in taken:
        s = f'{slug[:55]}-{n}'
        n += 1
    taken.add(s)
    return s


def build_files(pack: Pack, config: dict, existing: list[dict], date: dt.date, pr_note: str = '',
                journey_snap: dict | None = None, journey_old: list | None = None, week: int | None = None,
                month: str | None = None) -> dict:
    files: dict[str, bytes] = {}
    journey_day = None
    if journey_snap is not None:  # build in public: chart (packs/, not served) + the public timeline page
        files[f'packs/charts/building-fhemt-week-{week}.svg'] = C.svg(journey_snap, week).encode('utf-8')
        png = C.png(journey_snap, week)
        if png:
            files[f'packs/charts/building-fhemt-week-{week}.png'] = png
        timeline = S.merge_journey(journey_old or [], journey_snap)
        files['blog/journey.json'] = (json.dumps(timeline, ensure_ascii=False, indent=1) + '\n').encode('utf-8')
        files['blog/journey/index.html'] = S.render_journey(timeline, config).encode('utf-8')
        journey_day = date.isoformat()
    elif journey_old:
        journey_day = max((x.get('date', '') for x in journey_old), default=None) or None
    for x in pack.kept('investor'):
        files[f'packs/INVESTOR_UPDATE_{date.strftime("%Y-%m")}.md'] = (
            f'# Investor update - {month or date.strftime("%B %Y")} (DRAFT)\n\n'
            '> Draft by the marketing agent from your PUBLIC numbers only. Edit it, then send it yourself.\n\n'
            + x['item'].get('text', '').strip() + '\n').encode('utf-8')
    entries = [x for x in existing if isinstance(x, dict) and x.get('slug')]
    taken = {x['slug'] for x in entries}
    for x in pack.kept('article'):
        a = x['item']
        a['slug'] = unique_slug(a['slug'], taken)
        files[f"blog/{a['slug']}/index.html"] = S.render_article(a, config, date).encode('utf-8')
        entries.append({'slug': a['slug'], 'lang': a['lang'], 'title': a['title'],
                        'description': a['meta_description'], 'date': date.isoformat()})
    files['blog/articles.json'] = (json.dumps(entries, ensure_ascii=False, indent=1) + '\n').encode('utf-8')
    files['blog/index.html'] = S.render_index(entries, config).encode('utf-8')
    files['sitemap.xml'] = S.render_sitemap(entries, config, date, journey_day).encode('utf-8')
    files[f'packs/PACK_{date.isoformat()}.md'] = pack_markdown(pack, config, date, pr_note, week).encode('utf-8')
    return files


def _block(text: str) -> str:
    return '```text\n' + (text or '').replace('```', "'''").strip() + '\n```\n'


def pack_markdown(pack: Pack, config: dict, date: dt.date, note: str = '', week: int | None = None) -> str:
    n = len(pack.items)
    out = [f'# Weekly pack {date.isoformat()}\n',
           f'{n} items ready, {pack.flagged} flagged by the rule checker, {len(pack.dropped)} dropped.\n',
           '**Arabic, Darija and French text: NEEDS NATIVE CHECK** before you publish or post it.\n',
           'Nothing is posted anywhere by the agent. Merge this PR = the blog articles go live. '
           'Social posts: copy them by hand (the copy button at the top right of each grey box).\n']
    if note:
        out.append(f'> {note}\n')
    arts = pack.kept('article')
    out.append(f'\n## 1. Blog articles ({len(arts)})\n')
    for x in arts:
        a = x['item']
        out.append(f"### {a['title']}\n- Page after merge: {S.url(config, '/blog/' + a['slug'] + '/')}\n"
                   f"- Language: {a['lang']} · type: {(a.get('_topic') or {}).get('kind', '')} · "
                   f"subject: {(a.get('_topic') or {}).get('subject', '')}\n"
                   f"- Main search query: {a['main_query']}\n- Meta title ({len(a['meta_title'])}): {a['meta_title']}\n"
                   f"- Meta description ({len(a['meta_description'])}): {a['meta_description']}\n"
                   f"- Sources: {', '.join(a.get('sources') or [])}\n"
                   + (f"- Fixed by the redraft: {'; '.join(x['problems_fixed'])}\n" if x['problems_fixed'] else ''))
    for kind, head in (('linkedin', '2. LinkedIn posts (English)'), ('telegram', '3. Telegram posts (Darija)')):
        items = pack.kept(kind)
        out.append(f'\n## {head} ({len(items)})\n')
        for i, x in enumerate(items, 1):
            out.append(f'### {kind.capitalize()} {i}\n' + _block(x['item'].get('text', '')) +
                       f"Sources: {', '.join(x['item'].get('sources') or [])}\n")
    caps = pack.kept('caption')
    out.append(f'\n## 4. Video captions ({len(caps)})\n')
    for i, x in enumerate(caps, 1):
        v = x['item']
        out.append(f"### Video {i}: {v.get('title', '')}\n" +
                   _block(v.get('caption', '') + '\n\n' + ' '.join(v.get('hashtags') or [])) +
                   f"Sources: {', '.join(v.get('sources') or [])}\n")
    jl, jt = pack.kept('journey_linkedin'), pack.kept('journey_telegram')
    if jl or jt:
        out.append(f'\n## 5. Building Fhemt - Week {week} (Spark)\n'
                   f'Chart: `packs/charts/building-fhemt-week-{week}.png` (public numbers only; attach it to both posts). '
                   'The public timeline page /blog/journey/ is updated by this PR.\n')
        for head, items in (('LinkedIn (English)', jl), ('Telegram (Darija)', jt)):
            for x in items:
                out.append(f'### {head}\n' + _block(x['item'].get('text', '')) +
                           f"Sources: {', '.join(x['item'].get('sources') or [])}\n")
    inv = pack.kept('investor')
    if inv:
        out.append(f'\n## 6. Monthly investor update (draft)\nIn `packs/INVESTOR_UPDATE_{date.strftime("%Y-%m")}.md`. '
                   'You edit it and send it yourself.\n')
    dqs = pack.kept('decision')
    if dqs:
        out.append('\n## 7. Monday decision questions\nSent to you on Telegram with buttons (your answer only goes '
                   'into your God mode decision log; nothing in the app changes).\n')
        for x in dqs:
            q = x['item']
            out.append(f"- **{q['question']}** Options: {' / '.join(q['options'])}. Why: {q.get('why', '')}\n")
    out.append(f'\n## 8. Dropped by the rule checker ({len(pack.dropped)})\n')
    if not pack.dropped:
        out.append('None.\n')
    for d in pack.dropped:
        out.append(f"- **{d['kind']}** \"{d['title']}\": " + '; '.join(d['reasons']) + '\n')
    out.append('\n## Sources\nEvery source id is a public Fhemt file on files.kampus-link.com '
               '(path before "#"), and the key inside it (after "#"). "journey#..." = an item you marked public '
               'in God mode.\n')
    return '\n'.join(out)


def pr_body(pack: Pack, date: dt.date, note: str = '') -> str:
    arts = pack.kept('article')
    lines = [f'Weekly pack {date.isoformat()} from the marketing agent: {len(pack.items)} items, '
             f'{pack.flagged} flagged, {len(pack.dropped)} dropped.', '',
             '**Merge = publish the blog articles.** Close = publish nothing. The agent never merges.', '',
             '- [ ] Arabic / French text read by a native speaker (NEEDS NATIVE CHECK)',
             '- [ ] Facts look right (sources listed in the pack file)', '',
             f'Social posts and captions: `packs/PACK_{date.isoformat()}.md` (copy by hand; this file is not '
             'published on the website).', '', 'New pages:']
    lines += [f"- `blog/{x['item']['slug']}/` ({x['item']['lang']}): {x['item']['title']}" for x in arts] or ['- none']
    if note:
        lines += ['', note]
    lines += ['', '🤖 Drafted by the Fhemt marketing agent (free AI) and checked by the rule checker (plain code).']
    return '\n'.join(lines)


# ------------------------------------------------------------------ the fake AI (dry runs and tests)

def fake_answer(system: str, prompt: str):
    ids = re.findall(r'^\[([^\]\n]+)\]$', prompt, re.M)
    task = re.search(r'^TASK=(\w+)', prompt, re.M).group(1)
    src = ids[:2] or ['none']
    if task == 'article':
        lang = re.search(r'"lang": "(\w+)"', prompt).group(1)
        kind = re.search(r'"kind": "(\w+)"', prompt).group(1)
        para = {'ar': 'هذه فقرة تجريبية من الذكاء الاصطناعي المزيف، تشرح الفكرة الأساسية خطوة بخطوة. ',
                'fr': 'Ceci est un paragraphe de test du faux modèle : il explique l\'idée clé pas à pas. ',
                'en': 'This is a test paragraph from the fake AI: it explains the key idea step by step. '}[lang]
        return {'lang': lang, 'kind': kind, 'main_query': f'test query {kind}', 'meta_title': f'Test {kind} {lang}',
                'meta_description': 'A short test description for the dry run.', 'slug': f'test-{kind}-{lang}'.replace('_', '-'),
                'title': {'ar': 'مقال تجريبي', 'fr': 'Article de test', 'en': 'Test article'}[lang] + f' ({kind})',
                'intro': para + ({'ar': ' تمرين على نمط البكالوريا، من كتابة فهمت.', 'fr': ' Exercice dans le style du bac, écrit par Fhemt.',
                                  'en': ' An exercise in the style of the bac, written by Fhemt.'}[lang] if kind == 'bac_style' else ''),
                'sections': [{'heading': f'Part {i}', 'paragraphs': [para * 6],
                                             'steps': ['1', '2'] if i == 1 else []} for i in range(1, 4)],
                'faq': [{'q': f'Q{i}?', 'a': f'A{i}.'} for i in range(1, 4)],
                'cta': 'Fhemt is free on Google Play.', 'sources': src, 'native_check': P.NATIVE}
    if task == 'linkedin':
        return {'posts': [{'text': f'Build-in-public test post {i}: we turned a common bac mix-up into a 1-minute '
                                   f'explanation. #edtech', 'sources': src[:1]} for i in range(1, 3)]}
    if task == 'telegram':
        return {'posts': [{'text': f'Spark ✨ يقولك: منشور تجريبي {i}، فهمت؟', 'sources': src[:1],
                           'native_check': P.NATIVE} for i in range(1, 6)]}
    if task == 'captions':
        return {'videos': [{'title': f'Test clip {i}', 'caption': 'Spark يشرح غلطة معروفة ✨', 'hashtags': ['#bac', '#fhemt'],
                            'sources': src[:1], 'native_check': P.NATIVE} for i in range(1, 4)]}
    if task == 'journey':
        return {'linkedin': {'text': 'Spark here: this week we shipped one thing and learned one lesson. #buildinpublic',
                             'sources': src[:1]},
                'telegram': {'text': 'Spark ✨: هاد السمانة خدمنا وتعلمنا حاجة. فهمت؟', 'sources': src[:1],
                             'native_check': P.NATIVE}}
    if task == 'investor':
        return {'text': '## Growth\nNothing public to report this month.\n## Next month\n[Founder: add your plan]',
                'sources': src[:1]}
    if task == 'decisions':
        return {'questions': [{'question': f'Test question {i}?', 'options': ['Option A', 'Option B'],
                               'why': 'From the public facts.', 'sources': src[:1]} for i in (1, 2)]}
    if task == 'redraft':
        items = json.loads(prompt.split('ITEMS:\n', 1)[1].split('\n\nReturn JSON', 1)[0])
        return {'items': [{'n': x['n'], 'item': x['item']} for x in items]}
    raise ai_mod.AIError('fake AI: unknown task')


# ------------------------------------------------------------------ main

def load_journey(args, env) -> tuple[dict | None, str]:
    """God mode's PUBLIC snapshot only. Dry runs never call God mode (use --journey-json for a test file)."""
    path = getattr(args, 'journey_json', None)
    if path:
        snap = J.clean(json.loads(Path(path).read_text(encoding='utf-8')))
        return snap, '' if snap else 'the test snapshot file is not a public snapshot'
    if args.dry_run:
        return None, 'dry run (God mode not called)'
    try:
        return J.GodMode(env).snapshot()
    except J.JourneyError as e:
        return None, f'God mode not reachable ({e})'


def ask_decisions(pack: Pack, date: dt.date, week, env) -> None:
    """Register the AI's decision questions in God mode, then one Telegram message per question with buttons.
    Any failure: one line to the founder, the pack itself is already done."""
    qs = [x['item'] for x in pack.kept('decision')]
    if not qs:
        return
    god, bot = J.GodMode(env), D.Bot(env)
    if not (god.ready and bot.ready):
        print('decision questions not sent: JOURNEY_KEY or Telegram secrets missing')
        return
    clean_qs = [{'question': q['question'], 'options': q['options'][:3], 'why': q.get('why', '')} for q in qs]
    try:
        ids = god.propose(date.isoformat(), clean_qs)
        sent = D.send_questions(bot, clean_qs, ids, week)
        print(f'decision questions sent: {sent}/{len(qs)}')
    except Exception as e:
        notify.send(f'Monday questions not sent ({type(e).__name__}). The pack is fine.', env=env)


def collect_answers(env=os.environ) -> int:
    """Option B (agreed with God mode): forward the founder's button presses to the decision log. Quiet."""
    god, bot = J.GodMode(env), D.Bot(env)
    if not (god.ready and bot.ready):
        print('answers: JOURNEY_KEY or Telegram secrets missing - skipped')
        return 0
    r = D.collect(bot, god)
    print(f"answers: {r['recorded']} recorded, {r['failed']} to retry, {r['ignored']} ignored {r['note']}")
    return 0


def run(args, env=os.environ) -> int:
    if getattr(args, 'collect_answers', False):
        return collect_answers(env)
    config = load_config(getattr(args, 'config', None))
    day = dt.date.fromisoformat(args.date) if args.date else algiers_today()
    date = F.monday_of(day) if not args.date else day
    branch = f'pack/{date.isoformat()}'
    final = args.final or args.manual
    out = Path(args.out) if args.out else None
    site = None
    note = ''
    try:
        playbook = read_playbook()
        if not args.dry_run:
            import github_site as G
            site = G.SiteRepo(config['site_repo'], env.get('KAMPUS_SITE_TOKEN'))
            open_packs = site.open_pack_prs()
            mine = [p for p in open_packs if p['head']['ref'] == branch or p['head']['ref'].startswith(branch + '-')]
            if site.branch_exists(branch) and not args.rebuild:
                print(f'{branch} already exists: this week\'s pack was made. Only the decision answers are collected.')
                return collect_answers(env)
            if args.rebuild:
                for p in mine:
                    site.close_pr(p['number'], 'Closed by the marketing agent: rebuilt on the newest main by hand.')
                k = 2
                while site.branch_exists(f'{branch}-{k}'):
                    k += 1
                branch = branch if not site.branch_exists(branch) else f'{branch}-{k}'
            older = [p for p in open_packs if p not in mine]
            if older:
                note = ('Older pack still open: ' + ', '.join(p['html_url'] for p in older) +
                        '. Merge or close it first. If this PR then shows a conflict, press "Run workflow" with '
                        '"rebuild" ticked.')
        cdn = F.Cdn(config['cdn_base'], config['cdn_allowed_prefixes'], Path(args.local_cdn) if args.local_cdn else None)
        topics = F.pick_topics(cdn, config, date)
        social, english = F.social_facts(cdn, topics), F.english_facts(cdn, topics)
        if args.fake_ai:
            the_ai = ai_mod.FakeAI(fake_answer)
        else:
            the_ai = ai_mod.GeminiAI(config, env.get('GEMINI_API_KEY'))
        ctx = R.RuleContext.load(config)
        snap, jnote = load_journey(args, env)
        week = J.week_number(snap, date, config['journey_start']) if snap else None
        month = date.strftime('%B %Y') if snap and (date.day <= 7 or getattr(args, 'investor', False)) else None
        journey_in = {'facts': J.facts(snap), 'week': week, 'month': month} if snap else None
        if jnote:
            note = (note + '\n' if note else '') + f'Building Fhemt part skipped: {jnote}.'
        if not R.mathcheck.HAVE_SYMPY:
            note = (note + '\n' if note else '') + 'Math re-check skipped (sympy not installed): check every formula by hand.'
        pack = draft(the_ai, config, playbook, topics, social, english, read_videos(), ctx, journey_in)
        if not pack.items:
            raise ai_mod.AIError('every item was dropped: ' + '; '.join(
                f"{d['kind']}: {d['reasons'][0]}" for d in pack.dropped[:3]))
        existing, jold = [], []
        if site:
            raw = site.read_text('blog/articles.json')
            if raw is None:
                raise G.GitHubError('kampus-site has no blog/articles.json yet (merge the blog foundation PR first)')
            existing = json.loads(raw)
            jold = json.loads(site.read_text('blog/journey.json') or '[]')
        elif out and (out / 'site' / 'blog' / 'articles.json').exists():
            existing = json.loads((out / 'site' / 'blog' / 'articles.json').read_text(encoding='utf-8'))
        files = build_files(pack, config, existing, date, note, snap, jold, week, month)
        n, m = len(pack.items), pack.flagged
        summary = f'{n} items, {m} flagged' + (f' ({len(pack.dropped)} dropped)' if pack.dropped else '')
        title = f'Weekly pack {date.isoformat()}: {summary}'
        print(f'AI calls: {the_ai.calls} (model {the_ai.used_model})')
        if args.dry_run:
            out = out or Path('_marketing_out')
            for p, b in files.items():
                (out / 'site' / p).parent.mkdir(parents=True, exist_ok=True)
                (out / 'site' / p).write_bytes(b)
            (out / 'PR_BODY.md').write_text(pr_body(pack, date, note), encoding='utf-8')
            (out / 'TELEGRAM.txt').write_text(f'Your weekly pack is ready: <PR link>, {summary}.\n\n' + '\n\n'.join(
                D.question_text(x['item'], week) + '\nButtons: ' + ' | '.join(x['item']['options'])
                for x in pack.kept('decision')), encoding='utf-8')
            if isinstance(the_ai, ai_mod.FakeAI):
                (out / 'PROMPTS_SENT.txt').write_text('\n\n=====\n\n'.join(the_ai.prompts), encoding='utf-8')
            print(f'DRY RUN: nothing sent. {title}. Files in {out}')
            return 0
        pr = site.open_pr(branch, files, title, pr_body(pack, date, note),
                          f'Weekly pack {date.isoformat()} (marketing agent): {summary}')
        msg = f"Your weekly pack is ready: {pr['html_url']}, {summary}."
        if note:
            msg += '\n' + note
        notify.send(msg, env=env)
        print(msg)
        ask_decisions(pack, date, week, env)
        return 0
    except ai_mod.QuotaError as e:
        print(f'quota: {e}')
        if final:
            notify.send(f'Pack delayed: the free AI quota is used up ({date.isoformat()}). It tries again next '
                        f'Monday, or press "Run workflow" tomorrow.', env=env)
        else:
            print('not the last try of the day: a later try will run (no message)')
        return 0
    except Exception as e:  # FactsError, AIError, GitHubError, anything: one calm line, no loop
        what = f'{type(e).__name__}: {e}'
        print(f'failed: {what}')
        if final and not args.dry_run:
            notify.send(f'The weekly pack failed ({what[:300]}). Nothing was published. Tell Claude if it '
                        f'happens again.', env=env)
        return 1 if args.dry_run else 0


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description='Fhemt weekly marketing pack')
    ap.add_argument('--dry-run', action='store_true', help='no GitHub, no Telegram: write files to --out')
    ap.add_argument('--fake-ai', action='store_true', help='no AI call (test answers)')
    ap.add_argument('--local-cdn', help='read the CDN files from a local folder (same paths)')
    ap.add_argument('--out', help='output folder for a dry run (default _marketing_out)')
    ap.add_argument('--date', help='pack date YYYY-MM-DD (default: this Monday, Algiers)')
    ap.add_argument('--final', action='store_true', help='last scheduled try today: tell the founder on failure')
    ap.add_argument('--manual', action='store_true', help='run by hand (always tell the founder on failure)')
    ap.add_argument('--config', help='another config.json (tests)')
    ap.add_argument('--journey-json', help='a test public snapshot file instead of God mode (dry runs)')
    ap.add_argument('--investor', action='store_true', help='make the monthly investor update this week too')
    ap.add_argument('--collect-answers', action='store_true', help='only forward decision button presses (Option B)')
    ap.add_argument('--rebuild', action='store_true', help='close this week\'s pack PR and make a fresh one')
    return run(ap.parse_args(argv))


if __name__ == '__main__':
    sys.exit(main())
