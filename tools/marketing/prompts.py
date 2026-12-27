"""Prompt texts for the free AI. Only the playbook (docs/marketing/PLAYBOOK.md) and public CDN facts go in.
Every prompt starts with a line "TASK=<name>" (the fake AI in tests answers by that line)."""
from __future__ import annotations

import json

NATIVE = 'NEEDS NATIVE CHECK'

KIND_TEXT = {
    'lesson_summary': 'a clear lesson summary of the skill: the key idea, how to use it, the common mix-ups and how to '
                      'avoid them, one short worked example from the facts',
    'bac_style': 'a bac-style exercise WRITTEN BY FHEMT (use the worked example or the practice question from the facts) '
                 'with OUR OWN step-by-step correction. Say clearly it is an exercise "in the style of the bac", written '
                 'by Fhemt, NOT the real bac paper: write the exact words "على نمط البكالوريا" (Arabic) or '
                 '"dans le style du bac" (French) in the intro. You may say in which bac years the skill was used (from the facts)',
    'revision_tips': 'practical revision tips for this skill: what to check, the common mix-ups and their fixes, '
                     'a 10-minute revision plan, one practice question from the facts with its explanation',
}
LANG_TEXT = {'ar': 'Modern Standard Arabic (as students type it into Google), right to left',
             'fr': 'French (as Algerian students type it into Google)', 'en': 'English'}


def system_text(playbook: str) -> str:
    return f"""You draft marketing content for Fhemt (فهمت), a free bac study app for students in Algeria.
Follow the PLAYBOOK below. The rules in section 7 are absolute.

Absolute rules (a code checker rejects any draft that breaks them):
- Use ONLY the FACTS given in the task. Never invent a fact, a number, a percentage, a ranking, a person or a quote.
- No "X students", no %, no download counts, no reviews, no testimonials. Never name or describe a real student.
- No fear, guilt, pressure or urgency. No "best", "#1", "the only", "guaranteed". No competitor names.
- Never promise a grade or bac success. Kind, light humour only.
- No prizes, money, gifts, contests or rewards of any kind (not for downloads, reviews, invites or anything else).
- No countdowns ("only X days left", "J-30"). Never ask for, show or describe the founder's face.
- These are organic posts, not ads. If the founder later pays to sponsor one on another channel, he adds #إشهار.
- Every item lists in "sources" the ids of the facts it uses (ids exactly as given).
- Links: only https://site.kampus-link.com, https://kampus-link.com or the Google Play link given.
- Every item with Arabic or French text has "native_check": "{NATIVE}".
- Answer with JSON only, exactly the shape asked.

PLAYBOOK:
{playbook}
"""


def _facts_block(facts: dict) -> str:
    return '\n\n'.join(f'[{sid}]\n{text}' for sid, text in facts.items())


def article_prompt(topic, subject_name: str, play_url: str, limits: dict) -> str:
    return f"""TASK=article
Write ONE SEO blog article in {LANG_TEXT[topic.lang]}.
Subject: {subject_name}. Article type: {KIND_TEXT[topic.kind]}.
Readers: bac students (minors). Plain, friendly, useful on its own. Math as plain text (e.g. e^(a+b), x²).

FACTS (the only facts you may use):
{_facts_block(topic.facts)}

Return JSON:
{{"lang": "{topic.lang}", "kind": "{topic.kind}",
 "main_query": "the ONE search query this page answers, as a student types it",
 "meta_title": "max {limits['meta_title']} characters, contains the main query",
 "meta_description": "max {limits['meta_description']} characters",
 "slug": "lowercase latin words with dashes, max {limits['slug']} characters (latin even for Arabic)",
 "title": "the H1 title", "intro": "2-3 sentences",
 "sections": [{{"heading": "...", "paragraphs": ["..."], "steps": ["optional numbered steps"], "bullets": ["optional"]}}],
 "faq": [{{"q": "...", "a": "..."}}]  (between {limits['faq_min']} and {limits['faq_max']} questions),
 "cta": "one soft sentence inviting to try Fhemt for free on Google Play ({play_url}), no pressure",
 "sources": ["fact ids used"], "native_check": "{NATIVE}"}}
Rules for this article:
- French: speak to the student with "tu" (tu, ton, tes, "Lis", "Apprends"), NEVER "vous" / "votre" / "Apprenez".
- Never name a real bac session or year for an exercise ("session spéciale 2017", "bac 2019", "دورة 2017"): our
  exercises are our own, "in the style of the bac". Years only as "this skill came up in the bac between ... and ...".
- A "common mistakes" section: each bullet gives the mistake AND its correction in the same bullet
  (Arabic "... والتصحيح: ...", French "... Correction : ...").
- Math: every "=" you write must be exactly true; write each step in full (x² − 2x − 3, not x − 2x − 3). A code
  checker recomputes the steps.
Length: the whole article between {limits['article_body_min']} and {limits['article_body_max'] - 1500} characters.
"""


def linkedin_prompt(facts: dict, n: int, limit: int) -> str:
    return f"""TASK=linkedin
Write {n} LinkedIn posts in English for the founder's page (investors, partners): founder story without his face,
build-in-public. Each post may use ONE fact below as an example of what the product teaches. Max {limit} characters each.
At most 3 hashtags at the end. No numbers about users or growth.

FACTS:
{_facts_block(facts)}

Return JSON: {{"posts": [{{"text": "...", "sources": ["fact ids used"]}}]}}
"""


def telegram_prompt(facts: dict, n: int, limit: int, play_url: str) -> str:
    return f"""TASK=telegram
Write {n} Telegram channel posts for bac students in Algerian Darija (Arabic letters). Funny and cheeky, but light and
kind only. Each post teaches ONE thing from the facts (a mix-up and its fix, a key idea, a mini question).
Spark (the amber star mascot) may speak. Max {limit} characters each. At most ONE post may end with a soft line to
the free app ({play_url}).

FACTS:
{_facts_block(facts)}

Return JSON: {{"posts": [{{"text": "...", "sources": ["fact ids used"], "native_check": "{NATIVE}"}}]}}
"""


def captions_prompt(facts: dict, videos: list[str], n_default: int, limits: dict) -> str:
    if videos:
        what = 'Write one caption for each of these videos (same order):\n' + '\n'.join(f'- {v}' for v in videos)
    else:
        what = (f'No video list this week. Suggest {n_default} short "Spark explains a mix-up" clip ideas from the facts, '
                f'each with its caption.')
    return f"""TASK=captions
{what}
Captions in Algerian Darija (Arabic letters), funny and kind, max {limits['caption']} characters, plus at most
{limits['hashtags']} hashtags (no hashtag with a competitor or a person).

FACTS:
{_facts_block(facts)}

Return JSON: {{"videos": [{{"title": "what the video shows", "caption": "...", "hashtags": ["#..."],
 "sources": ["fact ids used"], "native_check": "{NATIVE}"}}]}}
"""


def redraft_prompt(flagged: list[dict], facts: dict) -> str:
    """ONE call for all flagged items (saves the free quota). flagged = [{"kind", "item", "problems"}]."""
    items = [{'n': i, 'kind': f['kind'], 'fix_these': [p['detail'] for p in f['problems']], 'item': f['item']}
             for i, f in enumerate(flagged)]
    return f"""TASK=redraft
These items were REJECTED by the rule checker. For each one, fix ONLY the problems in "fix_these" and keep everything
else (same language, same shape, same sources if they are right).

FACTS (the only facts you may use):
{_facts_block(facts)}

ITEMS:
{json.dumps(items, ensure_ascii=False)}

Return JSON: {{"items": [{{"n": 0, "item": {{...the fixed item, same shape...}}}}]}}
"""


JOURNEY_RULES = """Build-in-public rules: use ONLY the journey facts below (the founder marked them public). Be honest:
a bad week is told as a bad week, a number that went down is said plainly, no spin. Never mention security details,
internal costs, money, servers, keys, or how the learning engine works inside (no algorithm names or parameters)."""


def journey_prompt(facts: dict, week: int, limits: dict) -> str:
    return f"""TASK=journey
"Building Fhemt - Week {week}". Write 2 posts, both presented by Spark (the amber star mascot):
- one LinkedIn post in English (max {limits['linkedin']} characters),
- one Telegram post in Algerian Darija, Arabic letters (max {limits['telegram']} characters).
Each post says: what happened this week, exactly ONE public number (as given), ONE decision and why, ONE lesson
learned. If there is no number or no decision in the facts, say so simply instead of inventing one.
{JOURNEY_RULES}

JOURNEY FACTS:
{_facts_block(facts)}

Return JSON: {{"linkedin": {{"text": "...", "sources": ["fact ids used"]}},
 "telegram": {{"text": "...", "sources": ["fact ids used"], "native_check": "{NATIVE}"}}}}
"""


def investor_prompt(facts: dict, month: str, limit: int) -> str:
    return f"""TASK=investor
Draft a one-page monthly investor update for {month}, in English, Markdown, max {limit} characters. Sections:
## Growth, ## Learning results, ## Key decisions, ## Next month, ## Honest challenges.
Use ONLY the journey facts. A section without facts says "Nothing public to report this month." For "Next month"
write only what a decision in the facts says comes next, then the line "[Founder: add your plan]".
It is a draft: the founder edits and sends it himself.
{JOURNEY_RULES}

JOURNEY FACTS:
{_facts_block(facts)}

Return JSON: {{"text": "the Markdown update", "sources": ["fact ids used"]}}
"""


def decisions_prompt(facts: dict, n_min: int = 2, n_max: int = 3) -> str:
    return f"""TASK=decisions
From the public numbers and events below, propose {n_min}-{n_max} decision questions for the founder for this week.
Each question has 2-3 short options (max 40 characters each) and one sentence "why" pointing at the facts.
Questions are about product or content priorities, never about a person, never about money or security.
You only propose: the founder decides.
{JOURNEY_RULES}

JOURNEY FACTS:
{_facts_block(facts)}

Return JSON: {{"questions": [{{"question": "...", "options": ["...", "..."], "why": "...", "sources": ["fact ids"]}}]}}
"""
