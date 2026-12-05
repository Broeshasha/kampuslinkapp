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
    'subjects': 'Study tab: my subjects',
    'subject': 'Study tab: one subject (units, rings, gold = mastered, downloads)',
    'unit': 'Study tab: one unit (download with size, lessons)',
    'lesson': 'Lesson reader restyled (real renderer + check questions)',
    'exam': 'Mock exams (start, question by question, answer sheet, summary)',
    'onboarding': 'Onboarding LOOK (stream, username) - logic stays with 1.5.0',
    'match': 'First match vs the labelled Fhemt bot (beginner)',
    'daily5': '«تحدي اليوم» Daily 5 (game, solutions, rewards, reminder, Home card, push texts)',
    'reels': 'Reels (works with zero videos; videos mixed in when they exist)',
    'me': 'Me tab (guest new / guest day 3 / saved account day 10; no wilaya anywhere)',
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
    'spotlight-new-student': 'spotlight for a brand-new student (first match + join channels)',
    'reduce-motion': 'reduce motion on (no auto-advance, no zoom, still dots)',
    'downloading': 'unit downloading (40%)',
    'not-downloaded-mobile-data': 'unit not downloaded, phone on mobile data (size shown first)',
    'downloaded': 'unit downloaded (works offline)',
    'lessons': 'lessons list of the unit',
    'top': 'top of the lesson (chapter colour)',
    'check-question': 'a quick check question between blocks',
    'check-answered': 'check question after answering (instant feedback)',
    'start': 'choose subject 1 / 2 and the mode',
    'question': 'question-by-question mode (timer, points)',
    'answer-on-paper': '«أجب على ورقة الإجابة» with the self-check list',
    'summary': 'end of the exam, before the correction',
    'type': 'type scale and buttons',
    'stream': '«أنا أحضّر...» pick the stream',
    'username': 'username: 3 suggestions + another one + hint',
    'answered': 'right answer, live score bar vs the bot moved',
    'won': 'win screen with confetti',
    'so-close': '"So close! Play again?"',
    'right': 'right answer: solution + "+1 day for your streak"',
    'wrong': 'wrong answer: solution + "Review this lesson"',
    'combo': '3 in a row ⚡ combo',
    'done': 'Daily 5 finished: flame +1, XP, progress to the next milestone',
    'done-surprise': 'finished with a surprise bonus freeze',
    'reminder-prompt': '"Remind you tomorrow? When do you study?"',
    'home-card': 'Home card: ready / in progress / done / loading',
    'home-card-offline': 'Home card offline ("works offline")',
    'push-texts': 'how the reminder and comeback pushes look',
    'sound-setting': 'Settings: game sounds on / off (silent phone = silent)',
    'zero-videos': 'feed with ZERO videos (quiz first)',
    'with-videos': 'feed with videos (Wi-Fi: playing, keyword captions)',
    'silent-full-captions': 'phone on silent: full captions',
    'mobile-data-cover': 'mobile data: cover + play + size (one tap, then autoplay for the session)',
    'predict-pause': '"predict" video: pause point with a question',
    'read-it-instead': 'stall over 4 s: "read it instead" (script + key moments)',
    'quiz-after-video': 'the quiz that follows an important video',
    'flash-card-back': 'flash card flipped',
    'carousel': 'summary carousel',
    'did-you-know': '«هل تعلم؟» card',
    'guest-new': 'guest, day 1: short version (avatar, flame, this week, save progress)',
    'guest-day3': 'guest, day 3: calm save card with the streak, first badges',
    'guest-day3-2': 'guest day 3, scrolled (badges + settings)',
    'saved-day10': 'saved account, day 10: full profile',
    'saved-day10-2': 'day 10 scrolled: road to the bac',
    'saved-day10-3': 'day 10 scrolled: badges, league',
    'saved-day10-4': 'day 10 scrolled: friends (link / code / QR), my group',
    'settings': 'settings',
    'avatar-picker': 'illustrated avatar picker (no photo upload)',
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
order = ['onboarding', 'match', 'daily5', 'home', 'nav', 'channels', 'feed', 'join', 'streak', 'subjects', 'subject', 'unit', 'lesson', 'exam', 'reels', 'me', 'tokens']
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
