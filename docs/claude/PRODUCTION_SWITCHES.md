# Production switch list (for the advisor and the founder), 20 Dec 2026

ONE list, in order. **Nothing here is switched until the advisor AND the founder say go**, one step at a time.
Each step: what it does, the exact command, the expected result, how to turn it back off, what to watch.
Run each SQL in the Supabase SQL editor as a whole (one transaction). Wait the "watch" time before the next step.

Starting point (20 Dec evening):
- content_v2 percent = 0 (testers only);
- brain mode = testers, home_ranker = off, notif_planner = rules_v1, stage4_models all shadow;
- BRAIN_NIGHTLY_LIVE not set (02:10 runs are dry);
- Notifications V2: ON since 21 Dec 01:25 (SQL 157 run, 158 5/5 PASS);
- p2_* app switches: all true since 4 Dec (SQL 117), see 0b;
- Play: production 1.4.0 (13); test build 1.4.1+19 for Internal testing;
- videos OFF (CDN config.json "off", no catalog).

---

## 0. Before any production step (gates, not switches)

1. Founder phone test of 1.4.1+19 passes (Internal testing).
2. Privacy page "Learning activity" text merged on site.kampus-link.com (advisor item 4).
3. feat/phase2-design merged to main only after step 1 (website = main).

## 0b. The Phase 2 app switches (p2_*): ALREADY ON for everyone (SQL 117, 4 Dec) - nothing to run

Added 21 Dec (polish pack). The audit said `p2_home_v2` was "founder-only": that came from an old code comment
(`router.dart:300`) and was **wrong**. SQL 117 set all 13 `p2_*` keys to `true` and the founder ran it (118: 5/5 PASS).
Only the new app (1.4.1+) reads them, so 1.4.0 students see nothing.

| Switch | What it shows | Today |
|---|---|---|
| `p2_home_v2` | the new Home (plan card, shelves, spotlight, Daily 5 card) | true (all) |
| `p2_onboarding` | the new first-launch flow (stream, name, first match vs a labelled bot) | true (all) |
| `p2_new_look` | the Fhemt look | true (all) |
| `p2_channels` | subject channels | true (all) |

- Check (read only, changes nothing): 
  ```sql
  select key, value, updated_at from public.app_config where key in ('p2_home_v2','p2_onboarding','p2_new_look','p2_channels') order by key;
  ```
- Expected: 4 rows, `value = true`.
- Back off ONE of them (only if it breaks something after launch; one line, change the key):
  ```sql
  update public.app_config set value = 'false'::jsonb, updated_at = now() where key = 'p2_home_v2'; select key, value from public.app_config where key = 'p2_home_v2';
  ```
  Expected `false`. Phones switch back to the old screen at their next app_open (catalog read). Nothing is deleted.
  (`p2_onboarding = false` only changes the flow for NEW installs.)
- What to watch after the +20 rollout: crash-free users, Home open errors (Crashlytics `home`), first-launch
  completion (onboarding_done per install), channel joins.

**What +20 needs ON for the new Home + brain plan to show:**
1. `p2_home_v2 = true`: already true. Nothing to do.
2. The brain plan card shows only when the brain is on for that student (`brainEnabledProvider`,
   `fhemt_home_page.dart:707`). Today `brain mode = testers`: the founder and testers see it, students do not.
   For students: step 4 below (brain mode on), after the phone test and the advisor's go.
3. Content V2 lessons inside the plan: step 3 below (percent).
For the founder's own phone test of +20: nothing to switch.

## 1. Notifications V2 = on (SQL 157) - founder decided: tonight

- Command: backend/sql/157_NOTIF_V2_ON.sql, then 158_TEST_NOTIF_V2_ON.sql.
- Expected: `mode = on | nb_server_reminder_off = true | ready = true`; test "ALL 5 PASSED (rolled back on purpose)".
- Back off (one line, within 5 min):
  ```sql
  update public.app_config set value = value || '{"mode": "off"}'::jsonb, updated_at = now() where key = 'notif_v2'; update public.app_config set value = (case when jsonb_typeof(value) = 'object' then value else '{}'::jsonb end) || '{"enabled": true}'::jsonb, updated_at = now() where key = 'nb_server_reminder';
  ```
- Watch (2 days): 08:00 summary (sent / failed / opened / studied within 2 h), failed < 10 %, no paused kind, no
  dead-token alert, no student over the daily budget, Night Battle pushes arrive once (not twice).

## 2. Play production: 1.4.1+19, staged rollout

- Command (Play Console, founder): Production > Create new release > "Add from library" > 1.4.1 (19) > release notes >
  rollout percentage **10 %** > Review > Start rollout. Later: "Update rollout" to 50 %, then 100 %.
  (+19 is built with Content V2 on and KL_BRAIN_URL; the server switches below decide who gets what.)
- Expected: Play shows "In review", then "Available to 10 % of users".
- Back off: Production > "Halt rollout" (phones that already updated keep 1.4.1+19; the server switches still
  protect them). A fix = new versionCode 20.
- Watch (2-3 days per step): Crashlytics crash-free users >= 99 %, ANR rate (Play vitals) < 0.47 %, 1-star reviews,
  sign-in errors, Telegram alerts. Old 1.4.0 users keep working (same package, same CDN).

## 3. Content V2 for students: percent 0 -> 10 -> 50 -> 100

- Command (one line each, change the number):
  ```sql
  insert into public.content_v2_settings (key, value) values ('percent', '10'::jsonb) on conflict (key) do update set value = excluded.value, updated_at = now(); select value from public.content_v2_settings where key = 'percent';
  ```
- Expected: `10`. Students whose hashed id falls in the first 10 % (only on the new app) get V2 lessons of modules
  in state `v2`; everyone else stays on V1. Old 1.4.0 never reads V2.
- Back off: the same line with `'0'::jsonb` (the phone falls back to V1 at its next content check; nothing deleted).
- Watch (2 days per step): mistake reports per 1000 lessons (V2 vs V1), lesson open errors, CDN 404s for v2 paths,
  Supabase egress, the founder's own pass through 2-3 modules.

## 4. Brain mode: testers -> on

- Command:
  ```sql
  update public.brain_settings set value = '"on"'::jsonb, updated_at = now() where key = 'mode'; select value #>> '{}' as mode from public.brain_settings where key = 'mode';
  ```
- Expected: `on`. Every signed-in student on the new app: placement, skill map, FSRS reviews, events to kl-brain
  (phones read the switch once a day, so it spreads over 24 h). home_ranker and notif_planner stay off/rules_v1.
- Back off: the same line with `'"testers"'` (or `'"off"'`): phones go back to Leitner at their next daily read;
  events stop; nothing deleted.
- Watch (3 days): kl-brain /health, events per day (kl-brain log / R2 brain/events), upload errors, the nightly dry
  run numbers (students, events), app crash rate, Supabase calls (brain_config once a day per phone).

## 5. BRAIN_NIGHTLY_LIVE = true (GitHub repository variable)

- Command (Claude with gh, or GitHub > Settings > Secrets and variables > Actions > Variables):
  `gh variable set BRAIN_NIGHTLY_LIVE --body true --repo Broeshasha/kampuslinkapp`
- Expected: the next 02:10 run says "Brain night ... " WITHOUT "(DRY RUN)" and the upload step runs (public
  brain files to R2, short cache). The 4 models stay **shadow** (they only compute); calibration stays blocked by the
  hard rule (>= 30 unhinted answers per item, >= 100 held-out answers to converge).
- Back off: `gh variable set BRAIN_NIGHTLY_LIVE --body false --repo Broeshasha/kampuslinkapp` (next run dry again).
- Watch (3 nights): run green, "Tell the founder the night broke" never fires, numbers in the morning digest make
  sense, undo count 0.

## 6. home_ranker = on (brain orders the Home cards)

- Only after step 4 has run 3+ days.
- Command:
  ```sql
  update public.brain_settings set value = '"on"'::jsonb, updated_at = now() where key = 'home_ranker'; select value #>> '{}' as home_ranker from public.brain_settings where key = 'home_ranker';
  ```
- Expected: `on`. Only students with the brain on get the brain's Home order; others unchanged.
- Back off: same line with `'"off"'`.
- Watch (1 week): Daily 5 completion, Home taps on the first card, sessions per day vs the week before.

## 7. notif_planner: rules_v1 -> shadow -> brain_v1

- Only after step 1 and step 4 have run 1 week.
- Command (shadow first; brain_v1 one week later):
  ```sql
  update public.brain_settings set value = '"shadow"'::jsonb, updated_at = now() where key = 'notif_planner'; select value #>> '{}' as notif_planner from public.brain_settings where key = 'notif_planner';
  ```
- Expected: `shadow`: rules_v1 still sends; the 08:00 summary gets one brain line (planned / differences). Then
  `brain_v1`: brain hints move study minutes (<= 30 min a day, earlier when blocked), never more pushes than rules_v1.
- Back off: same line with `'"rules_v1"'` (next kl-push run).
- Watch: opened %, studied within 2 h %, no more pushes per student than rules_v1, no quiet-hour sends.

## 8. Later, separately (not in this list)

- stage4 models live (calibration / fsrs / bandit / dropout): each needs its own advisor review after the nightly
  shows it beats the baseline; never by a switch here.
- Videos on: only after a new Arabic voice check, catalogs published + config "on" (NOTIF_RUNBOOK A7b).
