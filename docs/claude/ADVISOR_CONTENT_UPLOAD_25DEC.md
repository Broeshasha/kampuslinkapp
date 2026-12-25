# Content upload: report for the advisor (25 Dec 2026)

> **Update, 25 Dec evening.** Already answered: question 1 (ask the technology option once: SQL 213) and question 3 (CDN first, then 5 / 25 / 100 %: SQL 217).
> The founder said yes to the shuffle: answers are re-ordered in the files and in the app (SQL 219). V2 for students starts with build 22,
> because builds 18 to 21 cannot read V2 from the CDN. Still open: questions 2, 4, 5 and 6. GE 3021-3024: SQL 215, hidden.

**Nothing was uploaded.** Real importer (`tools/import_v2.py`), dry run on all 19 finished modules today: **0 errors, "nothing was written"**.
Live state below comes from our own import records. SQL 212 (read only) confirms it on production; it has not run yet.

## 1. Short answer
- **4 modules are finished and were never uploaded: TM technology** (3016 civil, 3017 electrical, 3018 mechanical, 3019 process): 41 chapters.
- **15 modules are already in the database as V2, but only the founder's test account sees them** (rollout 0 %). The files did not change since
  that import, so nothing has to be uploaded again. "Live for students" = raising the rollout percent.
- The fix zips are not new content: PHY, CHEM and SVT v2 are 100 % in the module folders. MATH v2 (14 Nov): 208 of 218 files identical, 9 replaced by
  the later fix of 15 Nov, 1 unused picture removed.
- `C:\kampuslink-content-ge` was not opened.

## 2. Modules

| Module | Subject | Chapters | Questions V2 | Dry run errors / warnings | Students today (V1) | V2 |
|---|---|---|---|---|---|---|
| 3001 | SVT, SE | 10 | 525 | 0 / 0 | live | testers |
| 3002 | Physics, SE | 5 | 163 | 0 / 0 | live | testers |
| 3003 | Chemistry, SE | 3 | 102 | 0 / 1 | live | testers |
| 3004 | Maths, SE | 10 | 353 | 0 / 1 | live | testers |
| 3005 | History-geography | 10 | 864 | 0 / 3 | live | testers |
| 3006 | Philosophy, SE + M | 9 | 642 | 0 / 0 | live | testers |
| 3007 | English | 9 | 691 | 0 / 0 | live | testers |
| 3008 | Arabic | 12 | 920 | 0 / 1 | live, to confirm (212) | testers |
| 3009 | French | 8 | 513 | 0 / 0 | **not live** (V1 import stopped in December) | testers |
| 3011 | SVT, M | 6 | 339 | 0 / 0 | live | testers |
| 3012 | Physics, M + TM | 4 | 190 | 0 / 0 | live, older than the 3 Dec fixes | testers, with the fixes |
| 3013 | Chemistry, M + TM | 4 | 170 | 0 / 1 | live, older than the 3 Dec fixes | testers, with the fixes |
| 3014 | Maths, M | 12 | 674 | 0 / 0 | live | testers |
| 3015 | Maths, TM | 12 | 751 | 0 / 0 | **nothing** | testers |
| 3020 | Philosophy, TM + GE | 7 | 499 | 0 / 0 | **nothing** | testers |
| **3016** | **Technology civil, TM** | 9 | 466 | 0 / 5 | **nothing** | **not uploaded** |
| **3017** | **Technology electrical, TM** | 12 | 552 | 0 / 1 | **nothing** | **not uploaded** |
| **3018** | **Technology mechanical, TM** | 10 | 520 | 0 / 180 | **nothing** | **not uploaded** |
| **3019** | **Technology process, TM** | 10 | 521 | 0 / 3 | **nothing** | **not uploaded** |

Warnings do not stop an import. 3018: drawings over 60 KB; its heaviest chapter is 1.4 MB compressed (4 MB raw), slow on mobile data. The others:
a few cards without a lesson block (they go to episode 1) and a few explanations over 140 characters.
Checks of the builders: technology 41 chapters 12/12 gates and 4 exam sets 7/7 (23 Dec).

Not built, so not in this list: Islamic sciences (needs a teacher), GE maths / economics (other factory).

## 3. Open items from the builders

| Item | Result |
|---|---|
| Delete 10 unused CHEM svg | **Done.** 0 unused pictures left in SE and M chemistry, V1 and V2 |
| Physics index 2014-S2-E5-Q2 (wording + fig 5) | **Not done** in the index (the text is a summary and figure 5 is not listed). The question is in no lesson, so students see nothing wrong |
| Physics index 2013 "4X" | **Not done** in the index (4X stands for the nucleus X). Practice question 3 shows the real wording. Small: question 4 in lesson 1.6 writes 2H and 3H without the lower number 1 |
| Physics index 2010-S1-E3-Q1 full text | **Not done** in the index, **right in the lesson** (compared with the paper) |
| New MATH importer dry run | **Done today**: 3004 and 3014, 0 errors |
| MATH notes sec_5_8_003, sec_8_1_003, sec_9_3_005 deleted, sec_5_1_027 added | **Done** in SE maths. M maths (3014) still has notes with the three deleted ids; 5_8_003 is the same kind of note (a grammar slip in the paper). Delete there too? |
| CHEM sec_3_2_b4f and sec_3_3_b4f added | **Done**, SE and M |
| Reworded CHEM drills: based_on kept, no bac badge | **Done.** 133 drills in V2, none has a bac source. The app gives the badge only to a real bac source |
| 2018 physics graphs small on a phone | **Lessons done** (10 dp text at 328 dp). **One left:** the graph in the SE physics mock exam (8.6 dp) |
| App shuffles quiz options | **Only partly.** Yes: lesson quiz, Home cards, sets, games, Daily 5 (shuffled in the file). **No: Brain session, placement test, Challenge a friend, video question.** There the right answer is first in 77 % of SE chemistry and 74 % of SE maths questions. App fix, small, for +22 |

## 4. Proposed upload, after your OK
1. **Technology (new):** SQL that creates modules 3016-3019 for TM (same way as SQL 143), then the import one module at a time, insert only, visible to the
   test account only, checked in the app after each one. I write this SQL after your answers below.
2. **Rollout of the 15 V2 modules** by percent, in steps (5, 25, 100), after the founder's look on the phone. V2 needs app 1.4.1+18 or newer; 1.4.0 keeps V1.
   This also brings French, TM maths and TM / GE philosophy to students for the first time.
3. **Before 100 %:** V2 lessons are read from Supabase, not from Cloudflare. A chapter is 0.1 to 1 MB compressed. That is fine for testers but breaks our
   "keep Supabase light" rule for everyone. I propose to publish V2 to the CDN first.

## 5. Questions
1. **Technology options:** a TM student follows ONE of the four options, and the app does not ask which one. Show all four subjects, or ask the student once (small app change)?
2. OK to import 3016-3019 for the test account first?
3. V2 rollout: CDN first, then percent. OK?
4. 3018 is heavy: import as it is, or make the big drawings lighter first (my advice)?
5. M maths: delete the three notes too?
6. The builder left 9 content decisions for technology (`tm/TECH_FINAL_REPORT.md`: traced drawings, missing pages, official key slips, one pupil's first name
   printed in a 2022 paper...). Do they block the import? My view: no for the test account. Before students, replace that first name.
