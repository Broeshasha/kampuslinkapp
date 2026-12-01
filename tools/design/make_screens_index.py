# Writes docs/claude/screens/INDEX.md from the PNGs made by
#   flutter test test_screens --update-goldens
# Run from the repo folder:  python tools/design/make_screens_index.py
import os
import re

DIR = 'docs/claude/screens'

SCREEN = {
    'nav': 'Floating 4-tab bar + Live signal on the Home icon',
    'home': 'New Home (from home.json)',
    'channels': 'Channels list (My channels / Channels for you)',
    'feed': 'One channel feed (Physical sciences · SE)',
    'join': '"Join your stream\'s channels" (end of onboarding)',
    'streak': 'Streak look (flame, freezes, sheet, celebration)',
    'tokens': 'Design tokens (colours, subject colours, type)',
}
STATE = {
    'states': 'every Live signal state: none, 25 min, 5 min, live, night',
    'ready': 'normal, top of the screen',
    'ready-2': 'normal, scrolled down once',
    'ready-3': 'normal, scrolled down twice',
    'ready-4': 'normal, scrolled to the end',
    'loading': 'loading (skeleton placeholders)',
    'empty': 'empty (nothing yet)',
    'offline': 'offline (last saved copy + chip)',
    'error': 'error (could not refresh + Retry)',
    'poll-answered': 'question of the day after answering: class % appears',
    'still-lost': '«فهمتها؟» card after "Still lost": simpler version / video',
    'session-upcoming': '20:00 session before it starts (Notify me)',
    'two-joined': 'after tapping Join on 2 channels (button: Continue (2))',
    'parts': 'flame chips for every milestone tier',
    'parts-2': 'freezes, streak sheet, share card',
    'sheet': 'streak sheet (tap the flame)',
    'celebration': 'milestone celebration (7 days)',
    'colours': 'colour tokens',
    'type': 'type scale and buttons',
}
LANG = {'ar': 'Arabic (RTL)', 'fr': 'French'}

files = sorted(f for f in os.listdir(DIR) if f.endswith('.png'))
by_screen = {}
for f in files:
    m = re.match(r'(.+?)_(.+)_(ar|fr)\.png$', f)
    if not m:
        continue
    screen, state, lang = m.groups()
    by_screen.setdefault(screen, {}).setdefault(state, {})[lang] = f

out = ['# Screens - Fhemt Phase 2 (made from mock data)', '',
       'Phone size 360 x 780 (picture 720 x 1560). Dark theme. Made by',
       '`flutter test test_screens --update-goldens`; this list by',
       '`python tools/design/make_screens_index.py`.', '',
       'Notes: all numbers are sample numbers (real screens draw only real',
       'counts). Arabic texts: NEEDS NATIVE CHECK (see ../ARABIC_GLOSSARY.md).',
       'Emoji come from the Windows emoji font in these pictures; phones use',
       'their own.', '']
order = ['home', 'nav', 'channels', 'feed', 'join', 'streak', 'tokens']
for screen in order + [s for s in by_screen if s not in order]:
    if screen not in by_screen:
        continue
    out += [f'## {SCREEN.get(screen, screen)}', '',
            '| State | Arabic | French |', '|---|---|---|']
    for state, langs in by_screen[screen].items():
        cells = [f'[{langs[l]}]({langs[l]})' if l in langs else '-'
                 for l in ('ar', 'fr')]
        out.append(f'| {STATE.get(state, state)} | {cells[0]} | {cells[1]} |')
    out.append('')
open(os.path.join(DIR, 'INDEX.md'), 'w', encoding='utf-8').write('\n'.join(out))
print(f'{len(files)} pictures listed in {DIR}/INDEX.md')
