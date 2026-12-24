# Update for the lead engineer, 24 Dec 2026 (20:45)

**In short:** the +21 crash hotfix is finished and pushed. It waits only for the founder's word "build". The social features are
coded much further than planned: Buddy, Notes, Following and Desk exist on one branch, with every switch OFF. They are not
finished: the last edits are not committed, the SQL is not ready to review yet, and nothing of it is live.

## 1. Live on production today
| What | Result |
|---|---|
| SQL 196 (check, first called 193) | Ran. On +20: 196 phones blocked, 112 allowed. The missing reminders come from the permission |
| SQL 194 + 195 | Ran, ALL 4 PASSED. Default reminder time is 18:30 |
| SQL 197 + 198 | Ran, `ready = true`, **ALL 10 PASSED**. Counters for the reminder and Telegram sheets |
| kl-push | **Not deployed yet.** Live is still `b7a9b5bd-57ad-419e-8b0a-196d062cdb45` (20 Dec) |

The app does not use SQL 197 until +21 is out.

## 2. Hotfix 1.4.1+21: ready to build
- Branch `hotfix/1.4.1-21`, pushed at 8b37eff, secret scan clean.
- It holds the crash fixes, addition A (reminder sheet after a win, Home card "Active les rappels") and addition B (Telegram sheet).
- Full suite: 1,513 passed, 1 failed (the known old onboarding test), 1 skipped.
- **Not tested:** the "install from Google Play" screen (crash 2) and everything on a real phone. Both need the build.
- The founder said "not yet" to the build.

## 3. Social features
Branch `feat/social-phase1` (folder `C:\kampuslink-social`). **It exists only on the founder's laptop**, not on GitHub yet.
Its session stopped at about 20:20 when the app restarted. I restarted it at 20:40 with the list in section 4.

| Part | Code | Tests so far | Live |
|---|---|---|---|
| Phase 1, Study Buddy + block + social pushes | App, SQL 200 to 203, kl-push | SQL files hold 20 + 14 checks | No |
| Phase 2, Notes, Following, reactions, reports | App, SQL 204 + 205, new Worker `kl-media` | 24 checks | No |
| Phase 3, Study Desk | App, SQL 206 + 207. The 24 h delete is written, OFF | 14 checks | No |
| Report a student | SQL 208 + 209, **not committed yet** | 6 checks | No |
| Phase 4, legal texts | Draft: kampus-site PR 8, not merged | - | No |

- The session reported the Worker tests as passing (109 and 10). I did not run them again myself.
- Its last full app run had 2 failures: one missing analytics name (its own, small) and the old onboarding test.
- The SQL checks must be run again on the final text: the local test database did not start after the restart.
- Screen pictures in Arabic and French: `docs/claude/screens_social`.

**What the code does today, from your answers**
- Photos go to a new private bucket through `kl-media`. There is no public link. A private note is shown to its owner only,
  not even to the admin.
- The checks for faces and nudity run on the phone, and the photo's hidden data (place, date) is removed.
- The microphone and storage permissions are removed. **The camera permission is new.** It will be in the app, and so on the Play
  page, even while the switches are OFF.
- Expected use: about 13 Worker requests per active student per day. 1,000 active students = 13 % of the free plan. This is an
  estimate, not a measurement.

## 4. What is left for social
1. Commit the last edits, merge the final hotfix into the branch, fix the analytics name.
2. Run all SQL checks and the full suite again.
3. Write the advisor file for SQL 200 to 209. **First STOP: your review.**
4. Rewrite `HANDOVER_SOCIAL.md`. It still describes the plan only ("nothing is built"), so do not rely on it today.
5. Secret scan, push, open the PR (not merged).

## 5. Waits for the founder
1. Deploy kl-push from the hotfix folder.
2. Say "build" for +21. Pause 360 Total Security first.
3. Check that the Telegram link opens a channel where only the admin can post, not a group.
4. Find a person for the Arabic and French texts (hotfix now, social later: many new texts).
5. Send screenshots: Crashlytics issues, Android vitals, and the share of Android 7 phones.
6. Later, for social, after the SQL: create the private bucket `kl-social-private`, deploy `kl-media`, type its Supabase key as a
   secret, and add the address `media.kampus-link.com`. The exact clicks are written in `kl-media/README.md`.
7. Written OK for two deletions: photo files of deleted notes and accounts, and the 24 h Desk delete.

## 6. Questions for you
1. **First opening of photos.** Built as decided (answers 16 and 17): public notes and desks are visible to everyone, live at once,
   with no human check first. New accounts (under 3 days) and guests cannot post publicly, and 3 reports hide an item. The phone
   checks can still miss small faces, names and school names, and the students are minors. Do we open to everyone at once, or to a
   few chosen accounts first? *My advice: chosen accounts first. The switches already accept a list of accounts, so no new code.*
2. The early plan said `kl-media` needs no new secret. It does need one: the Supabase server key, typed by the founder, as for
   kl-push. OK?
3. Google asks that students accept the terms before they post, and that they can report and block. The legal pages must be live
   before any photo switch opens. Can you review kampus-site PR 8 now?
4. All three phases are in one branch, so one large PR. Is that OK, or do you want it split? *My advice: one PR, because everything is
   OFF and the parts share code.*
5. Build order stays +21 hotfix, +22 Eagle Eye, then social. With Claude Max ending in a few days, may Eagle Eye +22 wait if time is
   short? *My advice: first +21 in production, then finish and hand over social. Eagle Eye can follow.*
6. SQL 200 to 209 will come as one file. Will you review it in one go, or phase by phase?
