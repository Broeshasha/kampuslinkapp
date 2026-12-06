# store/play: everything for the Google Play page of Fhemt

This folder is permanent. On launch day you copy from here into Play Console. **Nothing here changes Play Console
by itself.** Default listing language: **Arabic (ar)**; translations: French (fr-FR) and English (en-US).

## What is in the folder
| Folder / file | What | Play Console place |
|---|---|---|
| `icon/` | `icon_512.png` comes from the icon job (not made yet, see `icon/README.md`) | Main store listing > App icon |
| `feature_graphic/feature_graphic_{ar,fr,en}.png` | 1024x500, no alpha | Main store listing > Feature graphic (one per language) |
| `screenshots/{ar,fr,en}/01..08_*.png` | 8 per language, 1080x1920, no alpha | Main store listing > Phone screenshots |
| `listing/{ar,fr,en}.txt` | `[title]`, `[short]`, `[full]` texts | Main store listing > App name / Short description / Full description |
| `release_notes/{ar,fr,en}.txt` + `ALL_FOR_PLAY_CONSOLE.txt` | "KampusLink is now Fhemt" + new things in 1.4.1 | Release > Release notes |
| `DATA_SAFETY.md` | what to tick, NEW items marked | App content > Data safety |
| `CONTENT_RATING.md` | IARC answers, target audience, ads, Kampus Store check | App content > Content rating / Target audience / Ads |

## Make the pictures again (any time the app screens change)
```
powershell -ExecutionPolicy Bypass -File tools\store\make_screenshots.ps1
```
About 5 minutes. It runs `test_store/store_screens_test.dart` (the REAL app screens, network faked), writes the 24
screenshots + 3 feature graphics, removes the alpha channel and checks every size (`tools/store/finish_images.py`),
then counts the listing characters (`tools/store/count_listing.py`). When the real icon arrives, put it in
`icon/icon_512.png` and run the same command: the feature graphics pick it up.

## Character counts (Play limits: title 30, short 80, full 4000, release notes 500)
Printed by `python tools/store/count_listing.py`:
```
file                   part   chars / limit
listing/ar.txt        title     22 / 30  OK
listing/ar.txt        short     79 / 80  OK
listing/ar.txt        full    1996 / 4000  OK
listing/fr.txt        title     19 / 30  OK
listing/fr.txt        short     80 / 80  OK
listing/fr.txt        full    2517 / 4000  OK
listing/en.txt        title     18 / 30  OK
listing/en.txt        short     70 / 80  OK
listing/en.txt        full    2270 / 4000  OK
release_notes/ar.txt notes    396 / 500  OK
release_notes/fr.txt notes    476 / 500  OK
release_notes/en.txt notes    457 / 500  OK
```

## Before you upload: fix in the APP first (seen on the pictures)
- The reminders screen still says **"KampusLink"** in the battery tip (`remindersBatteryTip` in
  `lib/l10n/app_{ar,fr,en}.arb`), and so do about 10 other app texts (`appTitle`, `updateAvailable`, `shareApp`,
  `shareMessage`, `bacConsent`, `howTitle`, ...). When the rename job fixes them, run the script again: picture 8
  then shows "Fhemt".

## Click by click on launch day (the founder)
Play Console > choose the app (package `com.kampuslink.kampuslink`, unchanged).

### A. Main store listing (Arabic = default)
1. **Grow users > Store presence > Main store listing.**
2. Top right "Manage translations" > **Change default language** > **Arabic – ar** (if it is not already).
   Play asks what to do with the old default text: keep it as a translation, we overwrite it below.
3. **App name**: copy `[title]` of `listing/ar.txt` → `فهمت: بكالوريا الجزائر`.
4. **Short description**: `[short]` of `listing/ar.txt`.
5. **Full description**: `[full]` of `listing/ar.txt` (everything under `[full]`).
6. **Graphics**:
   - App icon: `icon/icon_512.png` (when the icon job is done).
   - Feature graphic: `feature_graphic/feature_graphic_ar.png`.
   - Phone screenshots: delete the old KampusLink ones, then upload `screenshots/ar/01_…` to `08_…` **in this order**.
   - Tablet screenshots: optional, leave empty (or reuse the same files: Play accepts them).
7. **Save**.

### B. Translations (French, English)
1. Same page > **Manage translations > Add your own translation text** > tick **French – fr-FR** and **English
   (United States) – en-US** > Add.
2. Pick **French** in the language menu at the top of the listing: paste `listing/fr.txt` (title, short, full).
   Under Graphics, open "Localised graphics" (if Play shows it) and upload `feature_graphic_fr.png` and
   `screenshots/fr/01..08`. Save.
3. Same for **English** with `listing/en.txt`, `feature_graphic_en.png`, `screenshots/en/01..08`. Save.
   (If you skip the localised graphics, French and English users see the Arabic pictures.)

### C. Release notes (when you create the 1.4.1 production release)
1. **Test and release > Production > Create new release**, add the bundle the lead built.
2. **Release notes**: paste the whole `release_notes/ALL_FOR_PLAY_CONSOLE.txt` (it already has the `<ar>`, `<fr>`,
   `<en>` tags Play needs). Each language is under 500 characters.

### D. Data safety
**Policy and programs > App content > Data safety > Manage** → follow `DATA_SAFETY.md` line by line. Save, then
**Submit** (it goes into review with the release).

### E. Content rating
**App content > Content rating > Start new questionnaire** → answers in `CONTENT_RATING.md` section 1. Submit, then
**Apply rating**.

### F. Target audience and ads
**App content > Target audience and content**: ages **13-15, 16-17, 18+** only (never under 13), "appeals to
children" = **No** (`CONTENT_RATING.md` section 2). **App content > Ads**: **No ads**.

### G. Send for review
**Publishing overview > Send changes for review.** The new name, pictures, forms and release go together.

## Honesty check of the 8 captions (checked against the code, 6 Dec 2026)
| # | Asked caption (en) | True as written? | Caption used |
|---|---|---|---|
| 1 | Every night at 20:30, all of Algeria plays together | **No**: no game on **Friday** (`tools/nb/build_nb.py`: "Friday: no Night Battle"), **21:45 in Ramadan**, and games are per **stream** (not one game for all of Algeria). | "Live at 20:30, Saturday to Thursday, with students across Algeria" (Ramadan 21:45 not in the caption; it is in the description) |
| 2 | Learn by playing: levels for every subject | **Not sure**: worlds exist only where the CDN has a game pool for the chapter; the app has a "games coming soon" state for subjects without one. | "Learn by playing: levels chapter by chapter" |
| 3 | 5 bac questions a day. Build your habit | Nearly: the app says "5 **bac-level** questions" (from the Daily 5 picker, not only past-paper questions). TM stream has no Daily 5 yet. | "5 bac-level questions a day. Build your habit" |
| 4 | Lessons made for your stream | Yes for SE and M (TM partly; GE/LP/LE not yet, shown as "soon"). | same |
| 5 | Revise in 2 minutes, anywhere | Yes (cards + Reels work offline once loaded). | same |
| 6 | Real bac papers with solutions | **No**: the "Mock exams" are **mock** papers built by the content team, mostly from **real past-bac exercises** (some are "bac-style" exercises written by the team), with step-by-step solutions and marking. Not whole real bac papers. Also the app does not show the "Real bac exercise: bac 2025" label that the content files have. | "Mock bac exams with step-by-step solutions" |
| 7 | Study without internet | True after a download (lessons must be downloaded once). | "Download once, study without internet" |
| 8 | Reminders at your time, never during class or prayer | **No**: the quiet rule (`lib/data/reminders/quiet_rule.dart`, same as the server) avoids **night** (22:00-07:00), **school hours** and **Maghrib ±30 min** only. Not Fajr, Dhuhr, Asr or Isha. | "Reminders at your time. Never at night, in class or at Maghrib" |

Screenshot data: the student on the pictures has SAMPLE scores, streak and progress. The Night Battle board shows
only "You" and names marked **Demo / Démo / تجريبي**, and no player count. The bot is labelled by the app itself.
Lesson titles, the physics lesson and the mock exam exercise (bac 2025) are real Fhemt content.
