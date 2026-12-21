# Fhemt on cheap phones: offline, lite, speed and premium feel (audit, 21 Dec 2026)

INSPECTION ONLY. Nothing was changed for this audit: no code, no SQL, no switch, no build, no deploy.
What I inspected: build 1.4.1+19 (`build/releases/kampuslink-1.4.1+19.aab`) and the code on branch `feat/phase2-design`.
Reference phone: Villaon V30 (2 GB).
Evidence is given as `file:line` (in `lib/` unless said otherwise).
Words like "about" mean "estimated, not measured on a phone". The phone tests at the end measure them for real.

Colours: GREEN = good. AMBER = works, but should be better. RED = a real problem for students.

> One note before the audit. Just before this task, the founder said yes to "make lesson pictures from internet
> links work offline". That change is written and tested (`lib/render/lesson_image_cache.dart`,
> `test/render/lesson_image_cache_test.dart`), but it is **NOT committed**, because this task says "change nothing".
> It is item 9 in the Top 15. The founder decides whether to commit it.

---

> **CORRECTION (21 Dec, later):** point 1 below is WRONG. `p2_home_v2`, `p2_onboarding`, `p2_new_look` and
> `p2_channels` are already `true` for everyone (SQL 117, run 4 Dec, test 118 5/5). The "founder-only" came from an
> outdated code comment. Students on 1.4.1+ get the new Home; the brain plan card needs brain mode on (switch step 4).
> See PRODUCTION_SWITCHES.md section 0b.

## The 5 things that matter most (short version)

1. **The new Home (with the brain plan) is behind a server switch that is NOT in the production list.**
   - The switch is `p2_home_v2`. It is founder-only today (`app/router.dart:300-304`).
   - Without it, students get the old Home. They then never see the brain plan card or Find your level, and several pages become hard to find.
   - PRODUCTION_SWITCHES.md must get a step for it (and for `p2_onboarding`, `p2_new_look`, `p2_channels` if they are meant for launch).
2. **"Connected but no data" is treated as online.**
   - Examples: a phone on Wi-Fi without internet, or with an empty data bundle. This is very common in Algeria.
   - The app then shows no offline strip, and every screen waits out its full timeout: Home up to 30 s, a new lesson chapter up to 30 s, the brain 12 s per file.
   - Evidence: `core/connectivity/connectivity.dart:57-58` (`if (osOnline) return true;`).
3. **There is no "download everything" for the new content.**
   - "Download now" covers only the V1 modules of the current semester (`data/sync/sync_controller.dart:622-634`).
   - Not covered: V2 chapters, lesson pictures, brain files and game pools. Each of them is saved only when the student opens it.
   - The "Download all" and "Data saver" items in Me do nothing (`ui/fhemt/me/me_view.dart:861-874`: `onTap: () {}`, `onChanged: (_) {}`).
4. **Data use: every language is downloaded, and some files are fetched again every time.**
   - Lesson files hold all languages; the phone keeps only the ones it needs (`data/content/content_source.dart:107`).
   - Home, channels, Daily 5 and the art list are fetched again on every open, and the brain files every day, with no "has it changed?" check. No ETag is used anywhere in `lib/`.
5. **Android Back on Study, Reels or Play closes the app instead of going to Home.** There is no back handler on the tab roots.

The good news:
- Lite mode exists and is automatic on 2 GB phones.
- The app is small on the phone: the 87.6 MB file is mostly debug data, and the real download is about 17 MB.
- Answers saved offline are never counted twice.
- Arabic and right-to-left are done carefully.
- Bots are always labelled as bots.

---

## A. Offline

| Area | Colour | What we found | Evidence |
|---|---|---|---|
| Home | GREEN | Shows the saved copy at once (also offline) and refreshes in the background. If the refresh fails, the copy stays with an "offline" chip. | `data/home/home_repository.dart:58-89,120-137` |
| Study V1 (lessons, cards, quizzes) | GREEN | Everything lives in the phone's database once a module is downloaded. A module that was never downloaded says "Connect to the internet to download it". | `features/modules/module_page.dart:444-450` |
| Study V2 (new lessons) | AMBER | A V2 module is saved only when its page is opened online. If a chapter is missing offline, it quietly falls back to V1. Waits: list 12 s, chapter 30 s. | `data/content/content_v2_study.dart:15-21,145-195,266`; `content_v2.dart:39` |
| Brain plan, sessions | AMBER | Runs on the phone. Its extra files are fetched once a day, only for subjects already used. A subject never opened online has no brain data. | `data/brain/brain_plan_data.dart:64-103` |
| Placement (Find your level) | AMBER | For a subject never opened online, the question bank is empty and the page shows "none" (a clean end). | `features/brain/placement_page.dart:61,100-103` |
| Daily 5 | GREEN | Tries the network first, then the saved copy. The next 7 days are fetched ahead. | `data/core_loop/core_loop_repository.dart:95-104,147-160` |
| Games (worlds, bot matches) | GREEN | Question pools are saved after one visit. Offline shows a proper empty state. | `data/games/duel_pool.dart:190`; `games_providers.dart:239-246` |
| Night Battle, duels, challenge a friend | GREEN (by design online) | Clear "needs the internet" plus Try again. Night Battle gives up after 5 s with a friendly message. | `features/nb/nb_game_page.dart:281-314` |
| Reels cards | GREEN | Built only from the phone's own database. (Videos are off for launch.) | `data/reels/reels_source.dart:21,143,233` |
| Me, settings | GREEN | The saved copy is used. | `data/profile/live_division.dart:33-51` |
| Reminders on the phone | GREEN | Scheduled on the phone, so they work offline. Server notifications need the internet, of course. | `data/reminders/` |
| Lesson pictures from internet links | RED today, GREEN with the uncommitted fix | Today they are only kept in memory, so after the app is closed they disappear offline (no error, just gone). With the fix they are saved on the phone after one view. Pictures inside the lesson itself (SVG or embedded) were always fine. | `render/figure_block.dart:238-256` |
| "Download everything" | AMBER/RED | Only V1 modules of the current semester (`sync_controller.dart:341-348,622-634`). V2, pictures, brain files, game pools and other semesters are not included. The Me "Download all" tile does nothing. | `ui/fhemt/me/me_view.dart:871-873` |
| "Connected but no data" | RED | Counted as online, so there is no offline strip and long waits on every screen. The servers are only checked when the phone itself says "no network". | `core/connectivity/connectivity.dart:57-64` |
| Work saved offline (answers, XP, lesson done) | GREEN / AMBER | GREEN: every action gets a unique id, so a repeat counts as "duplicate" and nothing is counted twice (`data/sync/outbox_repository.dart`, `outbox_sync.dart` batches of 25, up to 5,000 per sync). AMBER: no size or age limit, and one action the server never answers blocks the newer ones behind it (strict order). | `data/sync/outbox_sync.dart` |
| Brain events saved offline | AMBER | Sent in batches of 500, at most 2,000 per run. Hard cap of 20,000 rows: the oldest are deleted **even if not uploaded**. Lines carry no event id, so a lost server reply can make a batch count twice. | `data/brain/brain_service.dart:91-95,688-703`; `brain_uploader.dart` |
| Brain backup | GREEN | Every 12 h. The number only goes up, and the server keeps the higher one, so repeats are safe. | `data/brain/brain_backup.dart:12-15` |
| Endless spinners | AMBER | All network waits have time limits. 3 pages read local data with no error branch, so a database error would spin forever: brain session, placement, Daily 5 question. One debug page shows raw error text: the founder-only V2 preview. | `features/brain/brain_session_page.dart:120-135,469`; `placement_page.dart:96-104`; `daily5/question_page.dart:44-48`; `content_v2/content_v2_preview_page.dart:28,103` |

**A2. How does a student get ready to go offline today?**
1. Profile > Downloads > Download now (V1, this semester).
2. Open every module page once (for V2).
3. Scroll through every lesson with pictures (with the fix: view them once).
4. Open the brain plan and Find your level once per subject.
5. Open the games map.
6. Open Daily 5 (this fetches 7 days ahead).

That is far too many steps. One "Get ready for offline" button should do all of it (Top 15, item 3).

**A3. How many lesson pictures are internet links?** **None today.** A read-only scan found 0 picture links in the 1,511 published
V1 files (`kampuslink-content/_cdn_out`) and 0 in the 1,302 V2 files (`kampuslink-content/v2`). All lesson pictures are
SVG or embedded, so nothing disappears offline today. The fix (commit 61f62d9) is a safety net for future content.

**A4. After many days offline:**
- Answers and XP: nothing is lost and nothing doubles. They all go out when the internet comes back (up to 5,000 per sync).
- Brain events: after about 20,000 events, the oldest are dropped. That is roughly weeks of heavy use.
- The streak counts offline days.

---

## B. Lite and low-end phones

| Area | Colour | What we found | Evidence |
|---|---|---|---|
| App size | GREEN | The AAB is 87.6 MB, but **48 MB of it is debug data Google keeps** (debug symbols 44.3 MB + the obfuscation map 3.6 MB). The real per-phone download is **about 17 MB** for one ABI: native code 13 MB (Flutter engine 4.7-5.6 MB, our code `libapp.so` 6.6-7.3 MB, sqlite 0.9 MB) + Java code 2.2 MB + fonts 1.4 MB + rest 0.8 MB. Google Play already splits per ABI from an AAB. | my zip breakdown of the AAB |
| What could shrink it | — | Little to gain. Two options: (1) download only the needed languages (this saves data, not app size); (2) NotoSansMath 1 MB could be subset. Do NOT remove armeabi-v7a: many 2 GB phones run 32-bit. | — |
| Start-up | GREEN/AMBER | Before the first screen the app only reads the settings file and one small unlock write. Database, Supabase, Firebase, reminders and the RAM check all start after or in parallel. AMBER: big JSON copies live in the settings file (Home, channels, Daily 5, art list, up to 256 KB each), and the whole file is read before the first frame. Brain files are decoded on the main thread. **Estimated cold start on the V30: about 2.5-4 s to a Home from the saved copy** (not measured). | `main.dart:46-142`; `data/brain/brain_plan_data.dart:44,90`; `core/json/json_isolate.dart:11-22` |
| Memory | AMBER | GREEN: max 2 video players; the image cache is cut to 40 MB on low-end phones (`core/device_class.dart:136-145`); most pictures are decoded at screen size. AMBER: the lesson reader keeps every block of a long lesson alive (a Column, not a lazy list) (`render/lesson_view.dart:224-240`); chapter art is decoded at full size (`chapter_art.dart:165`); the art and brain memory caches never shrink. The 40 MB image cap is not applied when the student turns lite on by hand. | as listed |
| Jank (stutter) | AMBER | The new Home watches about 40 data sources in one widget, so any change rebuilds the whole Home (`features/daily5/fhemt_home_page.dart:225-707`). Night Battle redraws the whole game page 4 times a second (`nb_game_page.dart:168-169`). These keep animating in lite mode: the spotlight auto-advance every 5 s, the figure shimmer, the case-reveal blur and the celebration burst. | `spotlight.dart:220`; `compact_figure.dart:209-214`; `case_set_view.dart:933-946`; `ui/celebration_burst.dart` |
| Data use | AMBER/RED | GREEN: lesson files are named by their content, so they download only when changed (`content_source.dart:13-16`), and the server sends the catalog only if it changed. RED: all languages are downloaded (`content_source.dart:107`). A bac stream is **about 50-90 MB of raw lesson files** (module 3001 alone 26 MB, 3011 21 MB), maybe 10-25 MB if the CDN compresses (not checked). AMBER: brain files about 0.5-1 MB every day again; Home, channels, Daily 5 and the art list on every open; no ETag anywhere. Data saver: only for video; the Me switch is a placeholder. | `data/home/home_repository.dart:97`; `channels_repository.dart:68-88`; `brain_plan_data.dart:64-104` |
| Battery / background | GREEN | Only INTERNET and notification permissions. Exact alarms, full-screen intents and the ad ID are removed. No location, no wake lock, no foreground service. A sync every 13-17 min while the app is alive, plus on resume. Old background jobs are cancelled on the new notification system. | `android/app/src/main/AndroidManifest.xml:3-12`; `app/sync_triggers.dart:50-56` |
| Storage | AMBER | Estimated database after a full stream: **about 20-45 MB** (not measured). Video cache is capped at 200 MB (100 MB when the phone is nearly full) and Android may clear it. Brain events capped at 20,000. AMBER: lesson pictures (with the fix, up to 2 MB each) and chapter art have **no total limit and no cleanup**. | `data/db/tables.dart`; `video_cache_io.dart:22`; `render/lesson_image_cache.dart` |

---

## C. Smarter and faster

| Area | Colour | What we found | Evidence |
|---|---|---|---|
| Network at start | AMBER | After the first frame: Supabase and Firebase start, then the first sync (2 s later on low-end phones): outbox, then `app_open` (me + wallet + catalog in one call), plus a full module check every 24 h. Also the brain tick, push token and notif prefs, the art list, and Home JSON. | `app/sync_triggers.dart:63-94`; `sync_controller.dart:410-440,552-685` |
| Could be cached / skipped | AMBER | Home, channels, Daily 5 and the art list: use the saved copy if it is a few minutes old, or ETag. Brain files: send their version in `app_open` (like the lesson files) instead of every day. Skip the art list when offline. Download only the needed languages. | — |
| Phone database | GREEN/AMBER | 13 indexes. AMBER: brain events have no index for the Reels "seen" query (a full scan of up to 20,000 rows). Several "one database call per lesson" loops during download and import (50-120 calls instead of 1). | `data/db/app_database.dart:53-98`; `data/video/video_providers.dart:375-379`; `data/sync/module_downloader.dart:284-304`; `bundle_importer.dart:312-336` |
| Server database | GREEN (quick look) | `app_open` reads small tables. Main tables have indexes. Not a full review. | `backend/sql/55_CDN2_PATHS.sql` |
| Lite mode today | GREEN (exists) / AMBER (gaps) | Automatic when RAM ≤ 3.4 GB or Android's low-RAM flag. The student can override it, and so can a server switch. In lite: no blur or glow, still shimmer, fewer confetti pieces, no card flip or zoom, smaller art, plain background, 40 MB image cache, smaller brain plan, later first sync. Video has its own data-saver logic (follows Android Data Saver). **Gaps:** lite does not stop the spotlight timer, figure shimmer, case blur or celebration burst; it has no lighter page transitions; and nothing changes for data use (no Wi-Fi-only downloads, no "smaller pictures"). | `core/device_class.dart:13-44,123-145`; `ui/fhemt/look.dart:24-31,61-64`; `data/video/video_policy.dart:30-60` |

**What lite mode should also switch:**
- Stop the auto-moving spotlight and all shimmers.
- No blur anywhere.
- Simple fade page transitions.
- The 40 MB image cache also when lite is turned on by hand.
- Downloads on Wi-Fi only (when "Data saver" is on).
- Brain files once a week instead of daily.

---

## D. Premium look, navigation and polish

### Navigation map (what a student can reach, and how)

```
Start: splash -> onboarding (first time) -> Home
BOTTOM PILL (tabs come from the server; default Home · Study · Reels · Play; no Me tab)
├─ HOME
│   ├─ avatar (top) -> Profile (a page above the tabs)
│   │    ├─ Settings · Saved · Downloads (only way to "Download now") · Notifications
│   │    └─ founder only: doctor, diag, founder pages, V2 preview
│   ├─ OLD Home (students today): module cards -> jump into the Study tab
│   ├─ NEW Home (switch p2_home_v2, founder only):
│   │    ├─ Today's plan card -> brain session / Find your level ("how long" sheet)
│   │    ├─ shelves -> Daily 5, Reels, channels, challenge, Night Battle, review, games map, Study
│   │    └─ sheets: streak, item menu (⋯), report; milestone dialog
│   └─ Resume bar (above the pill) -> last lesson / reel / game level
├─ STUDY
│   └─ module page -> lesson (full screen) -> quiz -> next lesson
│        ├─ practice, exams (start sheet, leave dialog)
│        └─ Skill map -> Find your level
├─ REELS -> swipe cards (videos off) ; full-screen reels with a close X
└─ PLAY
    ├─ Night Battle -> lobby -> game -> result -> report / replay
    ├─ Quick match / subject world -> world map -> level sheet -> game -> result
    ├─ Challenge a friend (only after unlock 3) -> make -> play -> share ; friend opens link
    └─ "Study" -> Study tab
Redirects: /shop -> Home, /me -> Profile, /profile/reminders -> Notifications
```

| Area | Colour | What we found | Evidence |
|---|---|---|---|
| Tab memory | GREEN | Each tab keeps its pages and scroll position. Tapping the same tab goes back to its top. | `app/router.dart:289`; `app_shell.dart:106` |
| Dead ends | GREEN | None found. Pages opened from a link fall back to Home. | `features/profile/profile_page.dart:143-181`; `reels_page.dart:115-121` |
| Android Back on Study / Reels / Play | RED | Closes the app. Expected: go to Home first, then close. | no back handler on any tab root |
| Old Home links | AMBER | The old Home jumps into the Study tab (replacing what was open there), so Back does not return to Home. The new Home opens pages on top instead (better). | `features/home/home_page.dart:507,529,551`; `resume_bar.dart:27` |
| Leaving a game by mistake | AMBER | A "leave?" question exists for game levels and exams, but not for the Night Battle live game, Daily 5 or the lesson quiz. One back swipe can drop a live game. | `games_pages.dart:691`; `exam_pages.dart:429` |
| Hidden pages | AMBER | Downloads: only via avatar > Profile. Review: only a new-Home shelf or a notification. Brain plan and placement: only the new Home (founder-only) or Skill map. Challenge: only after unlock 3. | as listed |
| Pages outside the router | AMBER | About 21 pages open "by hand" (brain session, placement, skill map, games map, level play, practice, exam steps). A notification or link cannot open them, and screen statistics miss them. | `app/router.dart:400-406` |
| Page transitions | AMBER | No app-wide style: most pages use Flutter's default Android animation (about 300 ms). The games map uses a custom "grow from the tile" (380 ms), which is the heaviest one (it repaints the whole page each frame). Sheets and dialogs use defaults. No hero animations. There are two motion token sets with different "slow" values (300 vs 350 ms) and about 30 widgets with their own timings. There is no lite version of transitions. | `ui/fhemt/motion.dart:282-321`; `core/theme/tokens.dart:16-21`; `ui/fhemt/tokens.dart:411-420` |
| White flashes | GREEN | Every page has a solid background colour. One small risk: the Android start window colour in the light theme may differ from the app's. | `android/app/src/main/res/values/styles.xml:20` |
| Colours | GREEN | One palette file. Zero raw colour codes in screens. | `core/theme/palette.dart` |
| Sizes, corners, spacing | AMBER | 93 hard-coded font sizes, 45 hard-coded corner radii and 72 hard-coded paddings outside the tokens. Worst: chat, core loop, module page. | grep counts |
| Loading / empty / error states | AMBER | Two systems. New: skeletons (about 10 places) and illustrated empty states (7 files). Old: spinners (47 uses) and the old Loading / Empty / Error views (18 / 15 / 9 files). | `ui/states.dart`; `ui/fhemt/skeleton.dart`; `ui/fhemt/empty_state.dart` |
| Screens that look old or unfinished | AMBER | Old Home (the default for students today), Study module list (plain, big empty gap), exam/practice pages (different dark background), reminders pages, Profile > Downloads / Saved / semester sheet, onboarding old steps, preview page, chat. | `features/home/home_page.dart`; `features/modules/library_tab.dart`; `features/assess/`; `features/reminders/`; `features/profile/downloads_page.dart`; screenshots in `docs/claude/screens_v16/`, `docs/claude/screens/` |
| Arabic / right-to-left | GREEN | Direction-aware padding and positions almost everywhere (0 left/right-only paddings). Arrows flip by themselves. Maths stays left-to-right inside Arabic, with tests. The Cairo font ships inside the app (works offline). Small: 1 padding not mirrored (`ui/download_issue.dart:43`). Counters and timers "wiggle" because digits are not fixed-width (only 2 places use it). Overflow risk in tight rows with long French words: 1,251 texts vs 115 line limits. | `render/math_text.dart:32,139,306-309`; `pubspec.yaml:64-82` |
| Games: bots | GREEN | Always labelled: robot icon, "bot" label, and "it is a program, not a person". | `features/play/play_page.dart:387-424`; `level_game_view.dart:538` |
| Games: flow and feel | AMBER | "Quick match" is 4 taps and often opens the map first. Right/wrong answers have sound and vibration. Night Battle connect is friendly (5 s then Try again). **The end of a game is quiet**: no win sound or confetti at the end of Night Battle, challenge, Daily 5 or placement. A right answer vibrates only lightly. | `play_page.dart:97-130`; `nb_game_page.dart:186-201,552-613`; `ui/fhemt/haptics.dart:43` |
| First-time experience | AMBER | New flow (switch `p2_onboarding`): Start (guest) → stream → username → first match vs a labelled bot (confetti + win sound, nice) → reminder → channels. **About 13-16 taps to Home.** Weak moments: plain spinners while names load and while the first match loads (up to about 24 s with no message on a bad line); placement is not part of the first run; the placement result is a plain icon and "Back home" without showing the levels; the first plan has no "special" reveal. | `features/onboarding/fhemt_onboarding.dart:51,196-200,316-329`; `features/brain/placement_page.dart:181,200-217` |
| Small premium touches | AMBER | Have: press-shrink (26 places of about 95 tappable ones), haptics with a setting, confetti (lite: 30 pieces), skeletons, custom pull-to-refresh (only on the new Home; elsewhere the stock one). Missing: counting-up numbers for XP and streak, hero animations, end-of-game celebrations. Too heavy: the celebration burst ignores lite; Night Battle's 4-per-second full redraw. | `ui/fhemt/motion.dart:18-21,113`; `ui/confetti.dart:36-52`; `features/home_v2/home_v2_view.dart:246` |

**One motion style (premium AND light):**
- **Pages:** fade plus a small slide (8 % of the screen), 280 ms in and 220 ms out, easeOutCubic in and easeInCubic out.
- **Sheets:** 250 ms. **Dialogs:** 150 ms. **Lists:** the first 4 items appear one after another (45 ms apart), the rest at once.
- **Lite:** fades only. No clip or "grow" animations, no blur.
- Merge the two motion token sets into one.

---

## Top 15 improvements (ranked by impact for students on cheap phones)

★ = BOTH premium AND light. Effort: S = hours, M = 1-3 days, L = a week or more.
All of these need a new app build except number 1, which is server switches only.

| # | Improvement | Effort | Risk | New build? | ★ |
|---|---|---|---|---|---|
| 1 | Add `p2_home_v2` (and `p2_onboarding`, `p2_new_look`, `p2_channels` if wanted) to PRODUCTION_SWITCHES.md, so students get the new Home and the brain plan at launch. | S | Medium (big visible change; staged %, phone check first) | No (server switch) | ★ |
| 2 | Detect "connected but no data": a short check of our own server when a request times out, then show the offline strip and use saved copies at once (no 30 s waits). | S-M | Low | Yes | ★ |
| 3 | One "Get ready for offline" button (Downloads + Me "Download all"): all modules of my stream (V1 + V2 chapters), lesson pictures, brain files, game pools, Daily 5 week. It shows the size first and offers Wi-Fi only. | M | Low | Yes | ★ |
| 4 | Download only the languages the student uses (server files per language, or a smaller "ar+fr" bundle). This cuts lesson data by about half or more. | M-L | Medium (content pipeline + CDN) | Yes + content | |
| 5 | Android Back on Study / Reels / Play goes to Home first. Add a "leave?" question to the Night Battle live game, Daily 5 and the lesson quiz. | S | Low | Yes | ★ |
| 6 | Make the Data saver switch real: Wi-Fi-only downloads, no prefetch on mobile data, brain files weekly. Turn it on by default for lite phones. | M | Low | Yes | |
| 7 | "Has it changed?" checks: keep Home / channels / Daily 5 copies fresh for a few minutes; brain file versions sent in `app_open`; skip the art list offline. | M | Low | Yes (+ small Worker/SQL) | |
| 8 | Lite mode finishing: stop the spotlight timer, shimmers, case blur and celebration burst in lite; fade-only transitions; 40 MB image cache also for manual lite; Night Battle redraws only the timer ring (not the whole page 4 times a second). | S-M | Low | Yes | ★ |
| 9 | Lesson pictures from links saved on the phone (**already written and tested, not committed**). Add a total size limit and cleanup (for example 50 MB, oldest first). | S | Low | Yes | ★ |
| 10 | One motion style for all pages (see above) and merge the two motion token sets. | S-M | Low | Yes | ★ |
| 11 | Replace the remaining spinners with skeletons or a "slow connection, try again" message: onboarding loading and username, placement, challenge setup, brain session, Daily 5 finish. Add the missing error branches (no endless spinner on a database error). | M | Low | Yes | ★ |
| 12 | Celebrations at the end: win sound + lite confetti for Night Battle end, challenge result, Daily 5 done; a real placement result (levels per subject); count-up numbers for XP and streak; a medium vibration for a right answer. | S-M | Low | Yes | ★ |
| 13 | Brain safety: an id on each brain event (no double count), and never delete events that were not uploaded unless the phone is nearly full. Outbox: skip a stuck item after N tries so it does not block the rest. | S-M | Low (needs a server check of the id) | Yes (+ small Worker change) | |
| 14 | Restyle the old-looking screens to the new design: Study list, exams/practice, reminders, Profile > Downloads / Saved. Move the old empty/error views to the new illustrated ones. | M-L | Low | Yes | |
| 15 | Speed details: a lazy list for long lessons; chapter art decoded at screen size; brain files decoded off the main thread; big JSON copies moved from the settings file into the database; batched database writes during download (1 call instead of 50-120); an index for brain events. | M | Low | Yes | ★ |

---

## Phone test for the founder (Villaon V30, build 1.4.1+19)

Write OK or what you saw. Times: use the phone's stopwatch.

**Offline**
1. With internet: open Home, a lesson with pictures, Daily 5, a game world, Reels, and the brain plan. Then airplane mode ON, close the app fully, open it again. Note: which of these still open, and which are empty.
2. Airplane mode OFF but Wi-Fi ON on a router with NO internet (or mobile data ON with 0 balance). Open the app. Does the grey "offline" line appear? How many seconds until Home shows? Open a new lesson: how many seconds of spinner?
3. Airplane mode ON: answer 5 questions and finish a lesson. Airplane mode OFF, wait 1 minute. Did XP and the streak stay the same (not doubled)?

**Speed**
4. Cold start: swipe the app away, then wait 10 s. Start the stopwatch when you tap the icon and stop it when Home is fully shown. Do it 3 times and write the 3 times.
5. Scroll Home from top to bottom fast, then Study. Any stutter? (yes / no, where)
6. Open a long lesson with many pictures and scroll to the end. Any stutter or a white gap?
7. Play one Night Battle (or the demo) and one game level. Do the answers and the timer feel smooth?

**Navigation and feel**
8. Go to the Study tab, press Android Back. Does the app close? (Today: yes.)
9. Open 5 different pages one after the other. Does each slide in the same way? Any white flash?
10. Finish Daily 5 and a game level. Did it feel like a reward (sound, confetti, numbers)?
11. Switch the phone to Arabic, then French. Look for cut-off text, wrong-way arrows, or broken maths.

**Memory (needs the laptop + USB cable)**
12. With the app open on a long lesson, run this on the laptop and send me the "TOTAL PSS" line:
```powershell
C:\Android\Sdk\platform-tools\adb.exe shell dumpsys meminfo com.kampuslink.kampuslink
```
13. Do the same after 10 minutes of normal use (Home, lessons, a game, Reels). If TOTAL PSS goes above about 400 MB, that is a problem on a 2 GB phone.

**Storage**
14. Android Settings > Apps > Fhemt > Storage. Write App size, User data, and Cache, before and after "Download now".

---

Next step: the advisor reviews this. Nothing is changed until the advisor and the founder approve.
