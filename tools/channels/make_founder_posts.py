"""Official + Countdown channel posts (founder OK 5 Dec 2026): writes tools/channels/data/manual.json, read by
build_channels.py. Every text here is founder-approved before it goes live; Arabic: NEEDS NATIVE CHECK (advisor).

Honest by construction:
  - Official: 3 pinned notes (welcome, how Night Battle works, safety). Facts about the app only.
  - Countdown: one note every Sunday 09:00 until the bac week. "About N weeks" (same count as the app,
    lib/data/motivation/bac_readiness.dart) while the Ministry has not announced the date; the post says so.
    One kind study tip per week (no pressure, no guilt).
When the bac date is announced: python tools/channels/make_founder_posts.py --bac 2027-06-XXT08:30:00+01:00 --confirmed

  python tools/channels/make_founder_posts.py            -> tools/channels/data/manual.json
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import math
from pathlib import Path

ALG = dt.timezone(dt.timedelta(hours=1))
OUT = Path(__file__).resolve().parent / 'data' / 'manual.json'
BAC_PROVISIONAL = '2027-06-13T08:30:00+01:00'  # app_config bac_date (SQL 61), NOT confirmed by the Ministry
FIRST_SUNDAY = dt.date(2026, 12, 6)

OFFICIAL = [
    {
        'id': 'official-welcome',
        # "Welcome to Fhemt"
        'title': {'ar': 'مرحبًا بك في فهمت',
                  'fr': 'Bienvenue sur Fhemt',
                  'en': 'Welcome to Fhemt'},
        # "Fhemt is made for bac students in Algeria. Every day: the Daily 5 (five bac-level questions), your subject
        #  channels, games against the Fhemt bot (a program, not a person) and Night Battle at 20:30. Go at your
        #  own pace."
        'text': {'ar': 'فهمت مصمَّم لتلاميذ البكالوريا في الجزائر. كل يوم: تحدي اليوم (5 أسئلة بمستوى البكالوريا)، '
                       'قنوات موادك، ألعاب ضد روبوت فهمت (برنامج وليس شخصًا) وسهرة المنافسة على الساعة 20:30. '
                       'تقدّم بالسرعة التي تناسبك.',
                 'fr': 'Fhemt est fait pour les élèves de terminale en Algérie. Chaque jour : le défi du jour '
                       '(5 questions niveau bac), les chaînes de tes matières, des jeux contre le bot Fhemt '
                       '(un programme, pas une personne) et le Night Battle à 20:30. Avance à ton rythme.',
                 'en': 'Fhemt is made for bac students in Algeria. Every day: the Daily 5 (five bac-level questions), '
                       'your subject channels, games against the Fhemt bot (a program, not a person) and Night Battle '
                       'at 20:30. Go at your own pace.'},
    },
    {
        'id': 'official-night-battle',
        # "How Night Battle works"
        'title': {'ar': 'كيف تعمل سهرة المنافسة',
                  'fr': 'Comment marche le Night Battle',
                  'en': 'How Night Battle works'},
        # "Every evening at 20:30, except Friday. One subject per night for your stream. Tuesday: one shared night
        #  for all streams. Thursday: Bac Night, all subjects. Only real players are counted; the bot is always
        #  labelled."
        'text': {'ar': 'كل مساء على الساعة 20:30، ما عدا الجمعة. مادة واحدة في كل ليلة حسب شعبتك. '
                       'الثلاثاء: سهرة مشتركة لكل الشعب. الخميس: ليلة البكالوريا بكل المواد. '
                       'لا نحسب إلا اللاعبين الحقيقيين، والروبوت مكتوب عليه دائمًا أنه روبوت.',
                 'fr': 'Chaque soir à 20:30, sauf le vendredi. Une matière par soir selon ta filière. '
                       'Mardi : une soirée commune à toutes les filières. Jeudi : la Nuit du bac, toutes les matières. '
                       'Seuls les vrais joueurs sont comptés ; le bot est toujours indiqué.',
                 'en': 'Every evening at 20:30, except Friday. One subject per night for your stream. Tuesday: one '
                       'shared night for all streams. Thursday: Bac Night, all subjects. Only real players are '
                       'counted; the bot is always labelled.'},
    },
    {
        'id': 'official-safety',
        # "Your safety"
        'title': {'ar': 'سلامتك', 'fr': 'Ta sécurité', 'en': 'Your safety'},
        # "Others only see your username and avatar. There is no chat and no real names. If a post looks wrong,
        #  report it with the ⋯ button."
        'text': {'ar': 'لا يرى الآخرون إلا اسم المستخدم والصورة الرمزية. لا توجد دردشة ولا أسماء حقيقية. '
                       'إذا بدا لك منشور خاطئًا، أبلغ عنه بزر ⋯.',
                 'fr': 'Les autres ne voient que ton pseudo et ton avatar. Pas de chat, pas de vrais noms. '
                       'Si une publication te semble fausse, signale-la avec le bouton ⋯.',
                 'en': 'Others only see your username and avatar. There is no chat and no real names. If a post '
                       'looks wrong, report it with the ⋯ button.'},
    },
]

# One kind tip per week, in turn. Facts about the app only where the app really does it.
TIPS = [
    # "A little every day is better than a long night before the exam. Your Daily 5 takes about 5 minutes."
    {'ar': 'القليل كل يوم أفضل من ليلة طويلة قبل الامتحان. تحدي اليوم يأخذ حوالي 5 دقائق.',
     'fr': 'Un peu chaque jour vaut mieux qu’une longue nuit avant l’examen. Le défi du jour prend environ 5 minutes.',
     'en': 'A little every day is better than a long night before the exam. Your Daily 5 takes about 5 minutes.'},
    # "Redo the questions you got wrong: they are the ones that teach you the most."
    {'ar': 'أعد الأسئلة التي أخطأت فيها: هي التي تعلّمك أكثر.',
     'fr': 'Refais les questions que tu as ratées : ce sont elles qui t’apprennent le plus.',
     'en': 'Redo the questions you got wrong: they are the ones that teach you the most.'},
    # "Choose one chapter this week and finish it: the lesson, the cards, then its world in the games."
    {'ar': 'اختر فصلًا واحدًا هذا الأسبوع وأكمله: الدرس، البطاقات، ثم عالمه في الألعاب.',
     'fr': 'Choisis un chapitre cette semaine et termine-le : la leçon, les cartes, puis son monde dans les jeux.',
     'en': 'Choose one chapter this week and finish it: the lesson, the cards, then its world in the games.'},
    # "Sleep is part of revising: what you learn in the evening settles during the night."
    {'ar': 'النوم جزء من المراجعة: ما تتعلمه في المساء يترسّخ أثناء الليل.',
     'fr': 'Le sommeil fait partie des révisions : ce que tu apprends le soir se fixe pendant la nuit.',
     'en': 'Sleep is part of revising: what you learn in the evening settles during the night.'},
    # "Practise on real bac exercises: the bac round of Night Battle and the last level of many worlds use them."
    {'ar': 'تدرّب على تمارين بكالوريا حقيقية: جولة البكالوريا في سهرة المنافسة والمستوى الأخير من عوالم كثيرة تستعملها.',
     'fr': 'Entraîne-toi sur de vrais exercices du bac : la manche bac du Night Battle et le dernier niveau de beaucoup '
           'de mondes les utilisent.',
     'en': 'Practise on real bac exercises: the bac round of Night Battle and the last level of many worlds use them.'},
    # "Explain a lesson out loud in your own words. If you can say it simply, you understood it."
    {'ar': 'اشرح الدرس بصوت عالٍ وبكلماتك. إذا استطعت قوله ببساطة، فقد فهمته.',
     'fr': 'Explique une leçon à voix haute avec tes mots. Si tu peux la dire simplement, tu l’as comprise.',
     'en': 'Explain a lesson out loud in your own words. If you can say it simply, you understood it.'},
    # "Take a short break every 45 minutes: walk a little, drink water, then come back."
    {'ar': 'خذ استراحة قصيرة كل 45 دقيقة: امشِ قليلًا، اشرب الماء، ثم عد.',
     'fr': 'Fais une petite pause toutes les 45 minutes : marche un peu, bois de l’eau, puis reviens.',
     'en': 'Take a short break every 45 minutes: walk a little, drink water, then come back.'},
    # "Mistakes are normal. Read the solution, then try a similar question the next day."
    {'ar': 'الأخطاء أمر عادي. اقرأ الحل، ثم جرّب سؤالًا مشابهًا في اليوم التالي.',
     'fr': 'Les erreurs sont normales. Lis la solution, puis essaie une question proche le lendemain.',
     'en': 'Mistakes are normal. Read the solution, then try a similar question the next day.'},
    # "Revise with a friend: challenge them on the same questions and compare."
    {'ar': 'راجع مع صديق: تحدَّه على نفس الأسئلة وقارنا النتائج.',
     'fr': 'Révise avec un ami : défie-le sur les mêmes questions et comparez.',
     'en': 'Revise with a friend: challenge them on the same questions and compare.'},
    # "Plan your week on Sunday: which chapters, which days. Small goals you can reach."
    {'ar': 'خطّط لأسبوعك يوم الأحد: أي فصول وأي أيام. أهداف صغيرة يمكنك بلوغها.',
     'fr': 'Planifie ta semaine le dimanche : quels chapitres, quels jours. De petits objectifs atteignables.',
     'en': 'Plan your week on Sunday: which chapters, which days. Small goals you can reach.'},
]

# "The Ministry has not announced the exact date yet; we count to mid-June."
NOT_CONFIRMED = {'ar': 'لم تعلن الوزارة التاريخ الدقيق بعد؛ نحسب حتى منتصف جوان.',
                 'fr': 'Le ministère n’a pas encore annoncé la date exacte ; nous comptons jusqu’à mi-juin.',
                 'en': 'The Ministry has not announced the exact date yet; we count to mid-June.'}


def weeks_ar(n: int) -> str:
    if n == 1:
        return 'حوالي أسبوع واحد'
    if n == 2:
        return 'حوالي أسبوعين'
    if 3 <= n <= 10:
        return f'حوالي {n} أسابيع'
    return f'حوالي {n} أسبوعًا'


def days_ar(n: int) -> str:
    if n == 1:
        return 'يوم واحد'
    if n == 2:
        return 'يومان'
    if 3 <= n <= 10:
        return f'{n} أيام'
    return f'{n} يومًا'


def countdown_title(at: dt.datetime, bac: dt.datetime, confirmed: bool) -> dict:
    left = bac - at
    if confirmed:  # same as the app: exact days only once confirmed
        d = math.ceil(left.total_seconds() / 86400)
        # "N days to the bac"
        return {'ar': f'{days_ar(d)} على البكالوريا', 'fr': f'J-{d} avant le bac', 'en': f'{d} days to the bac'}
    w = min(max(round(left.days / 7), 1), 1000)
    # "About N weeks to the bac"
    return {'ar': f'{weeks_ar(w)} على البكالوريا',
            'fr': f'Environ {w} semaine{"s" if w > 1 else ""} avant le bac',
            'en': f'About {w} week{"s" if w > 1 else ""} to the bac'}


def build(bac_iso: str, confirmed: bool) -> dict:
    bac = dt.datetime.fromisoformat(bac_iso)
    posts = [{'channel': 'official', 'type': 'note', 'pinned': True, 'at': '2026-12-05T10:00:00+01:00', **p}
             for p in OFFICIAL]
    day, k = FIRST_SUNDAY, 0
    while True:
        at = dt.datetime(day.year, day.month, day.day, 9, 0, tzinfo=ALG)
        if at >= bac:
            break
        tip = TIPS[k % len(TIPS)]
        text = {lang: tip[lang] + ('' if confirmed else '\n' + NOT_CONFIRMED[lang]) for lang in ('ar', 'fr', 'en')}
        posts.append({'channel': 'countdown', 'id': f'countdown-{day.isoformat()}', 'type': 'note',
                      'at': at.isoformat(), 'title': countdown_title(at, bac, confirmed), 'text': text})
        day += dt.timedelta(days=7)
        k += 1
    return {'schema': 1, 'note': 'Made by tools/channels/make_founder_posts.py; founder-approved texts only.',
            'bac_date': bac_iso, 'bac_date_confirmed': confirmed, 'posts': posts}


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--bac', default=BAC_PROVISIONAL)
    ap.add_argument('--confirmed', action='store_true')
    ap.add_argument('--out', default=str(OUT))
    a = ap.parse_args(argv)
    data = build(a.bac, a.confirmed)
    out = Path(a.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(data, ensure_ascii=False, indent=1) + '\n', encoding='utf-8')
    print(f'{out}: {len(data["posts"])} posts')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
