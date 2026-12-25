# Build +22: shuffle, lesson clips, V2 from the CDN, technology option, Play rating (25 Dec 2026)

Branch feat/social-phase1. Nothing here is live before the founder's phone test. No build was made.

## What
1. **Answer options shuffled** wherever they are shown: Brain session, placement, video question, Challenge (creator),
   swipe cards, Daily 5 question page, Home question, games. One helper: `lib/data/learning/option_order.dart`. The saved /
   sent answer is always the ORIGINAL index. True/false pairs and label options (A, B, أ, I, II) keep their order.
   Challenge friends all see one order, fixed by the Worker (fair); it was already shuffled there.
2. **Lesson clips**: `lib/data/clips/`, `lib/features/lesson/lesson_clip_view.dart`. Read from
   `files.kampus-link.com/lesson-clips/placements.json`, NEVER inside a lesson file (old apps show a card for a block type they
   do not know). Drawn after the block `after`; block list, resume place and progress do not change.
   Wi-Fi: silent, loops while 60 % is visible. Mobile data or "reduce motion": poster, clip on tap. One player at a time.
   Nothing is in the app itself. A clip is downloaded only when 60 % of it is on screen (not when the lesson opens, not while
   flying past). A watched clip stays on the phone: limit 100 MB (60 MB on a full phone), used longest ago goes first, posters
   last. "Get ready for offline" and a subject download (Wi-Fi) save the POSTERS ONLY. The player is thrown away when
   the clip leaves the screen, another clip starts, the app goes to the background or the lesson closes. Posters are decoded at
   screen size and leave the memory two screens away. `?v=<hash>` in every address and the hash in every file name.
   Clip names follow the rule of SQL 221 (`SVT-C01`: capitals and digits, 2-8, dash, 1-8); others are not shown.
   From now on an unknown block type is skipped silently.
3. **Content V2 from the CDN**: `content_v2_index` -> manifest -> chapter files (sha256 checked). No index = old call. CDN down:
   testers use the database, students keep the stored copy or V1.
4. **TM technology option**: one sheet when a TM student opens Study, a small row until chosen, change in the profile.
5. **Counter home_first**: a tap on the first Home card (plan, else hero, else first shelf).
6. **Google Play rating** (`lib/data/prompts/play_review.dart`): Google's own sheet, called 1.5 s after a win when nothing is over
   the result screen. Wins: lesson quiz or Brain session with 70 % or more, streak milestone, won Challenge. No question, reward
   or stars text. Reminder / Telegram sheets go first. Profile > settings: plain link to the Play page.

7. **Streams from the server** (`lib/features/onboarding/stream_sheets.dart`): onboarding and Me > "My studies" (new: a tap opens
   "Change my stream") show exactly `get_onboarding_options().bac.streams`: its order, names, icon key (SQL 233), open or not.
   Open = pick. Closed = "Soon", a tap opens the waiting list. A new stream code needs no app update.
   Icon keys: science, math, tools, trending, book, languages, school, palette, sport, star, computer, globe, music, law;
   missing or unknown = neutral. No answer: the last saved list; none saved: "Try again". "Change my stream" asks the server each
   time it opens. A stream without Daily 5 or first-match files: no first match, "No questions for your stream today", never SE's.
   `set_bac_profile` empties the student's waiting list on the server, so the app asks again after saving (a student who waits for GE
   and studies SE meanwhile is still told).

## Switches (app_config, all false when missing)
| Switch | Opens | SQL |
|---|---|---|
| `lesson_clips` | the clips | 221 |
| `review_prompt_on` | the rating call | 223 |

V2 also needs the release flag `--dart-define=FHEMT_CONTENT_V2_RELEASE=true` at build time, as before.

## Test on the phone
1. Brain session, placement, a video question, swipe cards: the right answer is not always in the same place; a wrong answer is
   shown at the option you tapped.
2. `lesson_clips` on for the test: open a lesson with a clip on Wi-Fi (plays silently, your music goes on), scroll away (stops),
   tap (pause), tap (from the start). Then mobile data: only the picture and the size, clip on tap. Then "Get ready for
   offline", airplane mode, open again: pictures everywhere, only the clips already watched play. Leave in the middle of a lesson and come back: same place.
3. TM test account: Study shows the sheet once; close it; the row stays; choose; change it in the profile.
   Streams: close and open one on the server, open Me > My studies: the list follows without a restart. Pick another stream and
   save: the subjects change, the progress stays. Change back.
4. Rating: ONLY on an internal testing or internal app sharing build from Play (never shows in debug). Account with 3 study
   days, 5 lessons or sessions, no other prompt that day; not the first win after install. Finish a quiz with 70 %.
   Google may still decide to show nothing: that is normal. Settings link: opens the Play page.

## New Arabic texts (please check)
- مقطع قصير بلا صوت / تشغيل / إيقاف مؤقت / إعادة (clip, for screen readers) - صور المقاطع القصيرة (offline sheet: "Pictures of the short clips")
- اختر خيارك في التكنولوجيا - سنعرض لك دروس خيارك فقط. يمكنك تغييره لاحقًا من ملفك. - خيار التكنولوجيا
- لم يُحفظ الاختيار. تحقّق من الإنترنت وحاول مرة أخرى.
- الهندسة المدنية / الهندسة الكهربائية / الهندسة الميكانيكية / هندسة الطرائق
- قيّم Fhemt على Google Play
- غيّر شعبتك - ستتغيّر موادك ودروسك. يبقى تقدّمك محفوظًا. (change my stream)
- لا توجد أسئلة لشعبتك اليوم. (Daily 5 page)

## Not proven
- Nothing was run on a real phone: Google's sheet, sound with other apps, heat, battery, and how smooth the clips look.
- Emulator only (GitHub workflow "Clips on a 2 GB phone", run 51841276014, real clips, sample lessons, Android 10, 1992 MB):
  | | without clips | with clips | limit |
  |---|---|---|---|
  | build p90 | 7.87 ms | 9.03 ms | +4 ms |
  | raster p90 | 55.4 ms | 61.8 ms | +16 ms |
  | raster p99 (no limit was set) | 64.7 ms | **343.8 ms** | - |
  | frames over 32 ms | 99.91 % | 99.62 % | +10 points |
  | memory after GC, lesson 1 / 5 / 10 | 213 / 210 / 207 MB | 209 / 225 / 222 MB | 5 to 10: +15 MB, 1 to 10: +40 MB |

  One player at most, 0 after leaving, 0 playing in the background, mobile data 0 video bytes before the tap.
  The emulator has no graphics chip: every frame is slow there, so the "over 32 ms" line proves nothing, and the p99 (about 1
  frame in 100 stops for a third of a second, probably when a clip starts) must be looked at on a cheap real phone.
- The published placements.json (365 places) fits the V1 source files; live lessons on the server and the V2 files were not checked.
- Streams: only a fake server answer was used in tests, not the live SQL 233.
- V1 lessons: the phone does not know the question names (`q_001`), so q_total / q_right count for V2 lessons only.
- The manifest's `extra` part (V2 exams without a chapter) is not read: no screen in the app shows it today either.

Pictures (sample data): `flutter test test_screens/build22_shots_test.dart --update-goldens --dart-define=SHOT_OUT=<folder>`
