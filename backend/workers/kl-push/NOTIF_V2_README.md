# kl-push - Notifications V2 (server side), build notes (15 Dec 2026)

Contract: docs/claude/NOTIF_V2_DECISIONS.md (wins) + NOTIF_V2_DESIGN.md. SQL: backend/sql/151, 153, 155, 157.
NOTIF_V2_INTERFACE.md did not exist when this was built; the code follows the LIVE SQL files 153 / 155 / 157
(read 15 Dec), not only design section 7. Differences are listed below.

## Files
| file | what |
|---|---|
| entry.js | wrangler `main`: worker.js + `PushOutbox` (Durable Object) + `PushEvents` (named entrypoint for kl-challenge). Only file importing `cloudflare:workers` (node tests import the rest). |
| worker.js | cron every 5 min; old jobs (autopilot, SQL test pushes, push_batch) only on :00/:15/:30/:45 (`isQuarterTick`); mode read every run; `/test`, `/admin-test`, nightly streak close unchanged. |
| v2.js | the v2 run: config, plan (06:30 + hourly delta, paged 500 x 6 per run), broadcast mirror (R2 `v1/notif/active.json`), `notif_due` -> messages -> Outbox, 00:10 `notif_close_day`, 08:00 summary + daily checks. |
| planner.js | NotificationPlanner `rules_v1` (pure): planDay, chooseVariant, studyForm/studyMinute, nextBackoff, decideChallenge, NB times. |
| variants.json / variants.js | 38 variants (>= 3 per form, ar/fr/en, every ar/fr "NEEDS NATIVE CHECK"); validateCatalog = deploy-time check; routes; subjects join. |
| fcm.js | FCM v1 payloads (section 8, `*_v3`, chime, collapse key, TTL, PRIVATE for challenges), legacy 1.4.0 comeback payload, Google token, one send. |
| outbox.js | Durable Object PushOutbox: <= 40 sends per alarm, exact-ms alarms for Night Battle, TTL, 1 retry on temporary errors, ONE `notif_report` per flush (sent only after FCM OK), self-protection. |
| protect.js | auto-pause rules (fail rate > 20 % with >= 20 sends, > 3x expected daily, budget bug), alert texts with the runbook fix line, 08:00 summary text, daily checks. |
| events.js | `challengeFinished` for PushEvents -> `notif_event_commit` -> Outbox. |
| sb.js | service-key RPC + table read helpers. |

## Modes
- off: today's behaviour (push_batch every 15 min) + ONLY founder test rows (`notif_test_me`, SQL 155 "any mode").
  Without the OUTBOX binding (old deploy / old tests) nothing of v2 runs.
- shadow: old push_batch still sends; v2 plans + logs; SQL ends due rows 'skipped/shadow'; only tests are sent.
- on: v2 sends; push_batch is not called. Config read error -> the last mode the Outbox saw (never "off + on" mixed).

## Alignment with the SQL files (deviations from design section 7)
1. `notif_day_windows` intervals are [from, to) (end exclusive); the planner converts (`fromSql`).
2. `notif_plan_inputs(p_day, p_since, p_after, p_limit)` is paged (`next_after`) and carries `windows`, `cfg`,
   `bc` (broadcast ids per student), `legacy_off`; the Worker pages 6 x 500 per run and continues next run.
3. `notif_due` returns `{mode, sends, counts}`; sends have NO user id (`u`). So the Outbox budget check only runs
   when `u` is present (SQL `_notif_dispatch` enforces the budget anyway), and the Night Battle "opened the 10-min
   push" re-check at the exact start reads `kl_notif_sends` by sid (2 small reads). REQUEST to SQL: add `u` to each
   send (server only, never sent to FCM).
4. `notif_report(p_results)` = `{"results": [...], "dead": [...]}` and knows sent|failed|held|expired only: Outbox
   skips (no usable variant, NB start skipped) are reported `failed` with error `skip <reason>`. REQUEST to SQL
   (optional): accept `skipped` + `reason`.
5. Pausing a kind = SQL `notif_hold_kind(kind, why)` / `notif_release_kind(kind)` (app_config `notif_v2_held`), not
   the old `push_paused_kinds`. The Worker reads `notif_v2_held` every run and holds those kinds too (two locks).
6. Daily numbers = `notif_watch(p_day)` (no extra RPC). Dead-token spike = yesterday vs the day before (>= 50 and
   > 3x). Calendar gap = `calendar_last_day` within 60 days.
7. "In the lobby" (decision 6): SQL takes `p_ctx.nb_lobby` (uuids); kl-push cannot know who is in kl-live's lobby,
   so it sends none. Today only "opened the 10-min push" skips the start push. OPEN: kl-live could write the lobby
   list for kl-push, or the app sends an `opened` event for the nb_before sid when it enters the lobby.
8. `notif_test_me('study', 'comeback_q')` gives no `n_wrong` param -> no usable variant -> reported "skip
   no_variant". REQUEST to SQL: give `{"n_wrong": 7, "question_id": ...}` for that test form.
9. kl-challenge: the creator's account id was NOT in the challenge (only a salted hash). New challenges now keep
   `creator_uid` inside their Durable Object (never in an answer). Challenges made before the deploy send no push.

## Season time (decision 7)
`tools/autopilot/data/nb_schedule.json` `seasons`: 10 May - 15 Aug at 21:15. The founder said 15 May; the new
check (`day_sim.nb_season_problems`) FAILED for 14 May 2027 (Maghrib 19:51 + 30 covers the 20:20 push), so the
season starts 10 May. build_nb.py stops with "NIGHT BATTLE SEASON CHECK FAILED" and the daily check
(check_days.py) reports it; the planner also refuses NB pushes in quiet time and alerts (`nb_quiet`).

## Deploy order (founder yes at each step; nothing deployed by this build)
1. SQL 151 -> 153 -> 155 (RUN + TEST).
2. kl-push (this folder; adds DO migration v1 `PushOutbox`, R2 FILES + LIVE_PRIVATE, cron `*/5`). Mode stays off.
3. kl-challenge (service binding PUSH -> kl-push entrypoint PushEvents: kl-push must be deployed first).
4. kl-home (reads `v1/notif/active.json`; no new binding).
5. Runbook R2 (shadow, one day) -> lead checks the log -> 157 ON.
No new secret: Telegram uses the existing TELEGRAM_BOT_TOKEN + FOUNDER_CHAT_ID; FCM_SA, SUPABASE_SECRET_KEY as today.

## Tests
`node --test test/*.test.mjs` here (kl-push), in kl-challenge and in kl-home.
Day simulator: `node tools/autopilot/notif_day_sim.mjs` -> docs/claude/NOTIF_DAY_SIM.txt (exit 1 on a broken rule).
