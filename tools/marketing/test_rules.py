"""Rule checker with planted violations: every rule must catch its bad item, and a clean item must pass.
  python -m unittest discover -s tools/marketing -p "test_*.py"
"""
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rules as R  # noqa: E402

CFG = json.loads((Path(__file__).resolve().parent / 'config.json').read_text(encoding='utf-8'))
FACTS = {
    'v2/brain/math/ladder.json#M-EXP-01': 'Skill: exp rules. Key idea: e^a × e^b = e^(a+b).',
    'v2/brain/chem/ladder.json#C-1': 'Yield: the reaction reaches 80 % of the maximum amount.',
}
SRC = ['v2/brain/math/ladder.json#M-EXP-01']


def ctx(**kw):
    c = R.RuleContext.load(CFG, FACTS)
    for k, v in kw.items():
        setattr(c, k, v)
    return c


def tg(text, **extra):
    return {'text': text, 'sources': SRC, 'native_check': 'NEEDS NATIVE CHECK', **extra}


def codes(item, kind='telegram', c=None):
    return {p['code'] for p in R.check_item(item, kind, c or ctx())}


def article(**over):
    para = 'Pour un produit on additionne les exposants : e^a × e^b = e^(a+b). ' * 10
    a = {'lang': 'fr', 'main_query': 'règles exponentielle bac', 'meta_title': 'Règles de l\'exponentielle pour le bac',
         'meta_description': 'Les règles de exp expliquées simplement, avec un exemple corrigé pas à pas.',
         'slug': 'regles-exponentielle-bac', 'title': 'Règles de l\'exponentielle', 'intro': 'Une idée clé.',
         'sections': [{'heading': 'Idée clé', 'paragraphs': [para, para]}, {'heading': 'Exemple', 'steps': ['a', 'b']}],
         'faq': [{'q': 'Q1 ?', 'a': 'R1.'}, {'q': 'Q2 ?', 'a': 'R2.'}, {'q': 'Q3 ?', 'a': 'R3.'}],
         'cta': 'Fhemt est gratuit sur Google Play.', 'sources': SRC, 'native_check': 'NEEDS NATIVE CHECK'}
    a.update(over)
    return a


class CleanItems(unittest.TestCase):
    def test_clean_telegram_passes(self):
        self.assertEqual(codes(tg('Spark ✨ يقولك: فالجداء نجمعو الأسس، ماشي فالمجموع. فهمت؟')), set())

    def test_clean_article_passes(self):
        self.assertEqual(R.check_item(article(), 'article', ctx()), [])

    def test_clean_linkedin_passes(self):
        self.assertEqual(codes({'text': 'We turned a common exp mix-up into a one-minute fix. #edtech', 'sources': SRC},
                               'linkedin'), set())


class PlantedViolations(unittest.TestCase):
    def test_invented_percentage(self):
        self.assertIn('invented_number', codes(tg('87% من التلاميذ فهمو مع فهمت')))
        self.assertIn('invented_number', codes(tg('٩٠٪ نجحو')))  # Arabic digits and sign
        self.assertIn('invented_number', codes({'text': 'Our retention is 40 percent.', 'sources': SRC}, 'linkedin'))

    def test_invented_people_count(self):
        self.assertIn('invented_number', codes({'text': 'Already 10,000 students use Fhemt!', 'sources': SRC}, 'linkedin'))
        self.assertIn('invented_number', codes(tg('plus de 5000 élèves', lang='fr')))
        self.assertIn('invented_number', codes(tg('أكثر من 3000 تلميذ')))
        self.assertIn('invented_number', codes({'text': 'Thousands of students love it', 'sources': SRC}, 'linkedin'))

    def test_whitelisted_number_passes(self):
        c = ctx(whitelist=['10,000 students'])
        self.assertNotIn('invented_number', codes({'text': 'Already 10,000 students!', 'sources': SRC}, 'linkedin', c))

    def test_number_from_the_cited_source_passes(self):
        item = {'text': 'The reaction reaches 80 % of the maximum.', 'sources': ['v2/brain/chem/ladder.json#C-1']}
        self.assertNotIn('invented_number', codes(item, 'linkedin'))
        item['sources'] = SRC  # same number, but the cited fact does not say it
        self.assertIn('invented_number', codes(item, 'linkedin'))

    def test_pressure_words_all_languages(self):
        self.assertIn('pressure_word', codes({'text': 'Hurry, last chance before the bac!', 'sources': SRC}, 'linkedin'))
        self.assertIn('pressure_word', codes(tg('Dernière chance, tu vas rater ton bac', lang='fr')))
        self.assertIn('pressure_word', codes(tg('هذه آخر فرصة قبل الامتحان')))
        self.assertIn('pressure_word', codes(tg('ما تقراش؟ راك تطيح فالباك')))

    def test_superlatives(self):
        self.assertIn('superlative', codes({'text': 'Fhemt is the best app, #1 in Algeria.', 'sources': SRC}, 'linkedin'))
        self.assertIn('superlative', codes(tg('Le meilleur moyen de réviser', lang='fr')))
        self.assertIn('superlative', codes(tg('فهمت هو التطبيق الأفضل')))
        self.assertIn('superlative', codes(tg('هو الوحيد لي يفهمك')))

    def test_competitor(self):
        c = ctx(competitors=['RivalApp'])
        self.assertIn('competitor', codes({'text': 'Unlike rivalapp, we explain.', 'sources': SRC}, 'linkedin', c))

    def test_missing_and_unknown_sources(self):
        self.assertIn('missing_source', codes({'text': 'A tip.', 'sources': []}, 'linkedin'))
        self.assertIn('missing_source', codes({'text': 'A tip.'}, 'linkedin'))
        self.assertIn('unknown_source', codes({'text': 'A tip.', 'sources': ['made/up.json#x']}, 'linkedin'))

    def test_too_long(self):
        self.assertIn('too_long', codes(tg('ا' * 800)))
        self.assertIn('too_long', codes({'text': 'a' * 1400, 'sources': SRC}, 'linkedin'))
        self.assertIn('too_long', codes({'title': 'v', 'caption': 'x', 'hashtags': ['#a'] * 7, 'sources': SRC}, 'caption'))
        probs = R.check_item(article(meta_title='x' * 61, meta_description='y' * 156), 'article', ctx())
        self.assertEqual(sum(p['code'] == 'too_long' for p in probs), 2)

    def test_article_fields(self):
        self.assertIn('bad_field', {p['code'] for p in R.check_item(article(slug='Règles Exp'), 'article', ctx())})
        self.assertIn('bad_field', {p['code'] for p in R.check_item(article(faq=[]), 'article', ctx())})
        self.assertIn('too_short', {p['code'] for p in R.check_item(article(sections=[]), 'article', ctx())})

    def test_arabic_without_native_mark(self):
        self.assertIn('native_check_missing', codes({'text': 'فهمت؟', 'sources': SRC}, 'telegram'))
        self.assertIn('native_check_missing', codes(article(native_check=''), 'article'))

    def test_real_students(self):
        self.assertIn('real_student', codes({'text': 'Yacine from Oran got his bac with us', 'sources': SRC}, 'linkedin'))
        self.assertIn('real_student', codes(tg('قالت لي تلميذة بلي فهمت')))
        self.assertIn('real_student', codes({'text': 'A testimonial: 5 stars!', 'sources': SRC}, 'linkedin'))
        self.assertIn('real_student', codes(tg('سارة فهمت الدرس')))

    def test_name_inside_a_cited_fact_is_fine(self):
        c = ctx(facts={'v2/brain/hg/ladder.json#H-1': 'Ahmed Ben Bella, first president of Algeria.'})
        item = {'text': 'Ahmed Ben Bella was the first president.', 'sources': ['v2/brain/hg/ladder.json#H-1']}
        self.assertNotIn('real_student', codes(item, 'linkedin', c))

    def test_unknown_link(self):
        self.assertIn('bad_link', codes({'text': 'See https://evil.example.com/x', 'sources': SRC}, 'linkedin'))
        self.assertNotIn('bad_link', codes({'text': 'https://play.google.com/store/apps/details?id=x', 'sources': SRC},
                                           'linkedin'))

    def test_word_edges(self):  # "lazy" inside another word, "afraid" not present: no false alarm
        self.assertEqual(codes({'text': 'Hazy lazyload is not a word here: blazy.', 'sources': SRC}, 'linkedin'), set())


if __name__ == '__main__':
    unittest.main()


class AdvisorCompetitors(unittest.TestCase):
    """The advisor's list (21 Dec) from docs/marketing/COMPETITORS.txt, with spelling variants and Arabic prefixes."""

    def test_list_is_loaded(self):
        names = R.RuleContext.load(CFG).competitors
        for n in ('Oustad', 'Bac Feljib', 'الباك في الجيب', 'Eljad', 'الجاد', 'Bac dz', 'DeepBac', 'Karras',
                  'Darrasni', 'Nadjah', 'Study League', 'MasterBac', 'BoostBac'):
            self.assertIn(n, names)

    def test_planted_competitors_are_caught(self):
        for text in ('Mieux que Bac-DZ !', 'unlike deep bac', 'Better than MASTERBAC', 'Boost Bac fans',
                     'on Study-League', 'Karras explains', 'جربت تطبيق الباك في الجيب؟', 'والجاد زاد',
                     'Oustad app', 'bac feljib', 'Nadjah and Darrasni', 'Eljad'):
            self.assertIn('competitor', codes(tg(text)), text)

    def test_no_false_alarm_on_parts(self):
        for text in ('The bac is in June.', 'Deep learning is a field.', 'Master the bac with practice.',
                     'Boost your revision.', 'study plan for the league'):
            self.assertNotIn('competitor', codes({'text': text, 'sources': SRC}, 'linkedin'), text)


class PlaybookRules(unittest.TestCase):
    """Founder's playbook, 21 Dec: rewards, countdowns, founder's face, #إشهار, "in the style of the bac"."""

    def test_rewards_are_flagged(self):
        for t in ('Download the app and win a prize!', 'Invite 3 friends and get a gift card', 'Concours : cadeau à gagner',
                  'حمل التطبيق واربح جائزة', 'جيب صحابك وتربح كادو', 'Leave a review for a reward'):
            self.assertIn('reward_offer', codes(tg(t)), t)

    def test_countdowns_are_flagged(self):
        for t in ('Only 12 days left!', 'J-30 avant le bac', 'باقي 10 ايام على الباك', 'Plus que 3 semaines restantes'):
            self.assertIn('pressure_word', codes(tg(t)), t)
        for t in ('A 10-minute plan for today.', 'Revise for 10 days in a row, a little each day.', 'باقي الدرس ساهل'):
            self.assertNotIn('pressure_word', codes(tg(t)), t)

    def test_founder_face_is_flagged(self):
        for t in ("You will never see his face, but here's his story.", 'Selfie du fondateur', 'شوفو وجهو'):
            self.assertIn('founder_face', codes(tg(t)), t)
        self.assertNotIn('founder_face', codes(tg('A mining student from Zimbabwe builds Fhemt in Algeria.')))

    def test_sponsored_needs_the_tag(self):
        self.assertIn('sponsored_tag_missing', codes(tg('Sponsored: Fhemt is free on Google Play.')))
        self.assertIn('sponsored_tag_missing', codes(tg('Fhemt free', sponsored=True)))
        self.assertNotIn('sponsored_tag_missing', codes(tg('Fhemt free #إشهار', sponsored=True)))
        self.assertNotIn('sponsored_tag_missing', codes(tg('Fhemt is free on Google Play.')))

    def test_bac_article_needs_style_words_and_no_real_paper_claim(self):
        self.assertIn('bac_style_missing', codes(article(kind='bac_style'), 'article'))
        ok = article(kind='bac_style', intro='Un exercice dans le style du bac, écrit par Fhemt.')
        self.assertNotIn('bac_style_missing', codes(ok, 'article'))
        self.assertNotIn('bac_style_missing', codes(article(kind='lesson_summary'), 'article'))
        ar = article(kind='bac_style', lang='ar', intro='تمرين على نمط البكالوريا من فهمت.')
        self.assertNotIn('bac_style_missing', codes(ar, 'article'))
        self.assertIn('real_bac_claim', codes(article(kind='bac_style', intro='Voici le sujet officiel du bac 2024.'),
                                              'article'))


class AdvisorPackReview(unittest.TestCase):
    """Advisor review of the first pack (22 Dec): French "tu", no real session, every mistake has its fix."""

    def test_french_vous_is_flagged(self):
        for t in ('Apprenez à reconnaître la méthode.', 'pour vous aider à vous entraîner', 'Lisez votre sujet'):
            self.assertIn('french_vous', codes(article(intro=t), 'article'), t)
        self.assertNotIn('french_vous', codes(article(intro='Apprends à reconnaître la méthode, lis ton sujet.'),
                                              'article'))
        # "vous" is only checked in French items
        self.assertNotIn('french_vous', codes({'text': 'Vous is French for you.', 'sources': SRC}, 'linkedin'))

    def test_real_session_is_flagged(self):
        for t in ('Énoncé (dans le style du bac, session spéciale 2017) : compare.', 'Sujet du bac 2019, exercice 1',
                  'Voici la session 2017.', 'تمرين من بكالوريا 2017', 'موضوع دورة جوان 2019'):
            self.assertIn('real_bac_claim', codes(article(intro=t), 'article'), t)
        ok = 'Cette compétence est tombée au bac entre 2008 et 2026. Exercice dans le style du bac, écrit par Fhemt.'
        self.assertNotIn('real_bac_claim', codes(article(intro=ok), 'article'))

    def test_mistake_needs_its_fix(self):
        sec = {'heading': 'أخطاء شائعة وكيفية تجنبها', 'bullets': [
            'وضع سهم متصل عند قيمة مستثناة. والتصحيح هو وضع ‖.',
            'عدّ أسهم الجدول خطأ بنسيان أن ‖ تفصل الجدول.']}
        found = [p for p in R.check_item(article(sections=article()['sections'] + [sec]), 'article', ctx())
                 if p['code'] == 'mistake_without_fix']
        self.assertEqual(len(found), 1)
        self.assertIn('عدّ أسهم', found[0]['detail'])
        fr = {'heading': 'Erreurs fréquentes', 'bullets': ['Oublier ‖. Correction : mets ‖ et deux limites.']}
        self.assertNotIn('mistake_without_fix', codes(article(sections=article()['sections'] + [fr]), 'article'))

    def test_wrong_math_step_is_flagged_in_an_article(self):
        if not R.mathcheck.HAVE_SYMPY:
            self.skipTest('sympy not installed')
        bad = {'heading': 'Exemple', 'steps': ["f(x) = x² + 1 donc f(2) = 4 + 1 = 6"]}
        self.assertIn('math_step_mismatch', codes(article(sections=article()['sections'] + [bad]), 'article'))
