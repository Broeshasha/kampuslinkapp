# Report for the lead engineer: 20 Dec evening -> 21 Dec 02:00 (Algiers)

Branch `feat/phase2-design`, pushed (last commit in this report: see `git log`). Earlier report:
REPORT_FOR_LEAD_20DEC_EVENING.md. Short version: **the test build 1.4.1+19 is ready (not uploaded yet).
Notifications V2 is ON in production. The privacy page is live.** Nothing else was switched.

## 1. What changed in production (in order)

| When (Algiers) | What | Who | Checked |
|---|---|---|---|
| 20 Dec evening | kampus-site PR #3 (privacy, advisor fix) merged `1b68524` -> site live | founder yes, me | live page has "Learning activity" + "20 December 2026", no "XP shop" |
| 21 Dec ~01:25 | SQL **157** NOTIF V2 ON: `notif_v2.mode = on`, `nb_server_reminder.enabled = false` | founder | result: mode on, nb_server_reminder_off true, ready true |
| 21 Dec ~01:25 | SQL **158** TEST (rolls back on purpose) | founder | "NOTIF V2 ON TEST: ALL 5 PASSED" |
| 21 Dec ~01:50 | SQL **183** read-only check (new, counts only) | founder | `mode now: on`, `nb_server_reminder: false`, **0 rows today** = expected (see 3) |

No other SQL, no Worker deploy, no CDN upload, no Play Console change in this window.
kl-push is still version `b7a9b5bd` (deployed by the founder 20 Dec). Brain switches unchanged
(mode testers, home_ranker off, notif_planner rules_v1, stage-4 models shadow, BRAIN_NIGHTLY_LIVE not set).
Videos: CDN `v2/video/config.json = {"videos":"off"}`, no catalog (all 404).

## 2. Test build 1.4.1+19

- File: `build/releases/kampuslink-1.4.1+19.aab`, 87.6 MB (91,808,487 bytes), built 20 Dec 23:28
  (Gradle 9,388 s, about 2 h 36 min on the 8 GB laptop).
- Signed with the upload key: SHA1 `AF:0A:47:BC:E8:BD:2A:85:80:69:FD:A0:BC:3C:1D:86:ED:85:59:86` (same as 17 and 18).
- Command:
  `flutter build appbundle --release --dart-define=FHEMT_CONTENT_V2_RELEASE=true --dart-define=KL_BRAIN_URL=https://brain.kampus-link.com`
  NO `FHEMT_VIDEO_PATH` (videos off). Version `1.4.1+19` (commit `0474d2c`).
- Contains: brain V1 (testers only, server switch), Content V2 (testers only, percent 0), new nav
  Home / Study / Reels / Play, XP Shop removed (`/shop` -> `/home`, wallet kept), video code present but off.
- Full suite before the build: 1432 pass, 1 skip, 1 old local-only fail (onboarding sign-in Back), FULL_SUITE_20DEC.log.
- **Not uploaded yet.** Morning steps for Internal testing are at the top of FOUNDER_PHONE_TEST.md (7 steps).
  Then the 20 phone checks in the same file.

## 3. Notifications V2: state and what to expect

- Mode `on` is read by kl-push every 5 minutes. With `on`, kl-push calls v2Tick and **does not call push_batch**
  (worker.js: `if (conf.mode === 'on') { await v2; return; }`).
- The old SQL 129 Night Battle server push is off (`nb_server_reminder.enabled = false`). The phone's own NB
  alarm (Remind me) is not affected.
- The day plan is made at the first run from **06:30** (v2.js: `minute < 390` -> 'not yet'), then every hour at :30
  for changes. So 183 at 01:50 showing 0 rows is correct, not a fault.
- Old 1.4.0 phones (notif_v null) get only the study "comeback" push, now sent by V2.
- **Live logs could not be read from the laptop:** `wrangler tail kl-push` failed twice (ETIMEDOUT to
  188.114.97.7:443; api.cloudflare.com works, the tail socket host does not). So I have no run-by-run log yet.
  Replacement: `backend/sql/183_CHECK_NOTIF_V2_TODAY.sql` (read-only, counts per kind/status for today + mode
  line; tested on a throw-away Postgres). Founder runs it after 07:00 and around 20:00. Or Cloudflare dashboard >
  Workers > kl-push > Logs: each run should show a `kl-push v2 {...}` line and never the plain `kl-push {...}` line.
- What "good" looks like after 07:00: rows `study planned` with minutes later in the day; later `sent` rows with
  `last_sent_at`; `failed` small; `held` only if the outbox paused a kind.
- Emergency OFF (one line, ADVISOR_20DEC_EVENING.md): sets mode off AND turns `nb_server_reminder` back on.
  mode off alone would NOT bring back the 129 NB push.
- Not done yet (needs the founder's go, PRODUCTION_SWITCHES.md step 7): notif_planner shadow -> brain_v1.

## 4. Privacy page (kampus-site)

PR https://github.com/Broeshasha/kampus-site/pull/3 merged `1b68524`, live. Advisor fixes in it: detailed records
use an anonymous ID; the progress summary (brain backup) is saved with the account so it can be restored on a new
phone and is deleted with the account (brain tables cascade on profiles: 160, 169, 171); "your avatar"; the
reminders sentence as written by the advisor; date 20 December 2026. This was the gate before any Play production
rollout. **Flag:** terms.html still mentions the XP shop (not changed; needs a small PR + founder yes).

## 5. Offline: can the app work without internet?

**Answer: mostly yes, after one online start. Not 100 %.** The app is built "offline first": a local database
(Drift) and saved copies, with a grey strip "You're offline - showing what's saved on your phone" on every screen,
and things done offline are sent later (no loss, no double count). It was designed and unit-tested; the full phone
check (OFFLINE_TEST.md, rows A-D) has **never been reported back** by the founder, so it is not yet proven on a phone.

Works offline (after it was opened once with internet):
- Opening the app, Home (last saved copy; kl-home answer cached), Me tab, settings, streak.
- Lessons already opened, V1 and **Content V2** ("V2 module opens offline after one online visit"; older copy kept).
- Chapter pictures: saved on the phone (ArtCache, support folder `art/`, max 60 KB each; all 510 V2 WebP are
  <= 60 KB), refreshed after 7 days.
- Flash cards / review, game worlds already played, Daily 5 if opened that day online, Reels swipe cards.
- **Brain**: plan, picker, FSRS and skill state run on the phone from the local database; brain CDN files are saved
  once a day (old copy used offline); learning events wait on the phone and upload in batches of 500 later;
  brain backup retries later.
- Answers, XP, stars, reactions, reports, channel join/leave: shown at once, sent later.
- Reminders scheduled on the phone (study + Night Battle alarm) fire without internet.

Needs internet (shows a clear message + Try again, no endless spinner by design):
- First install / sign-in (Google), account delete.
- Night Battle, live duels, challenge a friend (send or open a link).
- Daily 5 on a new day never opened online; downloading a module never downloaded; channels never opened.
- Server pushes (V2) obviously need the phone online to arrive.
- Videos (off anyway).

Gaps I see (not fixed, small):
1. Lesson pictures given as an internet link (`figure_block.dart`, `Image.network`) are only kept in memory, not on
   disk: after the app is closed they do not show offline (they just disappear, no error). Embedded pictures
   (SVG / base64) are fine. I did not finish counting how many lessons use links (the search over the content repo
   was too slow on the laptop); worth one script in the content repo.
2. OFFLINE_TEST.md predates the new nav / brain / Content V2. FOUNDER_PHONE_TEST.md check 18 covers the basic case
   only. Recommend the founder also runs OFFLINE_TEST rows B and C on build 19.

## 6. Open items / risks

- Build 19 upload + 20 phone checks (founder, morning). Nothing goes to Play production before that and the
  advisor's go (PRODUCTION_SWITCHES.md, 8 steps in order, each with SQL, expected result, back-off line).
- Notif V2 first real day: check 183 at 07:00 and 20:00; if `failed` is high or wrong pushes arrive, emergency OFF.
- `wrangler tail` blocked from the laptop network (possibly the ISP or 360 Total Security). Dashboard logs should work (not checked by me).
- terms.html XP shop line. PR #2 (.env) waits for build settings. main has 2 old red date tests until the branch is
  merged after the phone test. home_daily5 goldens after the phone check.
- Old local-only test fail (onboarding sign-in Back), known since earlier.

## 7. Next (in order)

1. Founder: upload 19 to Internal testing, run FOUNDER_PHONE_TEST.md (+ OFFLINE_TEST B, C).
2. Founder: 183 after 07:00 -> me: read counts, report planned / sent / failed.
3. Fix whatever the phone test finds; then advisor + founder go for PRODUCTION_SWITCHES step 2 (staged rollout).
4. Small: terms.html PR; offline picture-link count + disk cache if needed.
