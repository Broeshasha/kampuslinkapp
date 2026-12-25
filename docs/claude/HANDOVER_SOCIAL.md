# HANDOVER: Fhemt social features (Study Buddy, Notes, Following, Desk)

Updated: 25 Dec 2026.
**Build +22 opens Study Buddy + PRIVATE notes only. The rest is built, tested and PARKED (switch OFF). Today everything is still OFF.**
**On production: SQL 200-205, 208, 209 (all passed) and kl-push with the social part. Not yet: SQL 210/211, 206/207, kl-media, the build.**
**Next step: advisor file 4 (private notes), see section 3.**

Where: folder `C:\kampuslink-social`, branch `feat/social-phase1` (all phases in one branch), which contains the final hotfix and its version commit 88bb98e (1.4.1+21).
Read first: CLAUDE.md, STATE.md, this file. Sections A-D at the end = the Phase 0 study (history; decisions in section 2 win).

## 1. State

| Part | Switch | In +22 | Still needed |
|---|---|---|---|
| Study Buddy + flame | `social_buddy` | **ON** | build, phone test, legal PR 8 |
| Private notes: "Ma bibliothèque", folders per subject, camera + gallery, 1-10 pages | `social_notes` | **ON** | SQL 210/211, kl-media live, build, phone test, legal PR 8 |
| Deleting the photo files of deleted notes / accounts | `social_file_delete` | ON only after the written OK | founder's OK (the legal pages promise it) |
| Public notes, feed (Reels > Notes), Home shelf, other students' folders, reactions, reports on notes | `social_notes_public` | PARKED | section 1c |
| Following | `social_follow` (+ `show_follower_count`) | PARKED | section 1c |
| Study Desk 24 h | `social_desk` (+ `desk_expiry`) | PARKED | SQL 206/207 + section 1c |
| Nudity check of private photos | `social_check_private` | OFF | decision B |

With `social_notes_public` off the app has no public / private choice at all, no lock badges, no share button, no Notes tab in Reels, no Home shelf; every note is
sent as private, and the server (210) refuses public anyway. The only way in is the profile (picture on Home) > "Ma bibliothèque".
Rules are accepted before the first private note too, with a text about private notes only.

Never done yet, so NOT proven: a real Android build with the camera packages, any test on a phone, the camera, a real upload through kl-media, the photo check on
REAL student handwriting (only 41 harmless test pictures, mostly drawn by us), nudity detection (never measured: we do not make such pictures), real pushes.

## 1c. Opening the parked parts (checklist, later)

- [ ] SQL 206 + 207 ran (advisor file 3). 210 may already be there: both orders are tested.
- [ ] kl-media `/health`: `"ai":true`, `"round":true`. Look at the daily numbers for some days.
- [ ] Decisions A and C (below) taken and, if needed, built.
- [ ] The founder's written OKs: open the public parts; `social_file_delete`; `desk_expiry`.
- [ ] Long legal text live: draft PR "later: public notes, desk, following", https://github.com/Broeshasha/kampus-site/pull/10 (update it on top of PR 8 first). Arabic read by a native.
- [ ] Data safety + content rating changed (PLAY_DATA_SAFETY_SOCIAL.md, part B). If 13-15 is ticked as target age: ask the advisor.
- [ ] Phone test of section 4, part B. Somebody looks at the reports every day.
- [ ] `SOCIAL_SWITCH_ON_PARKED.sql` reviewed by the advisor and run. It raises `social.terms_version`, so everyone accepts the FULL rules once.
Know: if public is opened and closed again, a profile page can still show how many notes per subject; the photos stay closed.

## 1d. Waiting for the founder

- **A. A photo flagged for nudity** (public notes only): today the note stays private and the student is asked "Garde-la en privé ?". Keep, or refuse and delete? Not needed for +22.
- **B. Check private photos for nudity?** Built, OFF. A flagged photo is only written down: the student keeps it, nobody else sees it, no message, nothing deleted.
  If ON: kl-media of 3093850 or later must be live and the privacy page needs one sentence first. Not needed for +22.
- **C. A desk that waited more than 12 hours** for its check (daily limit reached): show it late, as built, or drop it? Not needed for +22.
- **Written OK for `social_file_delete`.** This one IS needed before legal PR 8 goes live.

## 1a. The photo check (25 Dec 2026) - for PUBLIC notes and desks, so not used in +22

- Phone: only makes the photo small (1280 px) and removes EXIF / place. `google_mlkit_face_detection` and `nsfw_detector_flutter` are gone.
- Order: post > SQL says "pending" (others see nothing) > app calls kl-media `/v1/check/<id>` > Workers AI > SQL `media_check_done` > `_item_checked` makes it public
  only when EVERY page is clean. A table rule refuses anything else. No answer = still pending; kl-media tries again every 15 minutes.
- Private notes are not checked (unless `social_check_private`, decision B). Private -> public = checked at that moment.
- Refused: "Cette photo ne peut pas etre publiee. Garde-la en prive ?" with the page number. The note is already saved, private. "Modifier" goes back to the bad page.
- **Open question (founder + advisor):** should a photo flagged for nudity really be kept private? Reason per page is stored in `kl_photo_checks.why`. No deletion built.
- Model, thresholds, measured costs: `backend/workers/kl-media/README.md`. About 6.5 neurons a photo, about 1,370 photos a day (stop at 9,000 neurons).
- **For the daily report:** `media_check_report()` (service role) -> `{limit, waiting, oldest_waiting_min, today:{day, neurons, calls, clean, blocked, errors, stopped}, yesterday:{...}}`.
- The free Cloudflare account has no cron left (5 of 5): kl-media uses a Durable Object alarm (`Ticker`). `/health` starts it.

## 1b. Tests on the final text (25 Dec 2026)

- SQL, local throw-away Postgres 18: 20 (Buddy), 14 (alerts), 34 (Notes), 6 (report a student), 17 (Desk), 12 (private only), with 210 before AND after 206/207. Notification tests 152 / 154 / 158 unchanged.
- Workers: kl-media 28, kl-push 109.
- App with `social_notes_public`: social tests 83 passed (closed AND open), 118 neighbouring tests passed, analyzer 0 problems in the changed folders. The full suite = the online run on PR 15.
- Pictures of the private-only flow in fr / ar / en: `docs/claude/screens_social/private_*` in C:\kampuslink.
- App: full suite on 03798fe (25 Dec): 1,586 passed, 3 skipped, 1 failed = the old onboarding test. Cause found: the red warning strip of DEBUG builds lay over the Back
  button (never in a release). Test fixed after that run. Analyze: 0 problems. The Cloudflare web build is green again (`tflite_flutter`, part of the nudity package, cannot be built for the web).

## 2. Decisions (founder + advisor, 24 Dec 2026)

- Buddy "studied" = `_buddy_studied`: Daily 5, 1 lesson, 5 answers, 5 cards or 1 Night Battle. Live streak_rule = 'any'; the personal
  streak is not changed. Codes FH-XXXXXX, max 10 wrong tries a day.
- The CHECK rule on kl_notif_sends.kind may be swapped (202 does it in one transaction).
- Public notes: everyone sees them, order followed > same stream > others. Desks: `social.desk_scope` = 'all' now, or 'stream' / 'auto'.
  Never "suggest a person", never user search. The Brain's home_ranker can reorder desk_stories later (hook only).
- No human review before posting. Protection = automatic check on the server + reports + limits.
- Notes: camera or gallery (Android photo picker, no storage permission), 1-10 pages. Desk: back camera ONLY (a test fails otherwise).
- No Android 7 limit any more (it existed only because of the nudity package): notes and desk work on every phone the app supports.
- Deleting photo files is written but OFF, two switches: `social_file_delete` (deleted notes / accounts) and `desk_expiry`
  (desks after 24 h). Each needs the founder's OK in writing.
- Photos open for everyone at launch, no allowlist. 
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

**Step 1. SQL to the advisor.** Files in `C:\kampuslink\docs\claude\`, each with its own order and good answers:
1. ~~`ADVISOR_SOCIAL_1_BUDDY_200_203.md`~~ done, ran on 25 Dec
2. ~~`ADVISOR_SOCIAL_2_NOTES_204_205_208_209.md`~~ done, ran on 25 Dec
3. **`ADVISOR_SOCIAL_4_PRIVATE_NOTES_210_211.md` (ready, needed for +22)**, with one read-only query about usernames (`CHECK_USERNAMES.sql`)
4. `ADVISOR_SOCIAL_3_DESK_206_207.md` (ready, not needed for +22)

**Step 2. Run the SQL** (only after the advisor's OK; Supabase > SQL editor > New query > paste one whole file > Run). **This order (1 to 8 are done; 9 and 10 are needed for +22):**

| Order | File (backend/sql) | Good answer |
|---|---|---|
| 1 | 200_BUDDY.sql | 6, 8, true, true, true |
| 2 | 201_TEST_BUDDY.sql | red error, ends "ALL 20 PASSED (rolled back on purpose)" |
| 3 | 202_SOCIAL_NOTIF.sql | 11, 2, 2, true, true |
| 4 | 203_TEST_SOCIAL_NOTIF.sql | "ALL 14 PASSED" |
| 5 | 204_NOTES.sql | 12, 16, 2, 10, true, true |
| 6 | 205_TEST_NOTES.sql | "ALL 34 PASSED" |
| 7 | 208_REPORT_STUDENT.sql | 3, true, true |
| 8 | 209_TEST_REPORT_STUDENT.sql | "ALL 6 PASSED" |
| 9 | **210_PRIVATE_NOTES.sql** | true, 10, true, true |
| 10 | **211_TEST_PRIVATE_NOTES.sql** | "ALL 12 PASSED" |
| later | 206_DESK.sql | 4, 4, 2, "all", true, true |
| later | 207_TEST_DESK.sql | "ALL 17 PASSED" |

Anything else: stop, copy the message, send it. ROLLBACK files: never, unless the advisor asks. If 204 is ever run again, run 206 (if it ran) and 210 again after it.
After 210 do not run 205 and 209 on production again: they test public notes, which are closed now, so they fail (not a fault).

**Step 3. kl-push:** deployed by the lead session on 25 Dec from 5127f58.
Next deploy (25 Dec, evening): commit babfd96, the push when a waited stream opens (SQL 233). **Live BEFORE it, read from Cloudflare: `6bf16b05-fad5-4b20-9226-f56c82be634a`** (100 %, cost line).
Rollback = that exact ID only: `npx wrangler rollback 6bf16b05-fad5-4b20-9226-f56c82be634a --config wrangler.toml` in backend/workers/kl-push. (`22fa6efc-...` is one version older: it has no cost line.)

**Step 4. kl-media** (after 210; deploy commit 3093850 or later). **Private notes do not work without it: every photo goes up and comes back through it.** What +22 needs:
the bucket binding, the secret, and the address `media.kampus-link.com` (the app calls this one). The AI is not used while only private notes are open. How: `backend/workers/kl-media/README.md`. No new bucket. Look at the settings of `kl-live-private` (no domain, r2.dev off, no
rule that deletes files), deploy **with `--config wrangler.toml`**, the founder types the secret, add the address `media.kampus-link.com` to the WORKER, open /health (it also starts the 15-minute round).
Steps 3 and 4 are done by the lead session; the founder only types the secret.

DONE 25 Dec 21:35 (first deploy, so no version before it): kl-media `6cc3c784-1b77-4a8d-a4c1-da914146c34d`, from this branch. Bucket checked before: r2.dev off, no domain,
only the default multipart rule. Rollback later = an exact ID only. OPEN: the secret (founder), then `/health`.
`media.kampus-link.com` ALREADY has a DNS record that we did not make (error 1014 = it points at an address Cloudflare refuses). Founder OK to replace it (25 Dec, 22:10). wrangler.toml has the custom domain; a deploy without a keyboard gets 409, so the founder runs the deploy in his window and answers y. The first secret he typed was EMPTY (`key:false`).
kl-push live since 25 Dec: `8d87db0a-f273-4db4-95cc-d0dc4b1fdc2a`.

**Step 5.** (gone: the Android 7 question does not matter any more)

**Step 6. Written OK, or not,** for "social_file_delete". The legal pages of +22 promise it, so private notes must not open to students before it is ON.
("desk_expiry" belongs to the parked desk.)

**Step 7. The build (+22),** by the lead session, when the full suite is green.

**Step 8. Phone test, founder only** (section 4).

**Step 9. Opening day,** in this order: legal PR 8 live (text: LEGAL_PR8_FULL_TEXT.md), Data safety filled in (PLAY_DATA_SAFETY_SOCIAL.md, part A), build live on Play,
`SOCIAL_SWITCH_ON.sql` reviewed by the advisor and run: Buddy + private notes, `social_min_build` = 22, the parked switches stay false. To close everything at once: `SOCIAL_SWITCH_OFF.sql`.

## 4. Phone test

app_config switches take `false`, `true` (everyone) or `["sha256:..."]` (only these accounts, same fingerprint as the other founder switches).

**Part A, for +22** (`social_buddy` and `social_notes` for your account, the others false)
1. All switches false: the app looks exactly like before.
2. Buddy (two phones or two accounts): code, accept, both study, next day flame = 1. "Encourager" gives a notification without a name.
3. Notes: profile > Ma bibliothèque > Nouvelle note. Rules page first. Camera, then gallery, 10 pages. "Enregistrer". The word "Publique" is nowhere.
4. The note is in the folder of its subject. Open it, zoom, delete it (hold). Close the app, open it again: the others are still there.
5. Home has no "Notes des élèves", Reels has no "Notes" tab. A second account sees nothing of your notes.
6. Airplane mode just after "Enregistrer": the note goes up later by itself.

**Part B, later, for the parked parts**
1. A public photo with a fake phone number is refused with the page number; the same photo is fine as private; the second account never sees the private one.
2. Report from 3 accounts older than 3 days: the note disappears, one Telegram line, Restore / Remove on `/founder/god/reports`.
3. Desk: only the back camera, no gallery button, circle on Home, gone after 24 h.
4. Airplane mode just after "Publier": the note says "En verification" and becomes public later by itself.

## 5. For the next engineer

- App: `lib/data/social/`, `lib/features/social/`, `lib/ui/fhemt/{buddy,notes}_strings.dart`. Switches in `core/config/phase2_flags.dart`.
- Tests: `test/social/`, `test_screens/social_*`. SQL: start a throw-away Postgres, then `bash local_test/run_social.sh <port>` in backend/sql.
  Workers: `node --test test/*.mjs` in kl-push and kl-media.
- **First real build:** check Gradle / manifest merge (camera, image picker, image compress), that RECORD_AUDIO and storage permissions are absent, and the size (the two models, about 29 MB,
  are gone).
- Eagle Eye lives on `feat/phase2-design`. When both are together, add a "Reports" link in it to `/founder/god/reports`.
- Friend link `/b/CODE` needs a web page and assetlinks, so a merge to main. Typing the code works without it.
- Requests (estimate, not measured): about 13 a day per active student; 1,000 active = 13 % of the free Cloudflare plan. The numbers are in the README of kl-media.
- All Arabic strings: `TODO(native-check)`. A native speaker must read them before opening.
- Design canvas slug: `de051bba-e99d-48fe-853b-aa72a795d74c`.

## 5b. Google Play rating (+22)

- Switch `review_prompt_on` (default false, SQL 223; test 224). Functions: `review_claim(p_build, p_sessions)` decides,
  `prompt_answer('review','accepted')` = Google was called, `review_link_tap()` = the settings link.
- App: `lib/data/prompts/play_review.dart` (rules), `lib/features/prompts/play_review_moment.dart` (after a win).
  A new sheet of ours must call `PromptSession.use()` or `noteShown()`, else the rating could come the same day.
- Test only on an internal testing / internal app sharing build: the sheet does not show in debug, and Google may show nothing.
- Not proven on a phone. Details: `BUILD22_CLIPS_SHUFFLE.md`.

## 5c. Bac streams from the server (+22)

- No stream is written in the pickers. Source: `get_onboarding_options()` -> `bac.streams` (`BacStream` in `lib/data/profile/offers.dart`);
  last good answer saved under `bac_options_v1`. Icons: `streamLooks` in `core_loop.dart`; a new key there needs an app update, a new
  stream does not. Opening a stream = `kl_offers` (like SQL 229), nothing in the app.
- Still needs an app update for a new stream: the colour of its NEW modules (`subjectForModule`, neutral until then), its Brain files
  (`brainSubjectOf`, none until then) and its short name on Study Buddy cards (left out until then).
- Details and test steps: `BUILD22_CLIPS_SHUFFLE.md`, part 7.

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

**Proposal (replaced: see section 2, the existing bucket is used):** one new private bucket (suggested name `kl-social-private`), created by the founder, and one new Worker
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

## Brain nightly job and the option re-order (25 Dec 2026)
- `learn_option_orders` (SQL 219) keeps every order change with `changed_at` and `grace_until` (14 days): the server accepts both orders until then.
- The founder's order said: the nightly job must SKIP attempts made between changed_at and grace_until. Finding: the job reads the phone's events
  (R2), where the phone already says right or wrong for the order it showed. It never uses option numbers or `learn_quiz_attempts`. Recommendation
  sent to the advisor: do NOT skip (14 days of good data would be lost). If a future job ever reads `selected_index`, it MUST skip that period.
- What uses option numbers: `v2/brain/<subject>/ladder.json`. After every V2 re-order run `tools/reorder_brain.py --upload` (content repo).
- TM (3015-3020) and GE (3021-3024) have no brain CDN files: `brainSubjectOf` returns null for them.
