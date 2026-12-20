# Report for the lead engineer: 20 Dec 2026

Where everything stands: **brain, autopilot, videos, website**, and what is left to finish.
- Branch `feat/phase2-design`, pushed.
- **On production, only the founder's SQL runs and Claude's website rollback (19 Dec) changed anything. No Worker
  deploy, no switch change, no merge to main since 16 Dec.**

---

## 1. Brain

### Live on production now
- **SQL run by the founder, all with the expected results:**
  - 160-165: brain tables, functions and config;
  - 166: mode = **testers** (the founder's 2 accounts);
  - 167/168: official coefficients;
  - 169/170: stage 3 switches. `home_ranker` = **off**, `notif_planner` = **rules_v1**;
  - 171/172: stage 4 tables. All 4 models = **shadow**;
  - 173/174: founder nightly view.
- **kl-brain Worker:** live (`brain.kampus-link.com`), with `BRAIN_ID_KEY` set.
- **R2 `kl-brain-private`:** has the 60-day delete rule.
- **Brain help files:** all 9 subjects on the CDN.
- **GitHub secrets for the nightly job:** `BRAIN_R2_ACCESS_KEY_ID`, `BRAIN_R2_SECRET`, `SUPABASE_SECRET_KEY`
  (names checked 19 Dec 22:20).

### Built, waiting
| Piece | State | Waiting for |
|---|---|---|
| App stage 1-3a (placement, skill map, Home order, founder page) | on the branch, tests pass | the ONE test build |
| Nightly job (4 models, daily digest, undo) | on the branch, Python 85 tests | PR #3 merged → founder step E (dry run) |
| PR #3: `brain_nightly.yml` only on main | open | advisor OK → founder merges |
| SQL 175/176 `brain_nightly_notif` (bandit data) | local pass, NOT run | advisor answer Q3 |
| kl-push brain planner + hint minute earlier when blocked | on the branch, node 98 pass, NOT deployed | the ONE kl-push deploy (section 2) |

**⚠ Number clash: SQL 175/176.** The brain helper used 175/176 for `brain_nightly_notif`. The videos task first
asked for a SQL 175, but the advisor then decided on a CDN switch with **no SQL**. So there is no clash today. Any
next SQL must start at **183**.

### Simulator (stages 3+4, after the advisor's decisions)
- **12 of 14 rows PASS.** Calibration **FAILS**, and with 20 students the undo test makes no decision (that is the
  rule: fewer than 30 students). The 40-student undo run passes.
- **Open questions to the advisor** (file `ADVISOR_19DEC_NIGHT_RESULTS.md`):
  - **Q1 calibration:** a minimum of 30 unhinted answers per item, a step that shrinks with the standard error, and
    a hard block in code until a converge test passes.
  - **Q2 undo:** it can still fire without a bad day, because questions get harder over the weeks. Proposal:
    compare observed success with the success the model predicted.
  - **Q3:** add SQL 175/176 to the founder's list?
  - **Q4:** PR #4: keep the heartbeat reader?

### Brain: what is left
1. Advisor answers Q1-Q4. Then code Q1 + Q2 and re-sim (about 1 day).
2. PR #3 merge, then a dry run. Then 7+ nights in shadow, read on /founder/brain.
3. Test build, then phone test with the brain on (testers).
4. Later, each by the advisor only:
   - `home_ranker` on;
   - `notif_planner` shadow → brain_v1;
   - models shadow → auto;
   - mode testers → on;
   - `BRAIN_NIGHTLY_LIVE = true`.
5. Not built yet: the phone reading `brain_get_my_params()` and the calib files (needed only once a model is live).

---

## 2. Autopilot (notifications, alerts, jobs)

Full detail: `AUTOPILOT_HEALTH.md`.

| Problem | Fix | State |
|---|---|---|
| RED: daily check job fails every run since 4 Dec (about 7 false alarms a day) | Fix 1 (skip missing files) | **PR #4**, open, waits for the advisor |
| GitHub job alerts repeat | Fix 2 (once a day per problem) | PR #4 |
| Nobody watches kl-push | heartbeat reader (extra commit in PR #4) | advisor Q4: keep or drop |
| RED: 08:00 summary never runs (V2 off) | Fix 3B (summary + daily checks in every mode) | kl-push, on the branch, **NOT deployed** |
| A failed GitHub start (expired token) is silent | Fix 4 (alert on 4xx; 401/403 = renew the token) | same |
| kl-push itself could stop silently | Fix 5 (hourly heartbeat file) | same |
| An alert can be lost if Telegram fails | Fix 6 (release the mark) + **SQL 181/182** | same; SQL NOT run |
| Runbook gaps after Claude Max | `NOTIF_RUNBOOK.md` part 2 (9 items, store removed, video off steps A7b) | done |

**The ONE kl-push deploy** (`ADVISOR_KLPUSH_DEPLOY.md`) carries: the brain planner (rules_v1 default, so no change
for students), fixes 3-6 and the hint-minute rule.

**Order, after the advisor's go:**
1. SQL 181 + 182;
2. `npx wrangler deploy --config wrangler.toml` in `backend/workers/kl-push` (it must say kl-push);
3. the next morning, check the 08:00 summary arrives.

**Still open:**
- **`GH_DISPATCH_TOKEN` end date is unknown.** It may end around 31 Dec - 3 Jan. The founder should check it on
  GitHub (Settings → Developer settings → Fine-grained tokens) and renew it for 1 year.
- **Store/DropDZ Workers:** waiting for the founder's list of Workers and crons (advisor item 7).
- **`SUPABASE_ANON_KEY` GitHub secret** must hold the `sb_publishable_` key before the old Supabase keys are turned
  off.

---

## 3. Videos (phase D)

- **Built:** 32a1cf9 on the branch, behind the CDN brake `v2/video/config.json` (on unless "off").
  - Video tests 44/44; screens touched 48/48.
  - Report: `ADVISOR_VIDEOS_PHASE_D.md`.
- **Advisor 20 Dec: approved, with fixes.** They are being done now by the videos session:
  1. one catalog schema doc, copied to the video factory; the parser also accepts `key` and `misconception_ids`;
  2. TEST1 catalog from the real AR mp4s, with real misconception ids for videos 8-9, and the founder's upload line;
  3. the cache proxy gets 127.0.0.1, a random port, a per-launch token and our CDN host only;
  4. captions Arabic only;
  5. the FULL test suite once, fixing the reds that come from these changes.
- **Waiting for the founder:** a yes/no on removing the unused XP Shop page. The app never had Kampus Store code;
  the XP Shop was the only store-like screen. The wallet, streaks and themes stay either way.
- **Not possible on this laptop:** a 2 GB emulator memory test. Replaced by a manual check on the Villaon V30 (13
  steps in the report).

---

## 4. Website and legal

| Item | State |
|---|---|
| kampus-link.com | build 16 from main (version f1bcdbee, rolled back 19 Dec), no R2 binding |
| PR #2 `.env` fix | open. Waits for the founder's Workers Builds build command + build variables (`SUPABASE_URL`, `sb_publishable_` key), then a preview check |
| kampus-site PR #2 legal pages | open (chat, AI translation and store wording removed; one mailbox). Waits for the advisor, then the founder merges |
| Rule | roll back only to an exact version ID, never "previous version" |

---

## 5. Everything left to finish, in order

**Founder (file `FOUNDER_STEPS_NOW.md`):**
1. C: send the advisor `ADVISOR_19DEC_NIGHT_RESULTS.md` and this report.
2. D: after the advisor's OK, merge app PR #3 and #4 and kampus-site PR #2.
3. E: nightly dry run.
4. G: the website build command + the list of Workers and crons.
5. ~~Yes/no on the XP Shop~~: YES, remove it (founder 20 Dec; already removed in 32a1cf9).
6. Check the end date of the GitHub dispatch token.
7. Upload TEST1 videos (the line comes from the videos session).

**Claude:**
1. Videos fixes 1-5, including the full test suite overnight. Running now.
2. After the advisor answers Q1/Q2: the calibration + undo changes, then re-sim.
3. After the founder's build command: finish PR #2 (.env), preview check, then merge with his yes.
4. Remake the home_daily5 goldens after the founder's phone check of the new Home.

**Advisor:**
- Q1-Q4 (brain);
- go for SQL 181 + the ONE kl-push deploy;
- go for SQL 175/176;
- the Workers list (store/DropDZ);
- later, every switch.

**ONE test build** (only when the founder asks; versionCode after +18): brain + Content V2 + videos + new nav + store
removed. Then:
1. Play Internal testing;
2. the Villaon V30 test list (brain + videos);
3. the founder's yes;
4. merge to main (website) and production rollout.
