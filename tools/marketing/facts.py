"""Real facts for the weekly pack, ONLY from the public CDN (files.kampus-link.com), only under the allowed prefixes
(config cdn_allowed_prefixes, today v2/brain/). No Supabase, no student data, no private file: nothing else is ever
fetched, so nothing else can reach the AI.

Files read (all public, the same files every app downloads):
  v2/brain/<subject>/ladder.json          skill title, key idea, hint, worked example (problem + steps + answer)
  v2/brain/<subject>/bac_frequency.json   how many scored bac questions used the skill, and in which years
  v2/brain/<subject>/placement.json       our own checked bac-style questions with explanations
  v2/brain/misconceptions/<subject>.json  common mix-ups and their fix

Each fact has a source id "<path>#<key>" (the rule checker demands that every item cites ids it was given).
The topic of the week is picked from the date only (no state): subjects rotate, and inside a subject the skills
that came up most often in the bac come first.
"""
from __future__ import annotations

import datetime as dt
import json
import time
import urllib.error
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path


class FactsError(Exception):
    pass


def _allowed(path: str, prefixes: list[str]) -> bool:
    return (not path.startswith('/') and '..' not in path and '?' not in path and '#' not in path
            and any(path.startswith(p) for p in prefixes))


class Cdn:
    """Reads public CDN files (or a local copy for tests / --local-cdn). Refuses any path outside the prefixes."""

    def __init__(self, base: str, prefixes: list[str], local: Path | None = None, opener=urllib.request.urlopen,
                 sleep=time.sleep):
        self.base, self.prefixes, self.local, self.opener, self.sleep = base, prefixes, local, opener, sleep
        self.cache: dict[str, object] = {}

    def json(self, path: str):
        if not _allowed(path, self.prefixes):
            raise FactsError(f'path not allowed for the marketing agent: {path}')
        if path in self.cache:
            return self.cache[path]
        if self.local:
            f = self.local / path
            data = json.loads(f.read_text(encoding='utf-8')) if f.exists() else None
        else:
            data = self._fetch(path)
        self.cache[path] = data
        return data

    def _fetch(self, path: str, tries: int = 3):
        """A network blip gets 2 calm retries (5 s apart); a 404 means "no such file" (None)."""
        req = urllib.request.Request(self.base + path, headers={'user-agent': 'fhemt-marketing'})
        for n in range(1, tries + 1):
            try:
                with self.opener(req, timeout=30) as r:
                    return json.loads(r.read().decode('utf-8'))
            except urllib.error.HTTPError as e:
                if e.code == 404:
                    return None
                if n == tries or e.code < 500:
                    raise FactsError(f'CDN {path}: HTTP {e.code}') from e
            except Exception as e:
                if n == tries:
                    raise FactsError(f'CDN {path}: {type(e).__name__}') from e
            self.sleep(5)


@dataclass
class Topic:
    subject: str
    skill: str
    kind: str          # lesson_summary | bac_style | revision_tips
    lang: str          # article language
    facts: dict = field(default_factory=dict)   # source id -> plain text fact (what the AI sees)


def week_index(day: dt.date, start: str) -> int:
    return max(0, (day - dt.date.fromisoformat(start)).days // 7)


def monday_of(day: dt.date) -> dt.date:
    return day - dt.timedelta(days=day.weekday())


def _t(d, lang):
    if isinstance(d, dict):
        return d.get(lang) or d.get('en') or d.get('fr') or ''
    return d or ''


def skill_facts(cdn: Cdn, subject: str, skill: str, lang: str, max_mc: int = 3, max_q: int = 2) -> dict:
    """All facts we have about one skill, as {source id: text}. Text in the article language (+ English for ids)."""
    facts: dict[str, str] = {}
    lad = (cdn.json(f'v2/brain/{subject}/ladder.json') or {}).get('skills', {}).get(skill)
    if lad:
        sid = f'v2/brain/{subject}/ladder.json#{skill}'
        parts = [f'Skill: {_t(lad.get("short_title"), lang)}', f'Key idea: {_t(lad.get("key_idea"), lang)}']
        if lad.get('hint'):
            parts.append(f'Hint: {_t(lad.get("hint"), lang)}')
        we = lad.get('worked_example')
        if isinstance(we, dict):
            parts.append(f'Worked example (written by Fhemt): {_t(we.get("problem"), lang)}')
            for i, s in enumerate(we.get('steps') or [], 1):
                parts.append(f'Step {i}: {_t(s, lang)}')
            parts.append(f'Answer: {_t(we.get("answer"), lang)}')
        facts[sid] = '\n'.join(parts)
    freq = (cdn.json(f'v2/brain/{subject}/bac_frequency.json') or {}).get('skills', {}).get(skill)
    if freq:
        years = freq.get('years') or []
        facts[f'v2/brain/{subject}/bac_frequency.json#{skill}'] = (
            f'In the Algerian bac papers we indexed, this skill was used by {freq.get("count")} scored questions, '
            f'in these years: {", ".join(str(y) for y in years)}.')
    mcs = [m for m in (cdn.json(f'v2/brain/misconceptions/{subject}.json') or {}).get('misconceptions', [])
           if m.get('skill_id') == skill][:max_mc]
    for m in mcs:
        facts[f'v2/brain/misconceptions/{subject}.json#{m["misconception_id"]}'] = (
            f'Common mix-up: {_t(m.get("text"), lang)}\nFix: {_t(m.get("fix"), lang)}')
    qs = []
    for c in (cdn.json(f'v2/brain/{subject}/placement.json') or {}).get('clusters', []):
        qs += [q for q in c.get('questions', []) if q.get('skill_id') == skill]
    for q in qs[:max_q]:
        opts = q.get('options') or []
        ci = q.get('correct_index')
        right = _t(opts[ci], lang) if isinstance(ci, int) and 0 <= ci < len(opts) else ''
        facts[f'v2/brain/{subject}/placement.json#{q["id"]}'] = (
            f'Practice question (written by Fhemt): {_t(q.get("prompt"), lang)}\n'
            f'Options: {" | ".join(_t(o, lang) for o in opts)}\nRight answer: {right}\n'
            f'Explanation: {_t(q.get("explanation"), lang)}')
    return facts


def ranked_skills(cdn: Cdn, subject: str) -> list[str]:
    """Skills of a subject that have a ladder entry, most used in the bac first (ties: id)."""
    lad = (cdn.json(f'v2/brain/{subject}/ladder.json') or {}).get('skills', {})
    freq = (cdn.json(f'v2/brain/{subject}/bac_frequency.json') or {}).get('skills', {})
    return sorted(lad, key=lambda s: (-(freq.get(s) or {}).get('count', 0), s))


def pick_topics(cdn: Cdn, config: dict, day: dt.date) -> list[Topic]:
    """The articles of the week: subject, skill, kind and language rotate with the week number."""
    w = week_index(monday_of(day), config['rotation_start'])
    subs, kinds, langs = config['subjects'], config['article_kinds'], config['article_langs']
    out: list[Topic] = []
    for i in range(config['counts']['articles']):
        subject = subs[(w + i * 4) % len(subs)]
        skills = ranked_skills(cdn, subject)
        if not skills:
            raise FactsError(f'no skills on the CDN for {subject}')
        skill = skills[(w // len(subs)) % len(skills)]
        t = Topic(subject=subject, skill=skill, kind=kinds[(w + i) % len(kinds)], lang=langs[(w + i) % len(langs)])
        t.facts = skill_facts(cdn, subject, skill, t.lang)
        if not t.facts:
            raise FactsError(f'no facts for {subject}/{skill}')
        out.append(t)
    return out


def social_facts(cdn: Cdn, topics: list[Topic]) -> dict:
    """Facts for Telegram / captions (Darija posts are written from the Arabic text) and LinkedIn (English)."""
    out: dict[str, str] = {}
    for t in topics:
        out.update(skill_facts(cdn, t.subject, t.skill, 'ar'))
    return out


def english_facts(cdn: Cdn, topics: list[Topic]) -> dict:
    out: dict[str, str] = {}
    for t in topics:
        out.update(skill_facts(cdn, t.subject, t.skill, 'en', max_mc=2, max_q=1))
    return out
