"""sympy re-check of worked-example algebra (advisor 22 Dec). Planted errors must be caught; true steps, equations to
solve, words around formulas, and domains (ln, sqrt) must not give false alarms."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import mathcheck as M  # noqa: E402

DEF = 'لتكن الدالة المعرفة بعبارة f(x) = (x² + 3)/(x − 1) على مجموعة التعريف ℝ − {1}.'
STEP1 = ('الخطوة الأولى: نحسب f′(x) فنستنتج أن f′(x) = (2x(x − 1) − (x² + 3))/(x − 1)² = (x² − 2x − 3)/(x − 1)² = '
         '(x − 3)(x + 1)/(x − 1)². بعد التبسيط')
STEP3 = 'الخطوة الثالثة: نحسب القيم الحدية حيث f(−1) = 4/(−2) = −2 و f(3) = 12/2 = 6.'


def codes(texts):
    return [p['detail'] for p in M.check(texts)]


@unittest.skipUnless(M.HAVE_SYMPY, 'sympy not installed')
class MathCheck(unittest.TestCase):
    def test_the_published_typo_is_caught(self):
        bad = STEP1.replace('(x² − 2x − 3)', '(x − 2x − 3)')
        found = codes([DEF, bad, STEP3])
        self.assertTrue(found)
        self.assertIn('(x − 2x − 3)/(x − 1)²', found[0])

    def test_the_corrected_example_passes(self):
        self.assertEqual(codes([DEF, STEP1, STEP3]), [])

    def test_values_and_derivative_use_the_articles_f(self):
        self.assertTrue(codes([DEF, 'f(3) = 12/2 = 5']))
        self.assertTrue(codes([DEF, "f′(x) = (x² − 2x + 3)/(x − 1)²"]))
        self.assertEqual(codes([DEF, "f′(x) = (x² − 2x − 3)/(x − 1)²"]), [])

    def test_planted_algebra_errors(self):
        for t in ('(a+b)^2 = a^2 + b^2 = c', '2 + 2 = 5', 'ln(a+b) = ln(a) + ln(b) = ln(b) + ln(a)',
                  'x² − 2x − 3 = (x − 3)(x + 1) = x² − 2x + 3', 'sqrt(x²) = x = x', 'e^a × e^b = e^(ab) = e^(ba)',
                  'On a (x + 1)² = x² + 1 = 1 + x².'):
            self.assertTrue(codes([t]), t)

    def test_true_steps_pass(self):
        for t in ('On a (a + b)² = a² + 2ab + b² = (b + a)².', 'Pour un produit : e^a × e^b = e^(a+b).',
                  'ln(ab) = ln(a) + ln(b) = ln(b) + ln(a)', 'e^(2x) = (e^x)² = e^x × e^x', 'ln(e^3) = 3',
                  'x² − 2x − 3 = (x − 3)(x + 1) = (x + 1)(x − 3)', '1/(x − 1) = (x − 1)^(-1) = 1/(x-1)'):
            self.assertEqual(codes([t]), [], t)

    def test_equations_and_text_are_not_false_alarms(self):
        for t in ('Un exercice : résoudre 2x + 1 = 7, donc x = 3.', 'il y a 3 = 3 cas', 'f(x) = x² et f(2) = 4',
                  'Solve x² = 4 so x = 2 or x = −2.', 'نحل المعادلة 2x − 4 = 0 ومنه x = 2',
                  'La vitesse v = d/t = 20 m/s', 'Le prix est 3 = trois'):
            self.assertEqual(codes([t]), [], t)


if __name__ == '__main__':
    unittest.main()
