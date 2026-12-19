# Autopilot health check - 19 Dec 2026 (evening)

Diagnosis only. **Nothing was changed on production**: no deploy, no SQL run, no switch, no secret touched,
no Telegram message sent. This goes to the advisor first; fixes come after the advisor's OK.

Colours: GREEN = works. AMBER = works now, but a risk or not proven. RED = broken now.

## Short answer

- **RED 1 - The daily check job has failed every run since 4 Dec (about 7 times a day).** The check itself says
  "ALL READY", but the upload step after it crashes on a missing file. Result: you get about 7 false
  "The daily check job failed" Telegram messages a day, plus one false "the 09:00 check did not run" message
  from kl-push. Real alarms are now hidden in noise.
- **RED 2 - The 08:00 daily notifications summary is not sent at all.** kl-push only sends it when Notifications V2
  is in mode `shadow` or `on`. It has been `off` since the 16 Dec deploy (unless you changed it). So the daily
  summary and the daily V2 checks (prayer-times end, calendar gaps, dead phones, over-budget, Worker errors) are silent.
- AMBER: the GitHub key kl-push uses to start jobs (`GH_DISPATCH_TOKEN`) may expire soon (fine-grained tokens
  default to 30 days; made around 1-4 Dec). If it expires, nothing tells you.
- AMBER: nothing watches kl-push itself. If its cron stops, no alarm comes.
- AMBER: brain nightly job is written but cannot run yet (not on main, 3 secrets missing). Expected, not live yet.
- GREEN: Telegram channel posts (7/7 days complete), Night Battle build + arming (4 runs a day, all OK),
  Daily 5 / channels 60-day preparation (ready until 10 Feb 2027), Telegram bot + your chat id (proven: messages are
  delivered).

## 1. Everything that runs on its own

Times are Algiers time. "Dispatch" = kl-push starts the GitHub job itself every 15 min when due (GitHub's own
cron is a late backup: today it ran 6-10 hours late).

| Name | What it should do | Schedule | Last run | Last result | Last success | Owner file |
|---|---|---|---|---|---|---|
| kl-push cron (every 5 min) | Old reminder pushes (every 15 min), V2 notifications (mode off = founder test buttons only), autopilot | `*/5 * * * *` | 19 Dec 18:00 (proof: it started GitHub jobs on the hour all day) | running | today | backend/workers/kl-push/worker.js, v2.js, autopilot.js |
| kl-push nightly streak close | Close yesterday's streaks (SQL 77) | `10 23 * * *` UTC = 00:10 | not visible from here | unknown | unknown | worker.js `closeDay` |
| Autopilot dispatch | Start Telegram, Daily 5, check, Night Battle jobs on time | in kl-push, every 15 min | today | OK (jobs start at :00 sharp) | today | autopilot.js `dueDispatches` |
| Autopilot hourly watch | Check today's things, alert you once a day per problem | 06:00-22:59, hourly | today | sends a FALSE "check did not run" alert (see RED 1) | - | autopilot.js `findProblems` |
| Push spike breaker (old) | Pause a push kind above its cap, alert | each push run | - | never triggered as far as known | - | worker.js line 156 |
| Sign-up spike alert | Alert on a wave of guest sign-ups | every 15 min | today | no spike | - | autopilot.js `signupSpike`, SQL 133 |
| Sunday weekly summary | "Weekly summary" to you | Sunday 09:00 | 13 Dec (expected) | see SQL 180 | see SQL 180 | autopilot.js `summaryText` |
| 08:00 notifications summary | Yesterday's numbers + daily V2 checks | 08:00 daily | **never** | skipped (mode off) | never | v2.js line 351 |
| V2 auto-pause per kind | Hold a kind on too many fails / too many pushes / budget break | each V2 run | - | inactive (mode off: nothing sends) | - | protect.js, v2.js |
| GitHub: Autopilot daily check | Check tomorrow + day after, backups, upload check.json | dispatch 09:00-12:59 hourly + 15:00; cron 09:00, 15:00 | 19 Dec 18:56 | **failure** | **never** (all runs since 4 Dec failed) | .github/workflows/autopilot_check.yml |
| GitHub: Daily 5 picker (weekly prepare) | Daily 5 + channels 60 days ahead | Sunday 04:00 (dispatch) + cron | 13 Dec | success | 13 Dec | .github/workflows/daily5.yml |
| GitHub: Night Battle games | Build 60 days, arm next 36 h | 05:00 + 13:00 (dispatch) + cron | 19 Dec 18:30 | success | 19 Dec | .github/workflows/night_battle.yml |
| GitHub: Telegram daily posts | Poll 13:00, card 20:00, solution 21:30 | every 15 min 06:00-21:59 | 19 Dec | success (about 64 runs a day) | 19 Dec | .github/workflows/telegram_daily.yml |
| GitHub: Brain nightly | Nightly brain models | cron 02:10 UTC | never | cannot run (file not on main) | never | .github/workflows/brain_nightly.yml |
| GitHub: deploy jobs (kl-push, kl-home, kl-challenge, kl-channels, kl-live, Flutter tests) | Run only by hand | manual | kl-push 16 Dec | success | - | .github/workflows/*-deploy.yml |
| pg_cron `purge-client-ops` | Clean old client ops | 03:17 UTC daily | run SQL 180 | ? | ? | SQL 44 |
| pg_cron `notif-retention` | Delete V2 logs older than 90 days | 02:40 UTC daily | run SQL 180 | ? | ? | SQL 153 |
| pg_cron `bump-academic-years-august` | Yearly school-year change | August | run SQL 180 | ? | ? | older SQL |
| kl-live | Weekly rollover | no cron (first request of the week) | - | - | - | backend/workers/kl-live |
| Other repos | kampuslink-content: no workflows. fhemt-video-factory: only "Voice bake-off" (manual). kampus-site: none. | - | - | - | - | - |

## 2. Each item: really running?

### RED 1 - Daily check job always fails (false alarms, 7 a day)
- **What's wrong:** in `autopilot_check.yml`, the upload step lists `_check/v1/home/config.json` by name. That file
  only exists when the Home config was broken and a backup was made. On a normal day it is missing, and the upload
  crashes (`The file "_check/v1/home/config.json" does not exist`). Proof: run of 19 Dec 17:56 UTC - check says
  "ALL READY", upload fails, then "alert: sent".
- **Knock-on effects:** (a) `check.json` never reaches the CDN (it is 404), so kl-push thinks the check never ran and
  starts it again every hour 09:00-12:59 and at 15:00 -> 5 extra runs a day, each sending you an alert;
  (b) after 13:00 kl-push also sends "The 09:00 check of the coming days did not pass (it did not run)";
  (c) since all of this is false, a REAL problem would look the same as the daily noise.
- **Good news:** the real check passes every day (content for tomorrow and the day after is ready), and backup
  files for broken days are uploaded BEFORE the crash, so students are not affected.
- **Proposed fix:** one line in the upload loop: skip a file that does not exist (`[ -f "$f" ] || continue`).
  Commit to the branch, then to main (GitHub runs schedules only from main) after the advisor's OK.
- **Risk:** very low (workflow file only, no app, no database).
- **Founder action:** none, except saying yes to the merge of this one workflow file into main.
- **Better alerts (proposal):** the GitHub alert text says "It is restarted every hour. Nothing to do unless you get
  this again tomorrow." - you got it for 15 days. Proposal: GitHub-side alerts also go through "once a day per
  problem" (like kl-push), so one failure = one message a day.

### RED 2 - No 08:00 daily summary
- **What's wrong:** v2.js runs the 08:00 summary only `if (!off ...)`. Mode has been `off` since the 16 Dec deploy
  (planned: shadow day, phone proof, then ON). So the daily summary AND the daily checks inside it never run.
  The old Sunday 09:00 weekly summary still runs.
- **Why it matters:** RUNBOOK says "08:00 every day ... Nothing to do" - you may think silence means all fine.
  The prayer-times end / calendar gap / Worker-errors alerts only live there.
- **Proposed fix (two options for the advisor):** (A) keep it until the V2 shadow day (no change; the RUNBOOK gets a
  line "no 08:00 summary while mode is off"); or (B) small kl-push change: send the summary + daily checks in every
  mode (in off mode with the old-push numbers). B needs a kl-push deploy (founder yes).
- **Risk:** A none. B low (summary only; no push to students).
- **Founder action:** run SQL 180 so we know the real mode and whether any summary was ever sent.

### AMBER 1 - GH_DISPATCH_TOKEN may expire (silent)
- kl-push uses it to start all GitHub jobs on time. It is a fine-grained GitHub token (made around 1-4 Dec). These
  have an end date (default 30 days -> around 31 Dec - 3 Jan). When it ends, kl-push cannot start jobs and **no alert
  is sent** (a failed start is only logged). GitHub's own cron is 6-10 hours late, so the 13:00 poll and the
  20:00 card would often be missed (the Telegram "not posted" alerts would then come).
- **Founder steps (2 min, no secret shown):** open github.com > your photo > Settings > Developer settings >
  Personal access tokens > Fine-grained tokens. Find the token for kl-push (Actions, repo kampuslinkapp). Tell Claude
  only its **Expires** date. If it ends before February: click it > Regenerate > choose 1 year (or "No expiration"
  if offered) > copy, then in PowerShell in `C:\kampuslink\backend\workers\kl-push` run
  `wrangler secret put GH_DISPATCH_TOKEN --config wrangler.toml` and paste it there (never in chat).
- **Proposed fix:** kl-push alerts once a day when a job start fails ("github 401" = token dead).

### AMBER 2 - Nobody watches kl-push (no "dead man's switch")
- If the kl-push cron stops (deploy mistake, Cloudflare problem, Worker error at start), every alert from kl-push
  stops too and **silence looks like "all good"**. Only GitHub-side failures would still alert.
- **Proposed fix:** the daily GitHub check (once RED 1 is fixed) also reads the newest row of
  `kl_autopilot_alerts` / a small kl-push heartbeat file on R2 and alerts if kl-push was silent for more than
  2 hours. Low risk, no app change.

### AMBER 3 - A kl-push alert can be lost
- `alertOnce` first writes "sent today" in Supabase, then calls Telegram. If Telegram fails at that moment, the
  alert is marked sent and never retried that day. **Proposed fix:** write the row only after Telegram answers OK.
  Low risk; needs a kl-push deploy.

### AMBER 4 - Brain nightly cannot run yet (expected)
- `brain_nightly.yml` exists only on feat/phase2-design; GitHub runs schedules only from main. Its secrets
  `SUPABASE_SECRET_KEY`, `BRAIN_R2_ACCESS_KEY_ID`, `BRAIN_R2_SECRET` are not in GitHub yet (only `BRAIN_ID_KEY`).
  This matches the plan (FOUNDER_BRAIN_STEPS.md, after the advisor). Not a bug; listed so nobody thinks it runs.

### AMBER 5 - Not provable from this laptop
- Wrangler cannot reach the Cloudflare API from this laptop ("fetch failed", known since 16 Dec), so Worker
  deployments, cron history and logs were not read. The nightly streak close (00:10) is not proven.
- **Founder steps:** Cloudflare > Workers & Pages > kl-push > Settings > Trigger events: two crons
  (`*/5 * * * *`, `10 23 * * *`). Then kl-push > Logs (or "Cron events"): any red runs in the last 7 days? Tell
  Claude yes/no and the time. Also: Workers & Pages > Overview - which other Workers have crons (the free plan
  allows 5; kl-live says they are all used, but only 2 are ours in this repo). Do NOT change Kampus Store workers.

### AMBER 6 - Keys
- Supabase legacy keys are still ON (plan: turn off at the very end, mid-Jan). The code on main already handles
  the new keys (cb895b8, 4d8afad are on main). **Before** the legacy keys are turned off: GitHub secret
  `SUPABASE_ANON_KEY` must hold the publishable key and kl-push / kl-live must hold `SUPABASE_SECRET_KEY`
  (KEY_MIGRATION.md steps 3-5). If the order is wrong, Daily 5, the check, Night Battle and Telegram posts all stop.
- Cloudflare API token (GitHub secret, from 19 Aug) works today (uploads succeed). Its end date is unknown:
  Cloudflare > My Profile > API Tokens shows it; tell Claude the date only.
- Telegram bot token + FOUNDER_CHAT_ID: GREEN (GitHub logs say "alert: sent" today).

### GREEN items (checked today)
- Telegram channel posts: poll + card + solution on all of 13-18 Dec; 19 Dec poll + card done (21:30 solution later).
- Night Battle: build + arm 4 times a day, all success; games for 19 and 20 Dec armed; switch ON in main.
- Preparation horizon: Daily 5 for se / m / mtm ready until 10 Feb 2027 (53 days; kl-push restarts the job when it
  drops under 50). Night Battle index until 16 Feb 2027. Next weekly run: Sunday 20 Dec 04:00.
- kl-push dispatch works (GitHub jobs start at :00 on the hour).

## 3. Alarms: what triggers each one, does it reach you?

| Alarm | Trigger | Reaches you? |
|---|---|---|
| GitHub job failed (check / Daily 5 / Night Battle / Telegram / brain) | a step of that job fails | YES (proven: "alert: sent"). No once-a-day limit: the check sends ~7 a day (RED 1). |
| Backup content used | check found a broken day and put backup | YES path proven (same script). Never needed so far. |
| "check did not pass / did not run" | after 13:00 no OK check.json | YES, but FALSE every day (RED 1). |
| Horizon short | content ready less than 30 days ahead | would reach you; not triggered (53 days). |
| Daily 5 file missing for a stream | today's file 404 | would reach you; not triggered. |
| Telegram poll / card / solution not posted | after 14:00 / 21:00 / 22:00 | would reach you; not triggered. |
| No reminder push today | after 21:00, 0 pushes (usual 5+) | would reach you; not triggered. |
| kl-home down | Home answers not 200/401 | would reach you; not triggered. |
| Sign-up spike | guest sign-ups far above usual | would reach you; not triggered. |
| Old push spike (paused kind) | too many of one kind in one run | would reach you. The fix line (release the kind) is NOT in the RUNBOOK. |
| V2 alerts (fail rate, 3x pushes, budget, NB quiet time, bad mode, prayer end, calendar gap, dead phones, Worker errors) | see RUNBOOK | NO while mode is off (except "bad mode"). |
| kl-push itself dead | - | NO alarm exists (AMBER 2). |
| Dispatch token dead | - | NO alarm exists (AMBER 1). |

No Telegram test message was sent: GitHub logs already prove the bot + chat id deliver today. If the advisor wants
the kl-push path proven too, SQL 180 shows every alert kl-push tried in the last 14 days; you compare with your
Telegram chat.

## 4. What you run (read only)

`backend/sql/180_CHECK_AUTOPILOT_HEALTH.sql` - READ ONLY, changes nothing. Supabase > SQL editor > New query >
paste the whole file > Run > Copy the result > send to Claude. It shows: every pg_cron job with last run, last
success and failures in 7 days; the alerts kl-push tried each day for 14 days (is `notif_summary` there? is
`summary:week` there on Sundays?); the notifications mode and paused kinds; push counts per day; brain nightly.
Tested on a throw-away local Postgres (empty database and filled database: both OK).

## 5. NOTIF_RUNBOOK.md after Claude Max ends - what is missing

Today it covers only Notifications V2 (R1-R10 + V2 alerts). It must also cover:
1. Every GitHub job alert ("The daily check job failed", "Night Battle job failed", "weekly preparation job",
   "Telegram channel run failed", "brain nightly job failed"): meaning + how to re-run by hand
   (GitHub > Actions > the job > Run workflow > Run) + when to worry (2 days in a row).
2. Every kl-push autopilot alert (horizon short, check did not pass, Daily 5 missing, Telegram not posted, no pushes
   today, kl-home down, sign-up spike, old push spike) with the exact line to resume an old paused kind
   (`app_config push_paused_kinds`) - this line is missing today.
3. "No message at all for 2 days" = the watcher is dead: what to check (Cloudflare kl-push Logs, GitHub Actions page).
4. The 08:00 summary exists only when mode is shadow/on (today's RUNBOOK says "every day").
5. Keys and their end dates: GH_DISPATCH_TOKEN, Cloudflare API token, Telegram bot, Supabase keys (order of the
   legacy switch-off). Where each lives and how to renew it (founder types it; `wrangler secret put` / GitHub >
   Settings > Secrets).
6. Website rollback warning: in Cloudflare kampuslinkapp > Deployments never pick "previous version" (branch
   previews are in that list); pick the version id written in STATE.md.
7. Night Battle switch off (one line in nb_schedule.json + job run) and kl-live emergency stop.
8. Brain: how to switch it off (brain mode) once the nightly job is live.
9. How to run SQL 180 (health check) and what "good" looks like.

## Fix list for the advisor (nothing done yet)

| # | Fix | Where | Risk | Needs from founder |
|---|---|---|---|---|
| 1 | Skip missing files in the check upload | autopilot_check.yml (merge to main) | very low | yes to merge |
| 2 | GitHub alerts once a day per problem | tools/autopilot/alert.py | low | yes to merge |
| 3 | 08:00 summary in every mode (option B) or RUNBOOK line (option A) | v2.js or RUNBOOK | low | yes + kl-push deploy (B) |
| 4 | Alert when a dispatch fails (token dead) | autopilot.js | low | kl-push deploy |
| 5 | kl-push heartbeat watched by the daily check | autopilot_check.yml + kl-push | low | merge + deploy |
| 6 | alertOnce: mark sent only after Telegram OK | autopilot.js (+ SQL 113 small change) | low | deploy (+ SQL) |
| 7 | RUNBOOK additions (section 5) | docs only | none | read it |
| - | Check token end dates, Cloudflare cron list, run SQL 180 | founder steps above | none | 10 min |
