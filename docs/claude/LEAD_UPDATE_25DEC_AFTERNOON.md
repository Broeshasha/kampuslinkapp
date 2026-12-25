# Update for the lead engineer, 25 Dec 2026 (14:45)

**In short:** build +22 is now Study Buddy + private notes only. Its code is written and all online tests pass, but it waits for your review of
SQL 210/211. All 19 finished content modules pass the real importer's dry run; nothing was uploaded. The Brain's nightly job works, but it has not
learned anything from the students as a group yet. The hotfix 1.4.1+21 is built; as far as I know it is not uploaded to Google Play yet.

This replaces the update of 25 Dec, 01:15. "Not proven" means nobody has seen it work yet.

## 1. What I need from you (in this order)
| # | Please review | File | Why |
|---|---|---|---|
| 1 | SQL 212, **read only** | `ADVISOR_CHECK_212.md` | Gives the production numbers missing from the content and Brain reports |
| 2 | SQL 210 / 211 | `ADVISOR_SOCIAL_4_PRIVATE_NOTES_210_211.md` | Needed for +22 |
| 3 | Content upload report, 6 questions | `ADVISOR_CONTENT_UPLOAD_25DEC.md` | Nothing is uploaded before your OK |
| 4 | Short legal text (FR + AR + EN) | `LEGAL_PR8_FULL_TEXT.md` | Must be live before +22 opens |
| 5 | Brain health check, 1 page | `BRAIN_HEALTH_25DEC.md` | Brain notification times: now or wait? |
| 6 | Switch-on file | `SOCIAL_SWITCH_ON.sql` | Only for opening day, not to run now |

SQL 206 / 207 (Study Desk, `ADVISOR_SOCIAL_3_DESK_206_207.md`) is not needed for +22 and can wait.

## 2. Live on production since the last update
| What | Result |
|---|---|
| SQL 200 to 203 (Buddy, alerts) | Ran, ALL 20 and ALL 14 PASSED |
| SQL 204, 205, 208, 209 (notes, reports) | Ran, ALL 34 and ALL 6 PASSED |
| kl-push with social alerts | Deployed 25 Dec, about 02:00 |
| App PR 14 (daily drafts) and site PR 9 (Bing, Yandex) | Merged 25 Dec with the founder's OK |

kl-push, for an exact rollback only:
- Live: `22fa6efc-eeb7-41c4-b793-326a57dc0c23`
- Before: `d9b62ef2-48e7-427b-bced-5886de8f2080`

All social switches are OFF, so students see nothing new. The photo server (kl-media) is **not** deployed.

## 3. Hotfix 1.4.1+21
- Built 24 Dec 22:52, commit 88bb98e, `build/releases/kampuslink-1.4.1+21.aab`. Nothing changed since.
- It fixes the 2 crashes and 10 other stability points, and adds the reminder and Telegram sheets.
- Next: Internal testing, the 5-minute phone test, production at 20 %, then 100 % after one quiet day (`RELEASE_1.4.1_21.md`).
- **Not proven:** the fix of crash 2 (the "install from Google Play" screen) was never seen on a real phone. We follow it in Crashlytics.
- 9 new Arabic texts need a native reader before production (`ARABIC_1.4.1_21.md`).

## 4. Social, build +22
Founder's decision, 25 Dec 09:00:

| ON in +22 | Parked: built, switch OFF |
|---|---|
| Study Buddy, for everyone | Public notes and their feed |
| Private notes "Ma bibliothèque": subject folders, camera or gallery, 1 to 10 pages | Following, reactions, reports on notes, Study Desk |

- **Code:** [draft PR 15](https://github.com/Broeshasha/kampuslinkapp/pull/15), commit 6086107. Online run: 1,595 passed, 3 skipped, 0 failed, no analyzer issues, Cloudflare build green.
- **SQL 210:** the server now refuses public notes too, not only the app. New switch `social_notes_public`, OFF. No DROP, no row deleted. Local test 211: ALL 12 PASSED.
  The local database is a look-alike of production, not a copy.
- **After 210, never run 205 or 209 again on production.** They test public notes and would fail.
- **Reports:** a report from an account younger than 3 days is stored but does not count toward "3 reports = hidden". Guests can't report.
- **App size:** the two photo-check packages (about 29 MB) are out of the app. The check now runs on our server.
- **Legal:** [site PR 8](https://github.com/Broeshasha/kampus-site/pull/8) covers only Buddy + private notes. I found no text about the parked parts in the 3 languages. The full text waits in
  [site PR 10](https://github.com/Broeshasha/kampus-site/pull/10). PR 8 has a red Cloudflare build; I must find out why before the merge.
- **Usernames:** the repo has no unique rule, so two students choosing the same name in the same second could both get it. SQL 212 counts the clashes. Nothing was changed.
- **Not proven:** a real Android build, the camera, a real photo upload, real Buddy alerts on a phone, the Arabic texts.

**Order to open +22**
1. Your OK, then the founder runs 210 and 211.
2. I deploy kl-media and add media.kampus-link.com. The founder types one secret. Notes do not work without this.
3. The founder says "build", then the phone test.
4. The founder's written OK for deleting the photo files of deleted notes (`social_file_delete`). The legal page promises it.
5. Legal pages live, Data safety filled in on Google Play, build 22 live, then the switch-on SQL.

## 5. Content
| Group | Modules | State |
|---|---|---|
| Technology for TM (civil, electrical, mechanical, process) | 3016 to 3019, 41 chapters | Finished, **never uploaded** |
| New version (V2) of the other subjects | 15 modules | In the database, only the test account sees them (rollout 0 %) |

- Real importer, dry run on all 19 modules: **0 errors**. Most warnings (180) are heavy drawings in 3018.
- French, TM maths and TM / GE philosophy exist **only** in V2, so students of those streams do not have them today.
- Technology needs a new SQL file first (like 143). I write it after your answers.
- The app does not ask a TM student which of the 4 technology options they follow.
- Before V2 opens to everyone, I propose to serve it from the CDN. Today it is read from Supabase, 0.1 to 1.4 MB per chapter.
- The 8 open builder items are answered one by one in the report. Still open: 3 wording notes in the physics index, one small 2018 graph, and the option shuffle below.

## 6. Problem found: answers are not shuffled everywhere
- The lesson quiz, Home cards, games and Daily 5 shuffle the options. **The Brain session, the placement test, Challenge a friend and the video question do not.**
- In the files, the right answer is first in 77 % of SE chemistry and 74 % of SE maths questions.
- So a student who always taps the first option looks strong, and the Brain gets wrong data.
- The fix is small. I propose it for +22 and wait for the founder's yes.

## 7. Brain
| Night | Students | Answers so far | Active | Length |
|---|---|---|---|---|
| 22 Dec | 52 | 555 | 32 | 59 s |
| 23 Dec | 80 | 1,633 | 69 | 63 s |
| 24 Dec | 94 | 2,242 | 85 | 66 s |
| 25 Dec | 115 | 2,704 | 98 | 63 s |

- 4 live nights of 4 succeeded. The 4 learning models are in shadow, and none has enough data yet. The first needs 30 first answers on the same question.
- **It starts about 6 h 30 late** (between 09:41 and 09:55 instead of 03:10), because GitHub delays it. Notifications are planned at 06:30, so they use the hints of the day before.
  Proposal: a Cloudflare timer starts it.
- **Home order:** we can't prove it helps, because the app does not count Home taps. Proposal: one small counter in +22.
- **Brain notification times:** my advice is to wait until about 2 January.

## 8. Marketing and Eagle Eye
- The daily drafts work. Today the LinkedIn draft (09:00) and the 13:00 video draft (12:30) were sent. It never posts by itself.
- The Eagle Eye nightly job succeeded on 24 and 25 Dec. The Eagle Eye web page (PR 10) is not deployed.

## 9. Open pull requests
Nothing goes to main before +21 is in production, unless the founder says yes to one.

| PR | What | State |
|---|---|---|
| App 15 | Social +22 | Draft, tests green |
| App 10 | Eagle Eye web page | Waits |
| App 9 | Eagle Eye name in marketing texts | Waits, had a conflict |
| App 7 | Marketing agent fixes from your review | Waits |
| App 6, site 7 | Search engines | Wait for the Arabic check |
| App 2 | Website never ships a .env file | Waits |
| Site 10 | Full social legal text | Draft, for later |
| Site 8 | Legal text for +22 | Draft, **needs your review** |
| Site 6 | Weekly pack of 21 Dec | Waits |
| Site 5 | Privacy text for daily feature counts | Draft, waits for your OK |

## 10. Decisions
**You and the founder**
1. A photo the student wants to make public is flagged for nudity: keep it private (as built), or refuse and delete it? Not needed for +22.
2. Should private photos be checked for nudity at all? It is built and OFF. If ON, it only records the result: nothing is deleted and nobody is told.
   *It needs one sentence in the privacy page first.*
3. A Study Desk photo that waited more than 12 hours for its check: what should happen? Not needed for +22.
4. Technology: show all 4 options, or ask the student once? *My advice: ask once.*
5. V2 content: CDN first, then 5, 25 and 100 %? *My advice: yes.*

**Founder only**
1. Upload +21 to Internal testing and do the phone test. **This comes first.**
2. Yes or no: fix the shuffle in +22?
3. Written OK for `social_file_delete`.
4. Find a native Arabic reader (+21 texts first, then social and legal).
5. Tell me the day the Claude Max plan ends, so I can plan the handover.
