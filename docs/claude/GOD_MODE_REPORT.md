# EAGLE EYE: report (Phase 1 + Phase 1.5), 21 Dec 2026

Branch `feat/phase2-design`. **Nothing is on production**: no SQL run, no deploy, no switch changed, no release build.
The app part ships with build **+21**. The founder runs the SQL only after the advisor's OK.

## What it is
One founder-only page that shows all of Fhemt: `/founder/god` (phone: Me > Founder tools > "Eagle Eye (founder)";
web: kampus-link.com/#/founder/god after the next merge). Plain-English runbook: `docs/claude/EAGLE_EYE_GUIDE.md`.

## Phase 1: what was built
| Part | Where |
|---|---|
| 5 tiles with arrows vs last week (new today, active today, active this week, came back D7, system) | `god_today()` (live, 5-min cache) |
| Growth: sign-ups/day 30/90 by stream, active/day, D1/D7/D30 by sign-up week, versions, Play installs (typed weekly) | `god_days()` + `god_set_manual()` |
| Learning: plans started/finished, success %, skills solid/week, top 10 struggle chapters, placement, "Get ready" | daily row + app counters |
| Content: reports/day, top 10 reported, top 10 wrong questions, modules live in V2 | daily row |
| Notifications 7 days per kind: sent / opened / studied in 2 h / failed, paused kinds | daily row |
| Features: Daily 5, Night Battle players, challenges, Reels cards | daily row + app counters |
| System health green/amber/red + "what to do": kl-push heartbeat, brain nightly (+undo), autopilot check, Telegram, NB job, Daily 5 horizon, DB size vs 500 MB, notif failures, God job, alerts (last 20); R2 + Modal shown grey (not readable) | `god_system()` + public CDN files |
| Switches: content_v2 %, brain mode, home_ranker, notif_planner, stage4 (all_shadow only), notif_v2 (+nb_server_reminder), Play rollout %; videos read-only | `god_switches()` / `god_set_switch()` |
| "Are you sure?" sheet: what happens + the way back; YES typed for notif_v2, brain, content % | `god_switch_sheet.dart` |
| Audit: every switch change, every Play installs save, every journey change | `god_switch_audit` |
| Daily heavy compute (one jsonb row per day) | `god_compute_day()` + GitHub job `god_daily.yml` (02:50 UTC) + "Compute now" button (max 1 per 10 min) |
| Offline + cheap: each card loads alone with "Try again", saved copies with their date | `GodCache` (this phone only, wiped on not_admin) |
| App counters (once a day, whitelisted, totals only on the server) | `app_seen()` + `lib/data/god/app_seen.dart` |

### Privacy (users are minors)
Totals only. Any count 1-9 leaves the server as "<10" (`_god_k`), a % of fewer than 10 is null (`_god_pct`). Every
admin function starts with `_god_guard()`; the SQL tests prove a student AND anon get `not_admin`, and the app test proves
a student sees "This page is not available." with no call made. No ids, names, usernames, wilaya.

## Phase 1.5: Building Fhemt (journey) + decision log
- Page `/founder/god/journey` (link at the bottom of Eagle Eye): journey on/off, the key (typed by the founder, only its
  sha256 is stored), founder Telegram chat id, public ticks per number/section (default: nothing public), milestones
  (founder thresholds, "reached" set by finished weeks), decision log (question, options, choice, why, metric to check,
  "what happened", public).
- Marketing agent contract (PR #5, `docs/marketing/FOUNDER_STEPS.md` step E): `god_journey_public(p_key)`,
  `god_decision_propose(p_key, p_week, p_questions)` -> `{"ok":true,"ids":[...]}`, `god_decision_answer(p_key, p_id,
  p_option, p_from_id)`. Off -> `{"ok":false,"error":"off"}`. Option B: the job polls Telegram (no webhook).
- Rules kept: only ticked numbers; finished weeks only (honest, bad weeks too); "<10" stays text; problems fixed use fixed
  safe titles (no security details); switch changes use plain titles; no costs, no brain internals. The Telegram buttons
  only write the decision log, never anything in the app. "What happened" is filled by the founder, or automatically 14+
  days after the choice when a metric was picked (before -> after).

## v2 after the advisor review (21 Dec, evening)
Bundle: `docs/claude/ADVISOR_BUNDLE_GOD_MODE_V2.md` (what changed, findings, run order for "184 already run" or not).
- 184/185 approved, unchanged and ALREADY RUN on production (founder, 21 Dec; 185 ALL 5 PASSED). **190** (new): `app_seen` caps a counter before the int cast (1e20 -> 999, -5 -> 0).
- 186: notif_planner values rules_v1 / shadow / brain_v1 (back = shadow, the production value). Reports read only
  `content_reports`, content kinds only, reason only from the fixed list, never the note. **v1 read `public.reports`
  (reports about people and chat) by mistake**; the new 187 T12 proves that no longer happens.
- 188: the 3 journey functions are service_role only (the marketing job uses SUPABASE_SECRET_KEY); key + chat id
  stay as a second lock. 189 T1 updated.
- Account delete: the 03 `delete_my_account` deletes the profile, so kl_app_seen goes by cascade (local proof). No 191.
- 192 (read-only) for the founder: live report kinds/reasons + delete_my_account md5 + cascade.
- Privacy page: kampus-site draft PR #5 (do not merge yet). Play Data safety: `docs/claude/PLAY_DATA_SAFETY_21.md`.
- Runner 184 -> 190: 185 5/5, 187 12/12, 189 10/10, 190 3/3; 1.4.0 fingerprint, 74 old functions and switch values
  IDENTICAL after every step.
- App: switch text for "shadow" + a widget test.

## SQL bundle (advisor, v1; v2 above replaces 186-189): `docs/claude/ADVISOR_BUNDLE_GOD_MODE.md`
| Step | RUN | TEST (expected last line) | Rollback (advisor only) |
|---|---|---|---|
| 1 | 184_GOD_MODE_SCHEMA | 185: GOD SCHEMA TEST: ALL 5 PASSED | 184_ROLLBACK |
| 2 | 186_GOD_MODE_FUNCTIONS | 187: GOD FUNCTIONS TEST: ALL 10 PASSED | 186_ROLLBACK |
| 3 | 188_GOD_JOURNEY | 189: GOD JOURNEY TEST: ALL 10 PASSED | 188_ROLLBACK |

Local proof: `backend/sql/local_test/run_184.sh` (shim + demo data). For each step: TEST fails before RUN, RUN x2,
TEST x2, ROLLBACK x2, TEST fails, RUN, TEST. After every step the 1.4.0 fingerprint, md5 + grants of 74 old functions and
the live switch values are IDENTICAL. 186 without 184 STOPs. Demo output: `backend/sql/local_test/god_demo.json`.

## Tests
- `test/god/god_values_test.dart`: "<10" rule, sums with "+", trends, versions, Monday, system levels, YES + whitelist.
- `test/god/god_load_test.dart`: offline copies with date, 5-min window, not_admin wipes the copies, API args, app counters.
- `test/god/god_page_test.dart`: student sees nothing (no call), admin tiles + "<10" + every card, one slow source with
  Try again, offline saved copies, switch sheet (YES, refusals, audit), journey page (ticks, key rules).
- Results 21 Dec: test/god 36/36 pass; screenshots 11/11; the 16 older test files touching the hooked screens 125/125 pass;
  flutter analyze clean on all touched files (one old info in skill_map_page.dart, not mine).
- `tools/god/test_god_daily.py` (5). Goldens: `test_screens/god_shots_test.dart` -> `docs/claude/screens_god/`.

## Screenshots (demo data): `docs/claude/screens_god/`
phone_all, laptop_all, one per section, phone_switch_sheet, phone_journey.

## Founder steps (in order, only after the advisor's OK)
1. Send `docs/claude/ADVISOR_BUNDLE_GOD_MODE.md` to the advisor.
2. After OK: Supabase > SQL editor: run 184, then 185; 186, then 187; 188, then 189. Send the 3 TEST lines.
3. Build +21 (when you ask). Phone: Me > Founder tools > Eagle Eye. Press "Compute now" once. Check the 5 tiles.
4. After the merge to main: GitHub job "Eagle Eye daily numbers" runs each night (needs secrets SUPABASE_URL +
   SUPABASE_SECRET_KEY, already used by the brain nightly).
5. Journey (when you want): Eagle Eye > Journey + decisions: type the key (the same you type as JOURNEY_KEY in GitHub for
   the marketing agent), your chat id, tick what may be public, then switch it on.

## Honest limits
- R2 size and Modal spend are not readable from the app: shown grey with where to look.
- Versions, plans, placement, "Get ready", Reels, challenges: counted only from build +21; 1.4.0 and +20 = "Older app".
- "Skills solid" counts the session recap notes. Challenges are not in Supabase: they come from app counters.
- CDN checks on the web depend on CORS (grey when not readable, never red).
- Supabase default privileges give service_role execute on god_* (the guard still refuses non-admins).
- Arabic/French: the page is English only (founder tool). Nothing NEEDS NATIVE CHECK.

## Left for Phase 2
- Marketing card (posts, clicks, installs per channel) from the marketing agent's data.
- Weekly "3 decisions" note: the Monday questions already flow (1.5); a weekly summary note is still to do.
- Public investor page (reads `god_journey_public` with the off switch).
