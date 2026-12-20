**Nothing here runs before the advisor's OK.** One action per step, in this order.
- If a result is different from "You should see", STOP and send Claude that line.
- Never run a file with ROLLBACK in its name.

### Part 1: three small PRs (GitHub; each one is "Merge pull request" → "Confirm merge")

**Step 1.** Merge the legal pages: https://github.com/Broeshasha/kampus-site/pull/2
You should see: within a few minutes, `https://site.kampus-link.com/privacy` no longer mentions chats, AI
translation or the Kampus Store.

**Step 2.** Merge the autopilot fixes: https://github.com/Broeshasha/kampuslinkapp/pull/4
You should see: from the next daily check run, no more "daily check job failed" messages on Telegram. Claude checks
the next run for you. (The kl-push heartbeat line stays quiet until step 9.)

**Step 3.** Merge the nightly job file: https://github.com/Broeshasha/kampuslinkapp/pull/3
You should see: GitHub → Actions → a new item "Brain nightly (stage 4)" on the left.
Note: steps 2 and 3 only add files under `.github/` and `tools/autopilot/`. The website does not change.

**Step 4.** First nightly run, test only: Actions → "Brain nightly (stage 4)" → **Run workflow**, leave **dry run**
ticked → **Run workflow**. After about 2 minutes, open the run → step **Run the night**.
You should see: "DRY RUN" and numbers only (students, events, 4 models "shadow"). Send Claude a photo.

### Part 2: SQL (Supabase → SQL Editor → New query → paste the WHOLE file → Run)

**Step 5.** `175_BRAIN_NOTIF_STATS.sql` (only if the advisor said yes to 175).
You should see: `job_can_call = true | students_can_call = false | ready = true`

**Step 6.** New query: `176_TEST_BRAIN_NOTIF_STATS.sql`
You should see the red line: "BRAIN NOTIF STATS TEST: ALL 4 PASSED (rolled back on purpose)"

**Step 7.** New query: `181_AUTOPILOT_ALERT_RELEASE.sql` (advisor-approved exception to "no row deletes": it only lets kl-push remove TODAY's alert mark of one key)
You should see: `release_fn = true | students_blocked = true | ready = true`

**Step 8.** New query: `182_TEST_AUTOPILOT_ALERT_RELEASE.sql`
You should see the red line: "ALERT RELEASE TEST: ALL 4 PASSED (rolled back on purpose)"

### Part 3: the ONE kl-push deploy (PowerShell)

**Step 9.** Run these, one at a time:
```powershell
cd C:\kampuslink
git branch --show-current
git pull
cd backend\workers\kl-push
npx wrangler deploy --config wrangler.toml
```
The 2nd line (`git branch --show-current`) MUST print `feat/phase2-design` (where the kl-push code is). If it prints
anything else: STOP, run nothing more, send Claude what it printed.
You should see: `Uploaded kl-push`, then `Deployed kl-push triggers` with `*/5 * * * *` and `10 23 * * *`.
- If it names another Worker: STOP and send Claude the output.
- If it asks to do anything "on your behalf": answer **no**.

### Part 4: check (no action)

**Step 10.** The next morning at 08:00 (Algiers), Telegram gets the daily summary. It has one line "Notifications
V2 is OFF; the old system sends ... about N a day". Within 3 hours of step 9, the daily check says "kl-push alive".
Students see no change: the push switch stays `rules_v1`.

**Step 11.** The next night (03:10) the nightly job runs by itself, still as a dry run (it stays dry until the
advisor says "live"). Claude reads it on /founder/brain and in the Actions log.

### Not in this list (later, advisor only)
Every switch: `home_ranker`, `notif_planner`, `stage4_models`, brain mode, and the GitHub variable
`BRAIN_NIGHTLY_LIVE`.
Also later: PR #2 (.env), which needs the website build settings first.
