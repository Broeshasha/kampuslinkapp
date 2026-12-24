# HANDOVER: Fhemt social features (Study Buddy, Notes, Following, Desk)

Updated: 24 Dec 2026, night.
**All 4 phases are written. Everything is OFF. Nothing is on production: no SQL run, no Worker deployed, no bucket, no build.**
**Next step for the founder: send ADVISOR_SOCIAL_1_BUDDY_200_203.md to the advisor (section 3).**
**Next step for the engineer: section 1b.**

Where: folder `C:\kampuslink-social`, branch `feat/social-phase1` (all phases in one branch), which contains the final hotfix 8b37eff.
Read first: CLAUDE.md, STATE.md, this file. Sections A-D at the end = the Phase 0 study (history; decisions in section 2 win).

## 1. State

| Part | Code | Tests | Waits for |
|---|---|---|---|
| Buddy: SQL 200-203, kl-push, app | done | local pass | advisor, founder runs SQL, deploy kl-push |
| Notes, Following, reactions, reports, accepted rules: SQL 204-205, 208-209, kl-media, app | done | **must run again** | tests, then advisor, then kl-media |
| Desk 24 h: SQL 206-207, app | done | **must run again** | same as Notes, + written OK for desk_expiry |
| Legal: 4 pages in kampus-site (PR 8, draft), PLAY_DATA_SAFETY_SOCIAL.md | done | - | advisor reads; founder merges just before opening |

Never done yet, so NOT proven: a real Android build with the new packages, any test on a phone, the camera, the face and
nudity checks on real photos, a real upload through kl-media, real pushes.

## 1b. To do before the push (written late on 24 Dec, while the +21 release build was running: no test allowed)

Changed after the last test run: `social/` keys, accepted rules on the server, SQL order. So run, in this order, one at a time:
1. kl-media: `node --test test/*.mjs`.
2. SQL: throw-away Postgres, `bash local_test/run_social.sh <port>`. Expect 20, 14, 25, 6, 15. Then change the status line of the advisor files 2 and 3
   (regenerate them if the SQL text changed).
3. `git merge` the version commit of `hotfix/1.4.1-21`. Then `flutter analyze` and the FULL `flutter test`.
4. Secret scan, push, open ONE pull request for all phases (they share the same files). Never merge it.

## 2. Decisions (founder + advisor, 24 Dec 2026)

- Buddy "studied" = `_buddy_studied`: Daily 5, 1 lesson, 5 answers, 5 cards or 1 Night Battle. Live streak_rule = 'any'; the personal
  streak is not changed. Codes FH-XXXXXX, max 10 wrong tries a day.
- The CHECK rule on kl_notif_sends.kind may be swapped (202 does it in one transaction).
- Public notes: everyone sees them, order followed > same stream > others. Desks: `social.desk_scope` = 'all' now, or 'stream' / 'auto'.
  Never "suggest a person", never user search. The Brain's home_ranker can reorder desk_stories later (hook only).
- No review before posting. Protection = checks on the phone + reports + limits.
- Notes: camera or gallery (Android photo picker, no storage permission), 1-10 pages. Desk: back camera ONLY (a test fails otherwise).
- Android 7: private notes only, no desk (the nudity check needs Android 8). The app minimum does not go up.
- Deleting photo files is written but OFF, two switches: `social_file_delete` (deleted notes / accounts) and `desk_expiry`
  (desks after 24 h). Each needs the founder's OK in writing.
- Photos open for everyone at launch, no allowlist. The checks stay as built.
- Bucket: the EXISTING private `kl-live-private`, only under `social/`. kl-media is the only Worker that touches `social/` and refuses any other key.
- Order of releases: +21 = hotfix alone, +22 = social on top of it, Eagle Eye waits. Merge nothing before +21 is in production.

Choices made while building (founder can change them):
- No buddy yet: Home shows one small card "Etudie avec un ami" that can be closed for ever. Guests see nothing.
- One automatic sheet per session, shared with the reminder and Telegram sheets (`PromptSession`). A flame sheet waits, it is not lost.
- Social alerts: asked once, all OFF before a yes. New followers push only when show_follower_count is on.
- Rules page before the first photo, once per account (`post_rules.dart`, `post_rules_page.dart`). The server keeps the yes with the version
  (`kl_social_terms`, SQL 204) and refuses note_begin, "make public" and desk_begin without it. Raising `social.terms_version` asks everyone again.
- The day two friends pair does not count for the flame. There is no "unblock" yet.
- Chapter of a note is picked from the list, never typed. Which desks were seen stays on the phone.
- There is no address (link) of a photo at all, not even a signed one: every read goes through kl-media with the login.

## 3. Founder steps, in this order

**Step 1. SQL to the advisor, phase by phase.** Three files in `C:\kampuslink\docs\claude\`, each with its own order and good answers:
1. `ADVISOR_SOCIAL_1_BUDDY_200_203.md` (ready)
2. `ADVISOR_SOCIAL_2_NOTES_204_205_208_209.md` (wait for the engineer's "ready")
3. `ADVISOR_SOCIAL_3_DESK_206_207.md` (wait for the engineer's "ready")

**Step 2. Run the SQL** (only after the advisor's OK; Supabase > SQL editor > New query > paste one whole file > Run). **This order:**

| Order | File (backend/sql) | Good answer |
|---|---|---|
| 1 | 200_BUDDY.sql | 6, 8, true, true, true |
| 2 | 201_TEST_BUDDY.sql | red error, ends "ALL 20 PASSED (rolled back on purpose)" |
| 3 | 202_SOCIAL_NOTIF.sql | 11, 2, 2, true, true |
| 4 | 203_TEST_SOCIAL_NOTIF.sql | "ALL 14 PASSED" |
| 5 | 204_NOTES.sql | 10, 16, 2, 7, true, true |
| 6 | 205_TEST_NOTES.sql | "ALL 25 PASSED" |
| 7 | 208_REPORT_STUDENT.sql | 3, true, true |
| 8 | 209_TEST_REPORT_STUDENT.sql | "ALL 6 PASSED" |
| 9 | 206_DESK.sql | 4, 4, "all", true, true |
| 10 | 207_TEST_DESK.sql | "ALL 15 PASSED" |

Anything else: stop, copy the message, send it. ROLLBACK files: never, unless the advisor asks. If 204 is ever run again, run 206 again after it.

**Step 3. Deploy kl-push.** First the hotfix version from the hotfix folder (its own notes). Later, AFTER step 2, this one:
```powershell
cd C:\kampuslink-social\backend\workers\kl-push
```
```powershell
npx wrangler deploy
```
It contains the hotfix version. No new secret, no new cron.

**Step 4. kl-media** (after all SQL): `backend/workers/kl-media/README.md`. No new bucket. Look at the settings of `kl-live-private` (no domain, r2.dev off, no
rule that deletes files), deploy, the founder types the secret, add the address `media.kampus-link.com` to the WORKER, open /health.
Steps 3 and 4 are done by the lead session; the founder only types the secret.

**Step 5. Play Console screenshot** of the Android versions of active users (how many are on Android 7).

**Step 6. Written OK, or not,** for each deletion: "social_file_delete" and "desk_expiry". The legal pages promise them, so photos must not
open to students before both are ON.

**Step 7. The build (+22),** by the lead session, when the full suite is green.

**Step 8. Phone test, founder only** (section 4).

**Step 9. Opening day,** in this order: legal PR 8 live (text: LEGAL_PR8_FULL_TEXT.md), Data safety filled in (PLAY_DATA_SAFETY_SOCIAL.md), build live on Play,
`SOCIAL_SWITCH_ON.sql` reviewed by the advisor and run (it also sets `social_min_build`). To close everything at once: `SOCIAL_SWITCH_OFF.sql`.

## 4. Phone test

app_config switches take `false`, `true` (everyone) or `["sha256:..."]` (only these accounts, same fingerprint as the other founder switches).
1. All switches false: the app looks exactly like before.
2. Buddy (two phones or two accounts): code, accept, both study, next day flame = 1. "Encourager" gives a notification without a name.
3. Notes: rules page first; camera; gallery; a photo with a face is refused; public / private; second account never sees the private one.
4. Report from 3 accounts: the note disappears, one Telegram line, Restore / Remove on `/founder/god/reports`.
5. Desk: only the back camera, no gallery button, circle on Home, gone after 24 h.
6. Old phone with Android 7 if possible: private notes only, no desk.

## 5. For the next engineer

- App: `lib/data/social/`, `lib/features/social/`, `lib/ui/fhemt/{buddy,notes}_strings.dart`. Switches in `core/config/phase2_flags.dart`.
- Tests: `test/social/`, `test_screens/social_*`. SQL: start a throw-away Postgres, then `bash local_test/run_social.sh <port>` in backend/sql.
  Workers: `node --test test/*.mjs` in kl-push and kl-media.
- **First real build:** check Gradle / manifest merge (camera, ML Kit, LiteRT), that RECORD_AUDIO and storage permissions are absent, and the size: about
  +22 MB for the nudity model and +7 MB for the face model.
- Eagle Eye lives on `feat/phase2-design`. When both are together, add a "Reports" link in it to `/founder/god/reports`.
- Friend link `/b/CODE` needs a web page and assetlinks, so a merge to main. Typing the code works without it.
- Requests (estimate, not measured): about 13 a day per active student; 1,000 active = 13 % of the free Cloudflare plan. The numbers are in the README of kl-media.
- Known test failure, older than this work: `test/onboarding_test.dart` "the sign-in link opens the sign-in screen, Back returns".
- All Arabic strings: `TODO(native-check)`. A native speaker must read them before opening.
- Design canvas slug: `de051bba-e99d-48fe-853b-aa72a795d74c`.

## 6. Not built (on purpose)
Unblock, a list of blocked students, video, comments, user search, follower lists, "people you may know".

---

# History: Phase 0 study (24 Dec 2026, at 7111f53). SQL numbers and open questions there are out of date.

## A. The product in short (founder spec, 24 Dec 2026)

Rules for all of it: users are minors. No chat, comments, DMs, user search or "people you may know". No names on the
lock screen. No wilaya next to a username. No money or prizes. No guilt, fear or bac-countdown words. Texts in
AR / FR / EN, each Arabic string marked `// TODO(native-check)`. Colours only from FPalette / context.fc. Cairo, KRadius,
existing FhemtNavBar. Nav tabs come from the server and do not change. Everything is OFF behind app_config:
`social_buddy`, `social_desk`, `social_notes`, `social_follow`, `show_follower_count` (default false). With the flags off
the app looks exactly like today.

**A. Study Buddy**
- Pair only by code or link (FH-XXXX): 48 h, 1 use, max 3 codes a day, max 3 active buddies.
- Accept screen: nickname, stream, "Promo bac 2027", the 3 rules, what each one sees (nickname + studied today yes/no).
- Night job after 00:05 Algiers, for yesterday: both studied = flame +1. One or none, rest day unused this week (Mon-Sun)
  = rest day used, flame unchanged. Otherwise flame = 0. best_flame never goes down. Colours at 7/14/30/50/66.
- Nudge: 1 per sender, pair and day; only if the sender studied and the buddy did not. "Ton buddy t'attend".
- Optional 20:00 reminder, max 1 a day: "Ton buddy a étudié, à toi ?".
- "Quitter ce buddy" is silent (ended_at). Blocking ends the pair.
- Sheets on next open: "Flamme gardée"; milestone; "La flamme s'est éteinte" (kind, record kept, button to Daily 5).

**B. Study Desk** (photos, 24 h)
- Circles at the very top of Home, above the chips: 1 Mon bureau, 2 people I follow + buddies, 3 my stream.
  Amber ring = unseen, grey = seen.
- Viewer: progress bars, nickname, "il y a 2 h · disparaît dans 22 h", optional "En train de réviser <subject>".
  Reactions Cœur / Feu / Courage. Menu Signaler / Bloquer. Max 5 a day, in the database.

**C. Study Notes** (photos, permanent)
- Subject required, chapter optional, is_public required with NO default in the DB.
- First note: nothing preselected, shutter disabled, "Choisis Publique ou Privée pour continuer". Later: last choice.
- "Vérifie ta note": "Pas de nom, pas de numéro, pas de nom d'école"; Publier / Garder en privé.
- Private = owner only, by RLS and by storage. Long press: private / public / delete (deleted_at). Max 200, in the DB.
- Places: Reels tab switch "Reels | Notes" with a blue + and filters Abonnements / Ma filière / subject, reactions on the
  right side; Home shelf "Notes des élèves" with yellow folders + "Voir le fil"; "Dossiers de <nick>" (public only,
  "nick › SVT", grid/list, sorted by chapter); Ma bibliothèque (lock badge, Toutes / Publiques / Privées, Nouvelle note).
- A folder is not a table: notes grouped by (owner, subject).

**D. Following**: Suivre on a profile and a feed card. Nobody ever sees a follower or following list. The count is a number
from a function, only when show_follower_count = true.

**E. Mon profil** (from the Home avatar): streak card, buddies + Ajouter un ami, Ma bibliothèque (3 folders + Tout voir).

**F. Reactions and pushes**: one reaction per student and item. Pushes desk_reaction, note_reaction (bundled, max 1 per
2 h), buddy_nudge, buddy_reminder_20h, new_followers (18:00, max 1). No names, nothing 22:00-08:00, one switch each,
outside the 2-a-day cap, each send logged in kl_notif_sends with a reason.

**G. Safety**: back camera only, no gallery/image_picker (a test fails if one appears). On the phone before upload: ML Kit
face check ("Ton bureau seulement. Pas de visage, pas de nom."), re-encode without EXIF/GPS, max 1280 px, ~150 KB.
3 reports = hidden. Eagle Eye "Reports" page (Restore / Remove), is_admin() only. Block hides both ways. Limits in the DB.

**H. Working rules**: SQL in RUN / TEST ("ALL N PASSED (rolled back on purpose)") / ROLLBACK; the founder shows each file to
the advisor and runs it himself. No DROP or row delete on production; the only planned delete is desk_expiry, built OFF
until he approves in writing. Public repo: no keys, no student data. Cloudflare: never "Rollback to previous version",
only an exact version ID. STOP at each phase end.

## B. The four checks of Phase 0

### Check 1: what counts as "studied" for the personal streak

There are two rules in the database, chosen by app_config `streak_rule` (`backend/sql/77_STREAK_CORE.sql:108`):
- `any` (old): any call to `_touch_activity` makes the day count.
- `qualify` (new): `_streak_qualifies` must be true (`backend/sql/87_FIRST_MATCH.sql:85`).

| Event | `any` | `qualify` | Proof |
|---|---|---|---|
| Daily 5 done | yes | yes | 79:49-53, 87:89; app core_loop_repository.dart:181 |
| Lesson done | yes | yes (1 is enough) | 141:184-186; app progress_repository.dart:124 |
| Quiz answers | yes, from 1 | yes, from 5 different questions | 141:147-150 |
| Card review | yes, from 1 | **NO** | 141:98-100 adds cards_reviewed, which 87:85-90 never reads |
| Night Battle | yes, with a final rank | **NO** | 68_LIVE.sql:142 calls _touch_activity, but the rule needs live_sessions and no SQL, Worker or app file ever writes it |
| 5 minutes of study | yes | no | 59_B09_REAL_DATES.sql:254 |
| First match (once ever) | yes | yes | 87:68 and 87:90 |

(Numbers = files in backend/sql.) Only opening the app calls neither rule.

So the spec's list (Daily 5, lesson, cards, Night Battle) is true only under `any`. Notes of 5 Dec say to keep `qualify`
off until launch day (ENGINEER_STATE.md:760). I found no note that SQL 95 ran. **The live value is not known.**

`_notif_studied` (`backend/sql/153_NOTIF_V2_ENGINE.sql:115`) is a third rule: Daily 5, or 2+ minutes, or 1 card. It ignores
Night Battle, and a lesson or 5 answers count only through the minutes. Do not use it for the flame.

**Recommendation:** one new server function `_buddy_studied(user, day)` = `_streak_qualifies` OR 5+ cards reviewed OR a
Night Battle result that day (`live_results`). It gives what the spec promises and changes nobody's personal streak.
Side effect: a day can count for the buddy flame and not for the personal streak. The other way is to fix the personal
streak rule too; that changes live behaviour, so it is a separate founder decision.

### Check 2: the bucket behind files.kampus-link.com

- Repo: bucket **kampuslink-uploads** (`backend/workers/kl-push/wrangler.toml:37-41`, `kl-live/wrangler.toml:37-40`,
  `kl-home/wrangler.toml:5-14`).
- It serves files to anyone with the address: the app reads it without login (`lib/data/content/content_source.dart:11`,
  `backend/sql/73_DAILY5_SOURCES.sql:10`) and a phone log shows plain GETs answering 200.
- So **no student photo may ever go in it**, not even a public note (a public note can become private later).
- Private buckets `kl-live-private` and `kl-brain-private` exist for other data. Do not mix photos into them.

Founder checks in Cloudflare > R2 (look only, change nothing):
1. kampuslink-uploads > Settings > Custom Domains shows files.kampus-link.com.
2. Same page: is the "r2.dev" public address on or off?
3. kl-live-private and kl-brain-private: no custom domain and r2.dev off.

**Proposal:** one new private bucket (suggested name `kl-social-private`), created by the founder, and one new Worker
`kl-media`. The Worker checks the login and passes the bytes through its R2 binding, for upload and for reading.
- Not signed R2 links: Cloudflare says they work only on the S3 address, not a custom domain, and can be reused until they
  expire, so they are not "one-time". They would also need new S3 keys. With a binding, **no new secret is expected**.
- Upload permission: the Worker calls Supabase with the student's own login. The database gives one upload id, usable once.
- Reuse the login check in `backend/workers/kl-brain/auth.js`. Keys: `desk/<uid>/<uuid>.jpg`, `notes/<uid>/<uuid>.jpg`.
- Never return a key to other students: it contains the owner's id. Return item ids only.

### Check 3: notification switches today

- App: 5 switches + pause + study time (`lib/data/notif_v2/notif_prefs.dart:17`). Changes wait on the phone when offline.
- SQL: one row per student in `kl_notif_prefs`, one column per switch (`151_NOTIF_V2_SCHEMA_APP.sql:54`). Students reach it
  only through `get_notif_prefs` / `set_notif_prefs`. No row = all on.
- kl-push gets the prefs from `notif_plan_inputs`; SQL checks them again with `_notif_switch_on` (`153:103`).
- One switch = one Android channel (`lib/data/notif_v2/notif_channels.dart`).

Four traps for +20:
1. `set_notif_prefs` refuses the WHOLE change when it sees an unknown key (`bad_key`, SQL 151). A new key sent before the new
   SQL runs would also lose the student's other waiting changes.
2. `_notif_switch_on` answers "on" for an unknown kind, and `_notif_android_channel` answers `study_v3` (`153:97-108`).
3. `_notif_tokens` sends any kind to every phone with notif_v >= 3, and +20 is notif_v 3. Without a build filter, +20 phones
   would show social pushes as study reminders, with no switch to stop them.
4. `kl_notif_sends.kind` has a fixed list of allowed kinds (`151`, the CHECK on kind), so new kinds are refused today.

**Recommendation:** add new columns to `kl_notif_prefs` and two NEW functions `get_social_prefs` / `set_social_prefs`; leave
the old two untouched, so +20 sees no change. Send social pushes only to phones whose `push_tokens.app_build` is the social
build or later. Use one Android channel `social_v3` and 5 switches in one sheet. New kinds stay out of the budget list
(`backend/workers/kl-push/planner.js:13`). The kind list must be widened: that swaps a CHECK rule (technically
"drop constraint", no data touched), so ask the advisor explicitly.

### Check 4: on-device NSFW check (proposal only, nothing added)

| Package | Size | Licence | Upkeep | Problem |
|---|---|---|---|---|
| **nsfw_detector_flutter 2.0.2** | ~22 MB, model inside | MIT; model BSD-3 (Yahoo open_nsfw) | 4 months ago, 4.02k downloads, unverified publisher | needs Android 8 (API 26) |
| flutter_nsfw_detector 0.0.5 | ~17 MB, model inside | MIT | 6 months ago, 213 downloads, unverified | almost unused |
| nsfw_detect 2.9.2 | model ~11 MB downloaded on first use | MIT | 19 days ago, 1.8k downloads, unverified | needs a download; library also has gallery functions |

**Recommendation:** nsfw_detector_flutter is the candidate, but not in the first version. The app uses Flutter's default
minimum (API 24 in the installed SDK), so it would drop Android 7 or need a workaround, and the bundle is already 87.8 MB.
These models look for nudity: they do not catch names, schools or insults. Human review (Q3) protects more. Test it on real
desk and note photos before deciding. 16 KB page support is stated by none of them.

Face check: google_mlkit_face_detection 1.0.3, MIT, verified publisher. The bundled model adds ~6.9 MB and works offline.
It is made for faces of 100x100 px or more, so small faces in the background can pass.
Also needed: `camera` 0.12.2 (BSD-3, Flutter team, Android 7+) and a JPEG encoder (choose in Phase 2). Check that `camera`
does not add the microphone permission; remove it in the manifest if it does.

Sources (24 Dec 2026):
- https://pub.dev/packages/nsfw_detector_flutter , https://pub.dev/packages/flutter_nsfw_detector , https://pub.dev/packages/nsfw_detect
- https://pub.dev/packages/google_mlkit_face_detection , https://developers.google.com/ml-kit/vision/face-detection/android , https://pub.dev/packages/camera
- https://developers.cloudflare.com/r2/api/s3/presigned-urls/ , https://developers.cloudflare.com/r2/buckets/public-buckets/ ,
  https://developers.cloudflare.com/workers/platform/limits/ (these three through search summaries, pages not opened)
- https://support.google.com/googleplay/android-developer/answer/9876937 (Play rules, search summary)

## C. Contradictions found in the spec

1. **Build number.** The hotfix takes 1.4.1+21 and Eagle Eye moved to +22. -> Social = +22 or later: the next free number on
   the day the founder says "build".
2. **"No stranger discovery"** against desks of my whole stream, the public feed and Suivre on feed cards. These do show
   strangers to minors. -> Q1.
3. **Desk "disparaît" while the delete job is off.** After 24 h the app and the Worker refuse the photo to everyone, but the
   file stays in Cloudflare. That is hidden, not deleted. -> Do not turn on social_desk for students until the job is approved.
4. **Reaction names.** Screens say Courage, database says `tea`. -> Store `courage`; no data exists yet, so it is free.
5. **Follower count.** Hidden by default, but the push says "2 nouveaux abonnés". -> No new_followers push while
   show_follower_count is false.
6. **"Extra alerts the student opted into".** Today's switches start ON. -> Social ones start OFF; one question at the first
   buddy, note or desk.
7. **Block is planned in Phase 2, but Phase 1 needs it** (blocking ends a pair). -> Block goes into the Phase 1 SQL.
8. **kl_blocks / kl_reports.** `blocked_users` already exists and old functions and account deletion use it
   (`03_V1_FUNCTIONS.sql:657, 899`). -> Reuse blocked_users. Make a new kl_reports: the old `reports` is chat-era.
9. **"The only new delete is desk expiry".** Deleting a note must remove its file, and deleting an account must remove all
   photos; today account deletion removes database rows only and knows no R2 file. -> Allow these two as well (Q5).
10. **Unique (user_a, user_b).** Two friends who stop could never pair again. -> Unique among ACTIVE pairs only.
11. **SQL "one file in 3 parts".** The repo uses 3 files. -> Keep 3 files, so the rollback is never pasted by accident.
12. **Legal is last.** Photos of minors need the texts first, and Play asks that users accept terms before posting.
    -> Phase 4 must be live before social_notes or social_desk is on for students.
13. **Quiet hours.** The app's rule is stricter (school hours, around Maghrib, Ramadan). -> Use both: existing rule + 22:00-08:00.
    A 20:00 reminder that falls in a quiet moment waits for the next allowed minute, 21:30 at the latest.

## D. Risks

- **Offline study.** A student studies offline and syncs next morning: the night job would break the flame wrongly.
  -> The job re-checks the last 2 days and repairs the flame. "S'est éteinte" is shown only once the day is final.
- **Bac exam days.** The personal streak has pause days (`kl_streak_pause_days`). -> Use the same days for the flame.
- **First day.** -> A pair counts from the day after it starts, so a new flame cannot "go out" the first night.
- **Short codes.** FH-XXXX has only 4 characters. -> 6 characters, plus max 10 wrong tries a day per student.
- **Links.** Android opens only kampus-link.com/c/ today (AndroidManifest.xml:44). A buddy link needs a new path (/b/) and a web
  page, so a merge to main with the founder's OK. The code alone works without it.
- **Push taps.** The app opens only a fixed list of routes (`notif_push.dart`, `_plain`). New routes must be added.
- **Cloudflare Free plan.** 100,000 requests a day for ALL Workers together, 10 ms CPU each. Photos through a Worker use this
  and could stop Home or Night Battle. -> Phone cache, small thumbnails, 20 items a page, measure before opening to all.
- **No new cron needed.** Night job = existing 00:10 run (`kl-push/worker.js:231`), after the streak close, and a failure of
  one must not stop the other. The rest = the existing 15-minute tick. (Plan allows 5; STATE.md says 2 used.)
- **Hotfix overlap.** It changes notif_prefs.dart, notif_push.dart, profile_page.dart and kl-push. -> Start social code from a
  branch that contains the hotfix.
- **Guests.** -> Accounts without Google cannot pair, post, follow or react (reuse `_guest_block`, SQL 93).
- **Nicknames.** A student can type a real name as username; the filter checks bad words only (SQL 89). -> Reminder on the
  accept screen and before the first public note.
- **Tone.** "Ton buddy a étudié, à toi ?" and "La flamme s'est éteinte" can feel like pressure. -> Q6.
- **Reviewing photos** is daily human work. If nobody can do it, do not open public notes.
