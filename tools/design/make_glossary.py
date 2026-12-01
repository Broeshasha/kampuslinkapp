# Builds docs/claude/ARABIC_GLOSSARY.md from lib/ui/fhemt/fhemt_strings.dart.
# Run from the repo folder:  python tools/design/make_glossary.py
import re

SRC_FILE = 'lib/ui/fhemt/fhemt_strings.dart'
OUT = 'docs/claude/ARABIC_GLOSSARY.md'

src = open(SRC_FILE, encoding='utf-8').read()
q = r"'((?:[^'\\]|\\.)*)'|\"((?:[^\"\\]|\\.)*)\""
pat = re.compile(
    r"String (?:get )?(\w+)(?:\([^)]*\))?\s*=>\s*_t\(\s*(?:" + q + r")\s*,\s*(?:"
    + q + r")\s*,\s*(?:" + q + r")", re.S)
items = []
for m in pat.finditer(src):
    g = m.groups()
    items.append((g[0], g[1] or g[2] or '', g[5] or g[6] or ''))
items.append(('arDays', 'يوم واحد / يومان / N أيام / N يومًا',
              'one day / two days / N days (Arabic number forms)'))

S = {
    'bac': 'https://news.radioalgerie.dz/ar/node/87294 (state radio quoting the ministry: "شهادة البكالوريا دورة 2026")',
    'cal': 'https://www.awras.com/رزنامة-الاختبارات-والعطل-المدرسية-2026-2027-ف/ ("اختبارات الفصل الأول", "السنة الثالثة ثانوي")',
    'mock': 'https://www.echoroukonline.com/ article on the mock bac ("البكالوريا التجريبية بتاريخ 16 ماي")',
    'qism': 'https://www.echoroukonline.com/دخول-مدرسي-بـ50-تلميذا-في-كل-حجرة ("في القسم الواحد")',
    'hissa': 'https://www.echoroukonline.com/تلاميذ-البكالوريا-يرفضون-العودة-إلى-ا (reader comment "حصة واحدة"; weak)',
    'saa': 'https://www.elbilad.net/national/وزارة-التربية-الإعلان-عن-نتائج-بيام-2025-غدا-السبت-على-الساعة-10-صباحا-139996 ("على الساعة 10")',
    'sa': 'https://bac-algerie.net/sujets/2022/bac2022-Sciences-experimentales.pdf (exam header "3 سا و 30 د"; search result only)',
    'sae': 'https://3rabica.org/لهجة_جزائرية ("صعبة: صعيبة") + https://www.ennaharonline.com/الرياضيات-صعيب-والأسئلة-من-الفصول-ال/',
    'shoba': 'dzexams.pro bac papers (header "شعبة العلوم التجريبية"; search result only) + https://eddirasa.com/tag/مواضيع-بكالوريا-2026-علوم-تجريبية/',
    'phys': 'dzexams.pro 3AS physics/chemistry PDFs 29900 and 29802 + eddirasa summaries (search results only)',
    'paperA': 'https://dzexams.pro/ar/bac/fr_le_2023.pdf (official bac paper with the ministry/ONEC header: "الموضوع الأول", "التمرين الأول: (04 نقاط)", "المدة: 03 سا و 30 د")',
    'unitD': 'https://www.dzexams.pro/data/29900/29900.pdf (3AS physics series: "الوحدة الاولى : المتابعة الزمنية لتحول كيميائي", "التمارين")',
    'aonec': 'https://www.a-onec.com/2023/01/bac-exams.html ("مواضيع وحلول بكالوريا 2023", "معاينة وتحميل الملف")',
    'sheetF': 'https://www.dzexams.pro/data/4487/4487.pdf (trial bac SVT 2016: "بعد نقله على ورقة الإجابة")',
    'corrI': 'https://www.dzphysique.com/wp-content/uploads/2025/10/exo_01_majala_unit01.pdf ("تصحيح مقترح للتمرين رقم 01")',
    'dars': 'https://eddirasa.com/tag/ملخصات-دروس-السنة-الثالثة-ثانوي/ ("ملخصات دروس"; search result only)',
    'dialect': 'https://3rabica.org/لهجة_جزائرية (mirror of the Arabic Wikipedia article on Algerian Arabic)',
}
NOTE = {
    'paused': ('Fusha', 'bac'), 'homeMocks': ('Fusha', 'mock'),

    'sessionStarts': ('Fusha', 'hissa'), 'sessionLive': ('Fusha', 'hissa'),
    'notifySession': ('Fusha', 'hissa'), 'sessionAt': ('Fusha', 'saa'),
    'joinWhy': ('Fusha', 'saa'), 'firstPostAt': ('Fusha', 'saa'),
    'roomStudied': ('Fusha', 'sa'), 'bacClass': ('Fusha', 'bac'),
    'bacYear': ('Fusha', 'bac'), 'bacDaysLeftLabel': ('Fusha', 'bac'),
    'joinTitle': ('Fusha', 'shoba'), 'streamSE': ('Fusha', 'shoba'), 'presetHard': ('Darija', 'sae'),
    'unitN': ('Fusha', 'unitD'), 'unitsMastered': ('Fusha', 'unitD'),
    'practice': ('Fusha', 'unitD'), 'bacPapers': ('Fusha', 'aonec'),
    'downloadUnit': ('Fusha', 'aonec'), 'downloaded': ('Fusha', 'aonec'),
    'downloading': ('Fusha', 'aonec'), 'downloadFailed': ('Fusha', 'aonec'),
    'subjectN': ('Fusha', 'paperA'), 'exerciseN': ('Fusha', 'paperA'),
    'duration': ('Fusha', 'paperA'), 'points': ('Fusha', 'paperA'),
    'modeFullPaper': ('Fusha', 'paperA'), 'answerOnPaper': ('Fusha', 'sheetF'),
    'seeCorrection': ('Fusha', 'corrI'), 'lessonN': ('Fusha', 'dars'),
    'lessonsDone': ('Fusha', 'dars'),
}
SPECIAL = {
    'fhemtha': ('Fusha / Darija', 'NOT CONFIRMED online as Algerian Darija. فهمتَها؟ is also correct Fusha ("did you understand it?"). Name of the card in the plan.'),
    'presetExplainAgain': ('Fusha', 'The Darija «عاودلي الشرح» was NOT CONFIRMED online, so this Fusha is used.'),
    'daily5': ('Fusha', 'FOUNDER NAME (brief 1 Dec): «تحدي اليوم». Plain Fusha; «تحدي» is used by Algerian education press (Echorouk «تحدي القراءة»).'),
    'iPrepare': ('Fusha', 'From the approved plan (PLAN_1.5.0 screen A).'),
    'usernameHint': ('Fusha', 'From the approved plan (PLAN_1.5.0 screen B).'),
    'mastered': ('Fusha', 'NOT CONFIRMED online: «متقنة» / «أتقنت» are plain Fusha. Algerian assessment says «مكتسب» (acquired), which sounds technical to students. Reviewer: choose.'),
    'stillLost': ('Fusha', 'The Darija «مافهمتش» was not found online as a word, so this Fusha is used.'),
    'homeMine': ('Fusha', 'FOUNDER DECISION 1 Dec: اختياراتي. The plan word «ديالي» reads Moroccan (Wiktionary: ديال = Moroccan).'),
    'resultsAfter5': ('Fusha', 'FOUNDER DECISION 1 Dec: «إجابات التلاميذ» (all Fhemt students), not «نتائج القسم» (the real class).'),
    'answerToSee': ('Fusha', 'FOUNDER DECISION 1 Dec: «إجابات التلاميذ», not «القسم».'),
    'homeOpenQuiz': ('Fusha', '«اختبار» is avoided on purpose: in Algeria it means a term exam (awras.com calendar "اختبارات الفصل الأول").'),
}
STREAK = {'daysInRow', 'todayProgress', 'todayDone', 'freezes', 'freezeUsed',
          'paused', 'nextMilestone', 'howToEarn', 'streakSheetTitle',
          'celebrateTitle', 'celebrateLine', 'share', 'continueLabel', 'arDays'}
JOIN = {'joinTitle', 'joinWhy', 'joinAll', 'skip', 'continueN', 'joinLater'}
STATES = {'offlineHomeFrom', 'couldntRefresh', 'retry', 'needsInternet',
          'emptyHome', 'offlineCached', 'willJoinOnline', 'emptyChannels'}


STUDY = {'mySubjects', 'unitN', 'lessonsDone', 'lessonN', 'minutes', 'mastered',
         'unitsMastered', 'practice', 'bacPapers', 'downloadUnit', 'downloaded',
         'downloading', 'downloadFailed', 'onMobileData', 'worksOffline',
         'offlineStudy', 'emptySubjects', 'readiness', 'quickQuestion', 'correct',
         'rightAnswerIs', 'tapToZoom', 'continueLesson'}
EXAM = {'modeOneByOne', 'modeFullPaper', 'modeOneByOneHint', 'modeFullPaperHint',
        'duration', 'subjectN', 'exerciseN', 'points', 'timeLeft', 'answerOnPaper',
        'selfCheck', 'next', 'finish', 'summary', 'answered', 'timeUsed',
        'seeCorrection', 'paperChecked'}


CORE = {'daily5', 'daily5Line', 'daily5Progress', 'daily5Done', 'worksWithoutNet',
        'iPrepare', 'streamSE', 'streamM', 'streamUni', 'pickUsername',
        'usernameHint', 'anotherOne', 'firstMatch', 'botBeginner', 'you', 'combo',
        'rightBang', 'notThisOne', 'timeUp', 'solution', 'reviewLesson',
        'streakTick', 'youWon', 'soClose', 'playAgain', 'scoreLine', 'outOf5',
        'daysToMilestone', 'surpriseFreeze', 'streakSafe', 'backHome',
        'remindTomorrow', 'whenStudy', 'slotAfterSchool', 'slotAfterDinner',
        'slotLate', 'permissionNext', 'notNow', 'gameSounds', 'gameSoundsHint'}
REELS = {'didYouKnow', 'tapToFlip', 'swipeUp', 'flashCard', 'summaryCard',
         'onDataSize', 'playVideo', 'savedOnPhone', 'predictNext', 'readInstead',
         'keyFrames', 'afterVideoQuiz', 'offlineSaved', 'weakSpot', 'captions'}
ME = {'avatar', 'chooseAvatar', 'saveProgress', 'saveProgressLine', 'saveStreakLine',
      'linkGoogle', 'thisWeek', 'minutesStat', 'answersStat', 'bestCombo',
      'bacJourney', 'goldUnits', 'badges', 'nextBadges', 'league', 'leagueGold',
      'leagueRank', 'friends', 'addFriendHow', 'myCode', 'scanQr', 'shareLink',
      'friendStreak', 'myGroup', 'members', 'othersSee', 'settings', 'language',
      'notifications', 'reminderTime', 'autoplay', 'wifiOnly', 'dataSaver',
      'dataMeter', 'downloadAll', 'showEverything', 'reportBlock', 'deleteAccount',
      'guest', 'notifDaily', 'notifStreak', 'notifLive', 'notifChannels'}
PUSH = {'pushDaily', 'pushDailyLine', 'pushComebackPct', 'pushComebackPlain'}


def where(n):
    if n in CORE:
        return 'Core loop (onboarding look, first match, «تحدي اليوم», rewards, reminder)'
    if n in ME:
        return 'Me tab'
    if n in REELS:
        return 'Reels tab'
    if n in PUSH:
        return 'Push texts (preview; real ones in kl_notification_templates)'
    if n in STUDY:
        return 'Study tab (subjects, unit, lesson reader)'
    if n in EXAM:
        return 'Mock exams'
    if n.startswith('spot') or n in ('startsIn', 'open', 'watch', 'revise', 'slideOf'):
        return 'Home spotlight carousel'
    if n.startswith('tab') or n in ('liveNow', 'liveIn', 'nightBattle'):
        return 'Nav bar'
    if n in STREAK:
        return 'Streak (flame, sheet, celebration)'
    if n in JOIN:
        return 'Join-channels screen'
    if n in STATES:
        return 'Offline / error / empty states'
    if n.startswith('home') or n in (
            'studyingNow', 'registered', 'seatsFree', 'remindMe', 'joinNow',
            'play', 'start', 'pick', 'continueChapter', 'bacDaysLeftLabel',
            'bacClass', 'botLabel', 'replayLabel', 'levelMedium', 'days',
            'myChannels', 'channelsForYou', 'allChannels', 'imIn'):
        return 'Home'
    return 'Channels (list, feed, posts)'


def cell(t):
    return t.replace('\\n', ' ').replace("\\'", "'").replace('|', '/')


rows = []
for n, ar, en in items:
    kind, src = 'Fusha', 'Plain Fusha UI word, no Algerian variant (not searched one by one)'
    if n in NOTE:
        kind, key = NOTE[n]
        src = S[key]
    if n in SPECIAL:
        kind, src = SPECIAL[n]
    rows.append(f'| {cell(ar)} | {cell(en)} | {kind} | {where(n)} (`{n}`) | {src} | yes |')

HEAD = f"""# ARABIC GLOSSARY - Fhemt Phase 2 screens (for the native Algerian reviewer)

Made by `tools/design/make_glossary.py` from `{SRC_FILE}` (1 Dec 2026). **Every line is "needs native check = yes" until
the Algerian reviewer signs it off.**

How it was checked (web search, 1 Dec 2026):
- **School terms and Darija** were searched one by one on Algerian sources (state radio quoting the ministry, Algerian
  press, Algerian exam papers, a reference page on Algerian Arabic).
- **Not reachable:** onec.dz refused the connection and no education.gov.dz page with these terms was found. So no term
  is confirmed from the ministry or ONEC website itself.
- **Plain UI words** (Join, Skip, Save, Retry...) are standard Fusha with no Algerian variant; not searched one by one.
- **Rule:** if an Algerian Darija phrase could not be confirmed online, simple Fusha is used instead.
- Reviewer: add a column with OK or your correction. Flag anything that sounds Egyptian, Gulf, Levantine or Moroccan.

## A. App texts ({len(rows)})

| Arabic | English meaning | Fusha or Darija | Where in the app | Source (shows Algerians use it) | Needs native check |
|---|---|---|---|---|---|
"""

TAIL = f"""
## B. School and subject terms (channel names, sample content, later screens)

| Arabic | English meaning | Fusha or Darija | Where in the app | Source (shows Algerians use it) | Needs native check |
|---|---|---|---|---|---|
| بكالوريا | baccalaureate (the bac) | Fusha | everywhere | {S['bac']} | yes |
| باك | bac (short, spoken) | colloquial | NOT used in app text (formal بكالوريا instead) | https://www.elbilad.net/ headline "“الباك” و “البيام”" | yes |
| شعبة العلوم التجريبية / علوم تجريبية | experimental-sciences stream (SE) | Fusha | channel names, join screen | {S['shoba']} | yes |
| شعبة الرياضيات / رياضيات | mathematics stream (M) | Fusha | channel names (M) | https://www.a-onec.com/2022/11/inscription-bac-math.html (not the official ONEC site; search result only) | yes |
| الرياضيات | mathematics | Fusha | subject / channel | https://shbabbek.com/show/285994 (secondary, probably not Algerian) | yes |
| العلوم الفيزيائية | physical sciences (physics + chemistry) | Fusha | subject / channel (replaces «الفيزياء») | same | yes |
| علوم الطبيعة والحياة | natural and life sciences (SVT) | Fusha | subject / channel (replaces «العلوم الطبيعية») | same | yes |
| اللغة العربية وآدابها | Arabic language and literature | Fusha | subject (later) | same | yes |
| اللغة الفرنسية / اللغة الإنجليزية / اللغة الأمازيغية | French / English / Tamazight | Fusha | subjects (later) | same (short forms الفرنسية، الإنجليزية، الأمازيغية) | yes |
| الفلسفة / التاريخ والجغرافيا / العلوم الإسلامية | philosophy / history-geography / Islamic sciences | Fusha | subjects (later) | same | yes |
| السنة الثالثة ثانوي | 3rd year of secondary school (3AS) | Fusha | channel names | {S['cal']} | yes |
| الوحدة | unit (textbook chapter) | Fusha | Study tab | {S['unitD']}. SVT groups units into «المجال التعلمي»; maths word not confirmed (teachers say «باب» or the topic name). | yes |
| الموضوع الأول / الموضوع الثاني | subject 1 / subject 2 (the candidate picks one) | Fusha | mock exams | {S['paperA']} | yes |
| ورقة الإجابة | the answer sheet | Fusha | mock exams («أجب على ورقة الإجابة» replaces the plan's «أجب على الورقة») | {S['sheetF']} | yes |
| الإجابة النموذجية / التصحيح النموذجي وسلم التنقيط | official model answer / model correction and marking scheme | Fusha | correction screen (later) | https://dzexams.pro/ar/bac/islam_all_2020.pdf + https://www.ennaharonline.com/إعداد-وتصحيح-امتحان-البكالوريا-وزير-ا/ | yes |
| تحميل | download | Fusha | downloads | {S['aonec']}. «تنزيل» (Middle East) not used. | yes |
| ملخص | summary | Fusha | cards (later) | https://eddirasa.com/tag/ملخصات-البكالوريا/ (search result only) | yes |
| تحدَّ صديقًا | challenge a friend | Fusha | "Challenge a friend" (later) | https://www.echoroukonline.com/ («تحدي القراءة» competition; search result only) | yes |
| فرض | in-class test | Fusha | later (challenge calendar) | eddirasa.com "رزنامة الفروض" (search result only) | yes |
| اختبار / اختبارات الفصل الأول | term exam / term-1 exams | Fusha | Home banner | {S['cal']} | yes |
| البكالوريا التجريبية | mock bac (bac blanc) | Fusha | Home mocks shelf | {S['mock']} | yes |
| القسم | the class (group of students) | Fusha | NOT used for poll results (results come from all students: «إجابات التلاميذ») | {S['qism']} | yes |
| حصة | class session / period | Fusha | 20:00 study session | {S['hissa']} | yes |
| معامل | subject coefficient | Fusha | readiness bars (later) | https://shbabbek.com/show/285994 (do NOT copy its numbers: they do not add up) | yes |
| على الساعة 20:00 | at 20:00 | Fusha (Algerian press style) | session times | {S['saa']} | yes |
| سا | hours (abbreviation) | Fusha | room total | {S['sa']} | yes |
| ثنائي القطب RC، ثابت الزمن، النظام الدائم، ناقل أومي، شحن المكثفة | RC circuit, time constant, steady state, resistor, charging the capacitor | Fusha (3AS physics) | sample posts | {S['phys']}. Moroccan books say «موصل أومي», «التتبع الزمني»: not used. | yes |
| زمن نصف التفاعل، المتفاعل المحد، تقدم التفاعل، المتابعة الزمنية لتحول كيميائي | half-reaction time, limiting reactant, advancement, following a reaction over time | Fusha (3AS chemistry) | sample posts | same | yes |

## B2. Telegram channel texts (tools/social/telegram_post.py)

| Arabic | English meaning | Fusha or Darija | Where | Source | Needs native check |
|---|---|---|---|---|---|
| سؤال اليوم | question of the day | Fusha | daily quiz poll, 13:00 Algiers | plain Fusha (same as the app) | yes |
| حصة المراجعة الآن · 5 أسئلة جديدة في التطبيق | revision session now · 5 new questions in the app | Fusha | 20:00 Algiers message + Play Store link | founder's text (brief 1 Dec); «حصة» = class session ({S['hissa']}) | yes |
| علوم الطبيعة والحياة / الرياضيات / العلوم الفيزيائية | natural and life sciences / mathematics / physical sciences | Fusha | subject tag on the poll | official subject names (section B) | yes |
| علوم تجريبية / رياضيات | experimental sciences / mathematics (stream) | Fusha | stream tag on the poll | {S['shoba']} | yes |
| بكالوريا 2023 | bac 2023 | Fusha | tag, only when the question has a real source exam year | {S['bac']} | yes |
| أسئلة أخرى مثل هذا في التطبيق 👇 | more questions like this in the app 👇 | Fusha | end of the 21:30 solution reply | founder's text (1 Dec) | yes |
| الحل الكامل على الساعة 21:30 | full solution at 21:30 | Fusha | poll pop-up when the solution is longer than 200 characters | «على الساعة» = Algerian press style ({S['saa']}) | yes |

## C. Darija phrases checked (used or not)

| Arabic | English meaning | Fusha or Darija | Where in the app | Source | Needs native check |
|---|---|---|---|---|---|
| صعيبة! | it's hard! | Darija | preset reply | {S['sae']} | yes |
| فهمتها؟ | did you get it? | Darija / Fusha | «فهمتها؟» card | NOT CONFIRMED online as Darija (also correct Fusha) | yes |
| عاودلي الشرح | explain it to me again | Darija | NOT USED (now «أعد الشرح») | NOT CONFIRMED online | yes |
| مافهمتش | I didn't understand | Darija | NOT USED (now «لم أفهم بعد») | word not found; the ما...ش pattern is Algerian ({S['dialect']}) | yes |
| يعطيك الصحة | thank you / well done | Darija | not used yet (planned preset phrase) | {S['dialect']} ("يعطيك الصحة") + Echorouk reader comment | yes |
| تاعي / نتاعي | mine | Darija (Algerian) | option for the Home "Mine" shelf | {S['dialect']} ("نْتاعي") | yes |
| ديالي | mine | Darija (mainly Moroccan) | NOT USED (was in the plan) | https://en.wiktionary.org/wiki/ديال (Moroccan Arabic only) | yes |
| كمّل، بزاف، واش، ماشي | continue, a lot, what / is it, not | Darija | not used in app text | {S['dialect']} | yes |
| سهارة 2027 / جماعة الفجر | "night owls 2027" / "dawn group" (group names) | Darija / Fusha | gallery sample only (names from the founder's plan) | not checked | yes |
"""

open(OUT, 'w', encoding='utf-8').write(HEAD + '\n'.join(rows) + '\n' + TAIL)
print(f'{len(rows)} app texts written to {OUT}')
