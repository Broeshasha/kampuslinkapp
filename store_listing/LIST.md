# Google Play listing pictures: "Fhemt – Bac 2027" (made 21 Dec 2026 from the build 1.4.1+20 screens)

Plain versions (no caption yet: the advisor sends the caption texts). All pictures are checked by
`tools/store/finish_listing.py`: right size, PNG, no alpha (the icon keeps its alpha: 32-bit, as Play asks).

| File (same name in ar/, fr/, en/) | Screen | Size |
|---|---|---|
| `01_home_plan.png` | New Home with today's plan card (physics, 20 min) | 1080x1920 |
| `02_lesson_v2_picture.png` | Content V2 chemistry page with the chapter 1 picture (*) | 1080x1920 |
| `03_question_explanation.png` | Real chemistry question answered wrong: red / green + the explanation ("'Catalyst' is the common mistake") | 1080x1920 |
| `04_placement_result.png` | Placement result: a level in words per subject (Maths / Physics / Natural sciences), no score | 1080x1920 |
| `05_night_battle.png` | Night Battle board: "You" + players named Bot 1..Bot 9 (ar «روبوت») | 1080x1920 |
| `06_daily5_done.png` | Daily 5 done: flame 7 days, +50 XP, confetti | 1080x1920 |
| `07_offline_ready.png` | "Get ready for offline" sheet: Ready for offline ✓ (date) | 1080x1920 |
| `08_skill_map.png` | Skill map: real chemistry skills in 4 calm colours, no numbers | 1080x1920 |
| `feature_graphic_ar/fr/en.png` | Fhemt mark + "Fhemt / فهمت" + one line ("Bac 2027: learn, play, understand") | 1024x500 |
| `icon_512.png` | The current Fhemt icon (copy of store/play/icon/icon_512.png) | 512x512 RGBA |

(*) Content V2 lessons have no pictures inside the lesson text; the pictures are the chapter pictures on the
subject page, so picture 02 shows that page.

## Honesty check (minors)
- No real names: the only student is the demo pseudonym `swift_comet42` (picture 07 background). No school, no wilaya.
- No "#1", no "best" in our captions (none yet), no ratings, no player counts.
- Status bar: 10:00, Wi-Fi, signal, full battery, no notification icons.
- SAMPLE values of the demo student: streak 6/7 days, XP, placement words, skill colours, Night Battle points.
- Questions, skill names and chapter pictures are the real published content.
- Lessons are Arabic + English content: the French pictures show Arabic lesson text (that is how the app looks).

## Please look at (your call)
1. Picture 05 (Night Battle) shows the game's own rank line "You're #6" and a "Top 10" list; in Arabic the
   app's label «أفضل 10» literally means "best 10". These are the real in-game words, not a claim about the app.
   If you prefer, I swap picture 05 for the question screen of Night Battle (no ranks).
2. Picture 01 shows a red "4" on the bell (unread channel posts in the app, not a phone notification).

## Make them again
```
flutter test test_store/listing_shots_test.dart --update-goldens
python tools/store/finish_listing.py
```
About 15 minutes. The pictures are not kept in git (big files).
