"""Worked-example algebra check (advisor 22 Dec): a chain "A = B = C" written in an article must hold at every "=".

How it works (no AI, sympy only):
- In every text of the item, find chains of expressions joined by "=" (the formula parts around Arabic / French /
  English words are cut out; a word of 2+ letters that is not a math function ends the formula).
- Write them in sympy form: − → -, × · → *, ÷ → /, ² ³ → **2 **3, ^ → **, "2x(x-1)" → 2*x*(x-1), e → exp(1),
  ln → log, √ → sqrt.
- If the article defines "f(x) = ..." once, then "f(3)" is that formula at 3 and "f′(x)" is its derivative.
- Two neighbours of a chain must be EQUAL: compared numerically at 6 test points of x (so no slow `simplify`, no hang).
  One mismatch -> problem "math_step_mismatch" -> the item is redrafted once, then dropped if still wrong.

Limits (said plainly): it checks equalities written with "=" in one line, with one-letter variables (x, a, b...). It does
NOT check: sign tables, limits, inequalities, words like "so the maximum is ...", equations to solve ("2x = 4" then
"x = 2" are separate lines), physics with units, or anything it cannot parse (those parts are skipped, not failed).
If sympy is not installed, the check is skipped and the pack says so.
"""
from __future__ import annotations

import re

try:
    import sympy as sp
    from sympy.parsing.sympy_parser import (convert_xor, implicit_multiplication_application, parse_expr,
                                            split_symbols, standard_transformations)
    HAVE_SYMPY = True
except ImportError:  # pragma: no cover - the workflow installs sympy
    HAVE_SYMPY = False

FUNCS = ('exp', 'ln', 'log', 'sqrt', 'sin', 'cos', 'tan')
VARS = ('x', 't', 'n')
POINTS = (0.37, 1.73, -2.41, 3.29, 0.91, -0.58)
# characters that can be part of a formula (Latin letters are filtered by word later)
MATHCH = r"0-9A-Za-z\s()\[\]+\-−–*/×·÷^²³.,′'√"
CHAIN = re.compile(rf"[{MATHCH}]+(?:=[{MATHCH}]+)+")
MAX_LEN = 160


def _clean(s: str) -> str:
    s = s.replace('−', '-').replace('–', '-').replace('×', '*').replace('·', '*').replace('÷', '/')
    s = s.replace('²', '**2').replace('³', '**3').replace('^', '**').replace('√', 'sqrt')
    s = s.replace('[', '(').replace(']', ')')
    return s.strip().strip('.,;:').strip()


STOP1 = {'a', 'y', 'i', 'o'}  # one-letter words in French / English text ("on a", "il y a", "I")


def _is_word(tok: str, before: str, after: str) -> bool:
    """A text word (ends a formula): 2+ letters, not a math function, standing alone between spaces / punctuation.
    "2ab", "ln(ab)" and "x²" stay math because they touch a digit, a bracket or an operator."""
    if not tok.isalpha():
        return False
    if tok in FUNCS:
        return False
    alone = (not before or before in ' \t\n,;:') and (not after or after in ' \t\n,;:.!?')
    if len(tok) >= 2:
        return alone
    return tok in STOP1 and alone and not re.match(r'\s*[+\-−–*/×·÷^=²³)]', after_text_cache.get('rest', ''))


after_text_cache: dict = {}


def _tokens(part: str):
    return [(m.group(0), m.start(), m.end()) for m in re.finditer(r"[A-Za-z]+|.", part, flags=re.S)]


def _trim(part: str, side: str) -> str:
    """Keep only the formula: cut at the first (right side) or last (left side) text word."""
    toks = _tokens(part)
    def word(k):
        t, a, b = toks[k]
        after_text_cache['rest'] = part[b:]
        return _is_word(t, part[a - 1] if a else '', part[b] if b < len(part) else '')
    if side == 'right':
        end = len(part)
        for k in range(len(toks)):
            if word(k):
                end = toks[k][1]
                break
        s = part[:end]
        s = re.split(r',\s|\.\s|\.$|;', s)[0]
    else:
        start = 0
        for k in range(len(toks) - 1, -1, -1):
            if word(k):
                start = toks[k][2]
                break
        s = part[start:]
        s = re.split(r',\s|\.\s|;|:', s)[-1]
    return s.strip()


def _has_word(part: str) -> bool:
    toks = _tokens(part)
    for t, a, b in toks:
        after_text_cache['rest'] = part[b:]
        if _is_word(t, part[a - 1] if a else '', part[b] if b < len(part) else ''):
            return True
    return bool(re.search(r',\s|;', part))


def chains(text: str) -> list[list[str]]:
    """Chains "A = B = C". A text word (or ", ") between two "=" ends one chain and starts the next."""
    out = []
    for m in CHAIN.finditer(text):
        raw = m.group(0).split('=')
        cur = [_trim(raw[0], 'left')]
        for k, p in enumerate(raw[1:], start=1):
            last = k == len(raw) - 1
            if not last and _has_word(p):
                cur.append(_trim(p, 'right'))
                out.append(cur)
                cur = [_trim(p, 'left')]
            else:
                cur.append(_trim(p, 'right') if last else p.strip())
        out.append(cur)
    return [c for c in out if len(c) >= 2 and all(x and re.search(r'[0-9A-Za-z]', x) for x in c)]


def _parse(s: str):
    s = _clean(s)
    if not s or len(s) > MAX_LEN or s.count('(') != s.count(')'):
        return None
    loc = {v: sp.Symbol(v) for v in VARS}
    loc.update({'e': sp.E, 'ln': sp.log, 'log': sp.log, 'exp': sp.exp, 'sqrt': sp.sqrt,
                'sin': sp.sin, 'cos': sp.cos, 'tan': sp.tan})
    try:
        return parse_expr(s, local_dict=loc, evaluate=True,
                          transformations=standard_transformations + (split_symbols, implicit_multiplication_application,
                                                                    convert_xor))
    except Exception:
        return None


def _definition(texts: list[str]):
    for t in texts:
        for m in re.finditer(r"\bf\s*\(\s*x\s*\)\s*=", t):
            rhs = _trim(re.match(rf"[{MATHCH}]*", t[m.end():]).group(0), 'right')
            rhs = rhs.split('=')[0]
            e = _parse(rhs)
            if e is not None:
                return e
    return None


def _value(part: str, f):
    """sympy value of one side; f(...) and f′(x) use the article's own definition of f."""
    p = part.strip()
    if f is not None:
        x = sp.Symbol('x')
        if re.fullmatch(r"f\s*[′']\s*\(\s*x\s*\)", p):
            return sp.diff(f, x)
        m = re.fullmatch(r"f\s*\((.+)\)", p)
        if m:
            arg = _parse(m.group(1))
            return None if arg is None else f.subs(x, arg)
    if re.match(r"f\s*[′'(]", p):
        return None
    return _parse(p)


def _equal(a, b) -> bool | None:
    """True / False, or None when it cannot tell (no usable test point)."""
    syms = sorted(a.free_symbols | b.free_symbols, key=str)
    if any(len(str(s)) != 1 for s in syms):  # only one-letter variables (x, a, b, t...)
        return None
    tried = 0
    for i, pt in enumerate(POINTS):
        sub = {s: pt + 0.11 * j for j, s in enumerate(syms)}
        try:
            va, vb = complex(a.evalf(subs=sub)), complex(b.evalf(subs=sub))
        except Exception:
            continue
        if any(v != v or abs(v) == float('inf') or abs(v.imag) > 1e-12 for v in (va, vb)):
            continue  # outside the domain (log of a negative, division by 0...): not a test point
        tried += 1
        if abs(va - vb) > 1e-7 * max(1.0, abs(va), abs(vb)):
            return False
    return True if tried else None


def _comparable(left: str, a, b, n: int) -> bool:
    """An equality is checked only when it must be an identity, not an equation to solve ("2x + 1 = 7"):
    both sides plain numbers, or the left side is f(...) / f′(x) from the article's definition, or a step in a
    chain of 3+ parts whose two sides use the same variables."""
    if not a.free_symbols and not b.free_symbols:
        return True
    if re.match(r"\s*f\s*[′'(]", left):
        return True
    return n >= 3 and a.free_symbols == b.free_symbols


def check(texts: list[str]) -> list[dict]:
    """Problems for one item. Each: {'code': 'math_step_mismatch', 'detail': ...}."""
    if not HAVE_SYMPY:
        return []
    f = _definition(texts)
    probs = []
    for t in texts:
        for ch in chains(t):
            vals = [_value(p, f) for p in ch]
            for k, ((pa, a), (pb, b)) in enumerate(zip(zip(ch, vals), zip(ch[1:], vals[1:]))):
                if a is None or b is None:
                    continue
                if not _comparable(pa, a, b, len(ch)):
                    continue
                if _equal(a, b) is False:
                    probs.append({'code': 'math_step_mismatch',
                                  'detail': f'math step does not hold: "{pa.strip()} = {pb.strip()}"'})
    return probs
