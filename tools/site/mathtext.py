"""Turns the lesson texts (plain math like e^{2x}, u_C, and small LaTeX between \\( \\)) into safe HTML. Plain code.

An unknown LaTeX command raises MathError: the article is then refused, never published half broken.
"""
import html
import re


class MathError(ValueError):
    pass


WORDS = {'lambda': 'λ', 'pi': 'π', 'tau': 'τ', 'omega': 'ω', 'theta': 'θ', 'varphi': 'φ', 'sigma': 'σ', 'Delta': 'Δ', 'ell': 'ℓ',
         'times': ' × ', 'cdot': '·', 'approx': ' ≈ ', 'pm': ' ± ', 'mp': ' ∓ ', 'propto': ' ∝ ', 'sum': 'Σ', 'circ': '°', 'log': 'log ',
         'sin': 'sin ', 'cos': 'cos ', 'ln': 'ln ', 'leftrightarrow': ' ↔ ', 'rightarrow': ' → ', 'alpha': 'α', 'beta': 'β'}
ARABIC = '\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF'
INTERVAL = re.compile(r'^ *(?:[A-Za-z(),]+ ?[=∈] ?)?[\[\]][^\[\]]*;[^\[\]]*[\[\]]$')
PAIRS = {')': '(', ']': '[', '}': '{'}


def _round(s, i):
    """The (...) group that starts at s[i]: 10^(-pH). Returns (inside, position after it)."""
    depth = 0
    for j in range(i, len(s)):
        depth += (s[j] == '(') - (s[j] == ')')
        if depth == 0:
            return s[i + 1:j], j + 1
    raise MathError(f'open bracket: {s[:60]}')


def _group(s, i):
    """The {...} group that starts at s[i]; returns (inside, position after it)."""
    if i >= len(s):
        raise MathError('missing argument')
    if s[i] != '{':
        return s[i], i + 1
    depth = 0
    for j in range(i, len(s)):
        depth += (s[j] == '{') - (s[j] == '}')
        if depth == 0:
            return s[i + 1:j], j + 1
    raise MathError(f'open brace: {s[:60]}')


def latex(s):
    """Small LaTeX -> the plain form used everywhere else (keeps ^{} and _{})."""
    out, i = '', 0
    while i < len(s):
        c = s[i]
        if c in '^_' and i + 1 < len(s) and s[i + 1] not in '{\\':
            out += f'{c}{{{s[i + 1]}}}'  # LaTeX: one character only
            i += 2
            continue
        if c != '\\':
            out += c
            i += 1
            continue
        m = re.match(r'\\([A-Za-z]+)', s[i:])
        if not m:
            i += 2  # "\," or "\ " = a small space
            out += ' '
            continue
        cmd, i = m.group(1), i + len(m.group(0))
        if cmd in ('frac', 'dfrac'):
            a, i = _group(s, i)
            b, i = _group(s, i)
            a, b = latex(a), latex(b)
            out += (a if len(a) < 3 else f'({a})') + '/' + (b if len(b) < 3 else f'({b})')
        elif cmd == 'sqrt':
            a, i = _group(s, i)
            out += f'√({latex(a)})'
        elif cmd in ('mathrm', 'text'):
            a, i = _group(s, i)
            out += latex(a)
        elif cmd == 'ddot':
            a, i = _group(s, i)
            out += latex(a) + '″'
        elif cmd in WORDS:
            out += WORDS[cmd]
        else:
            raise MathError(f'unknown LaTeX: {cmd}')
    return re.sub(r'(\d)\{,\}(\d)', r'\1,\2', out)


def _scripts(s):
    """^{..} ^x _{..} _x -> <sup>/<sub> (text is already escaped)."""
    out, i = '', 0
    while i < len(s):
        if s[i] in '^_' and i + 1 < len(s) and (s[i + 1] in '{(' or re.match(r'[^\s.,;:)\]\[]', s[i + 1])):
            tag = 'sup' if s[i] == '^' else 'sub'
            if s[i + 1] == '{':
                a, i = _group(s, i + 1)
            elif s[i + 1] == '(':
                a, i = _round(s, i + 1)
            else:
                m = re.match(r'&[a-z]+;|max|min|eq|tot|[A-Za-zα-ωΑ-Ωℓ]|\d+(?:,\d+)?|[+\-−]\d*|.', s[i + 1:])
                a, i = m.group(0), i + 1 + len(m.group(0))
            out += f'<{tag}>{_scripts(a)}</{tag}>'
        else:
            out += s[i]
            i += 1
    return out


def _trim(run):
    """Cut spaces, end punctuation and brackets that open or close outside the formula. Returns (before, core, after)."""
    a, b = 0, len(run)
    changed = True
    while changed and a < b:
        changed = False
        stack, bad = [], []
        for k in range(a, b):
            if run[k] in '([{':
                stack.append(k)
            elif run[k] in PAIRS:
                if stack and run[stack[-1]] == PAIRS[run[k]]:
                    stack.pop()
                else:
                    bad.append(k)
        if INTERVAL.search(run[a:b]):  # ]0 ; 1[ : the last bracket belongs to the formula
            if run[a] == ' ':
                a, changed = a + 1, True
                continue
            break
        if run[a] in ' .,:;/=-–—' or (a in stack and '[' not in run[a]):
            a, changed = a + 1, True
        elif run[b - 1] in ' .,:;–—([{' or (b - 1 in bad and run[b - 1] == ')'):
            b, changed = b - 1, True
    return run[:a], run[a:b], run[b:]


def fmt(text, lang):
    """Plain lesson text -> HTML. In Arabic each formula is kept left to right."""
    out = _fmt(text, lang)
    if re.search(r'[\^\\]|_\S', re.sub(r'<[^>]+>', '', out)):
        raise MathError(f'math not converted: {text[:80]}')
    return out


def _fmt(text, lang):
    text = re.sub(r'\\\((.*?)\\\)', lambda m: re.sub(r' +', ' ', latex(m.group(1))), text)
    if '\\' in text:
        raise MathError(f'LaTeX left: {text[:80]}')
    if lang != 'ar':
        return _scripts(html.escape(text, quote=False))
    out = ''
    for part in re.split(f'([{ARABIC}«»]+(?:[ ]+[{ARABIC}«»]+)*|: )', text):
        if part == ': ':  # "divide by RC: u = ..." is two formulas, not one
            out += part
            continue
        if not part or re.match(f'[{ARABIC}«»]', part):
            out += html.escape(part, quote=False)
            continue
        before, core, after = _trim(part)
        body = _scripts(html.escape(core, quote=False))
        if len(core) > 1 and re.search(r'[A-Za-zα-ωΑ-Ω0-9ℓ∞ℝ]', core) and not core.isdigit():
            body = f'<bdi dir="ltr">{body}</bdi>'
        out += html.escape(before, quote=False) + body + html.escape(after, quote=False)
    return out
