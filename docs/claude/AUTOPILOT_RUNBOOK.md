# Runbook: the autopilot that keeps the database small

For the founder. No programming needed. **When in doubt: do nothing.** The autopilot stops itself when something is odd, and a stopped autopilot harms nobody: the database only grows a little.

Status 26 Dec 2026: built, everything OFF. Not live yet.

## 1. Your written OK (word for word)

> "I approve the automatic slimming autopilot: it may replace lesson drawings and texts in Supabase with links to Cloudflare, one module per night, only when 90 %+ of active students are on build 22+, the nightly backup succeeded and every check passed. No rows deleted."

> "I approve the autopilot's monthly archive-then-remove of raw answers, events and logs older than their keep time, and of unused content leftovers, only after the archive is checked; never accounts or current student state."

**Not approved:** deleting the R2 files of deleted notes or accounts. The switch `social_file_delete` stays OFF.

## 2. Stop everything (one line)

Supabase > SQL Editor > paste > Run:

```sql
update public.app_config set value = 'false'::jsonb where key = 'slim_autopilot';
```
It works at once, also in the middle of a run. To start again: the same line with `'true'`. The backup is not touched by this line.

## 3. What runs, where, what it costs

| Job | Where | When (Algiers) | Use per month |
|---|---|---|---|
| Database backup | GitHub, "Database backup (private)" | 02:40 | about 100-250 minutes. Free: the project is public |
| Autopilot | GitHub, "Database autopilot" | 04:50 | about 60-100 minutes. Free: the project is public |
| Watcher (morning report, alarms, starts forgotten jobs) | Cloudflare, `kl-push` | all day; jobs checked at 04:15 and 06:15 | about 300 extra requests of 3,000,000 free |
| Files | Cloudflare R2, private folder `kl-db-backup` | | a few thousand writes of 1,000,000 free |

GitHub can start jobs late, sometimes hours late. That is normal.

## 4. The skills and their switches

All switches are lines in `app_config`. A skill works only when `slim_autopilot` AND its own switch are `true`.

| Switch | What it does | Keep time |
|---|---|---|
| `slim_lessons` (A) | drawings and long texts of lessons move to Cloudflare, a link stays | one module a night |
| `slim_old_v1` (B) | the same for old V1 copies | one module a night |
| `slim_leftovers` (C) | unused lessons, drafts, pictures: archive, then remove | |
| `slim_raw` (D) | old answers: archive without names or ids, then remove | 90 days; 35 days when the database is above 350 MB |
| `slim_logs` (E) | old logs: archive, then remove | push logs 90 days, app version log 31 days |
| `slim_brain` (F) | nothing to do today (there is no old Brain detail in the database). It only watches | |

Only whole months are removed, so a row can be up to a month older than its keep time.

Switch one skill on (example D). Only after the advisor has read 7 night reports:
```sql
update public.app_config set value = 'true'::jsonb where key in ('slim_autopilot', 'slim_raw');
```
Do not switch `auto_delete_logs` (SQL 244) on. If it is on, skill E leaves the notification log and the app version log alone.

## 5. The morning report (08:00)

| Line | Meaning | What to do |
|---|---|---|
| `Database: 210 MB of 500 (42%)` | size now | nothing below 70 % |
| `Size forecast: 400 MB in about 38 weeks` | at the speed of the last 4 weeks | below 8 weeks: read section 9 |
| `Size forecast: forecast after 14 days` | it still collects numbers | nothing |
| `Free space inside tables: ...` | empty room that new rows will use | nothing. To give it back: section 9 |
| `Autopilot: report only, last run OK, 3 units would go` | switches are off; it only says what it would do | nothing |
| `Autopilot: on (2 skills), last run OK, 5 units done` | it worked | nothing |
| `STOPPED until you clear it: slim_raw` | a check failed | section 6, "A skill stopped itself" |
| `Database backup: OK` | last night's backup is good | nothing |

## 6. Every alarm message, and what to do

| Message starts with | Meaning | What to do |
|---|---|---|
| **`... STOPPED itself: ...`** (A skill stopped itself) | A check failed. Nothing was lost; that skill stays off. | Nothing is urgent. If the reason is unclear, leave it off for good: that is safe. To let it try again: `select public.slim_clear('slim_raw');` (the name of the skill). If it stops again, leave it off. |
| **`... broke off tonight`** | Supabase, Cloudflare or the network did not answer. | Nothing. It goes on the next night. 3 nights in a row: look at status.supabase.com and cloudflarestatus.com |
| **`The autopilot did nothing tonight: there is no good backup`** | It never works without a fresh backup. | See "No good backup" |
| **`... the next unit is bigger than the night limit`** (Night limit too small) | One day has more rows than it may move in one night. | Double the limit: `update public.kl_slim_skills set max_rows = max_rows * 2, max_mb = max_mb * 2 where skill = 'slim_raw';` |
| **`The database autopilot could not run`** (The autopilot cannot run) | A key, the bucket check or the connection failed. | Nothing for 2 days. 3 days in a row: section 8, "Keys" |
| **`The database autopilot has had no good run for ... hours`** (No good run for 36 hours) | The job did not run or did not finish. | GitHub > Actions > "Database autopilot" > Run workflow > mode `night`. Red again: open the run, read the last lines |
| **`No good database backup for ... hours`** or **`The database backup or its restore test failed`** (No good backup) | The nightly copy failed. | GitHub > Actions > "Database backup (private)" > Run workflow > mode `backup`. Red again: section 8, "Keys" |
| **`Database backup: ...`** | Something to know about data use. | Nothing |
| **`The Supabase database is ... MB`** | 70 % or more of the plan. | Section 9 |
| **`Cloudflare is near a free limit`** (Cloudflare near a limit) | 70 % or more of a free limit. | Look at it for 2-3 days. If it stays: Cloudflare Workers Paid plan (see their price page) |
| **`kl-push has been silent for ... hours`** (kl-push is silent) | The Cloudflare helper does not run: no reminders, no report. | Cloudflare > Workers > kl-push > Deployments: roll back to the version before. Check that the account has no unpaid bill |
| **`The GitHub key GH_DISPATCH_TOKEN ends in ... days`** | see "Keys" | renew it |
| **`The Cloudflare key in GitHub ... ends in / does not work`** | see "Keys" | renew it |
| **`GitHub switched jobs off ...`** (GitHub switched a job off) | GitHub stops timed jobs when a project is quiet for 60 days. `kl-push` normally switches them on again by itself; this time it could not. | GitHub > Actions > open each named job > "Enable workflow" |
| **`kl-push could not start GitHub jobs`** | the GitHub key ended or has not enough rights | "Keys", first line |

Messages come at most once a day for the same problem.

## 7. Undo, and check the backup

**What was done?**
```sql
select skill, unit, state, rows_n, changed_at from public.kl_slim_steps order by id desc limit 50;
```

**Undo one unit:** GitHub > Actions > "Database autopilot" > Run workflow > mode `undo`, `skill` = for example `slim_raw`, `unit` = exactly the text from the list. It works with all switches off. The autopilot never touches an undone unit again.

- A, B, C: possible as long as the archive exists (it is kept for good).
- **D and E: only for about 14 days.** The archive has no student id and no exact time, on purpose. The exact rows are only in the nightly backups. After that the undo refuses and changes nothing.

**Check the backup:** every Sunday the newest backup is restored on a throw-away computer and compared. By hand: GitHub > Actions > "Database backup (private)" > Run workflow > mode `restore-test`. Good = last line `RESTORE TEST: PASSED`.

**Full rehearsal** (restore, work, undo, compare; it never touches Supabase): "Database autopilot" > mode `rehearsal`. Good = `REHEARSAL: PASSED, identical`.

## 8. Keys (what can end)

Write the end dates here when you make a key. Best choice: **no end date**, if the page offers it.

| Key | Where it is used | If it ends | Warning before? | Renew |
|---|---|---|---|---|
| `GH_DISPATCH_TOKEN` | kl-push starts the GitHub jobs | jobs run only on GitHub's own late clock; nobody switches jobs on again after 60 quiet days | yes, if GitHub sends the date; else on the first day it fails | GitHub > Settings > Developer settings > Fine-grained tokens (right: Actions, read and write). Then in `backend/workers/kl-push`: `wrangler secret put GH_DISPATCH_TOKEN` |
| `CLOUDFLARE_API_TOKEN` | GitHub: Daily 5 files, backup's "bucket is private" check, autopilot | no backup, no autopilot, no new Daily 5 files | yes, from 21 days before (when it has an end date) | Cloudflare > My Profile > API Tokens; then GitHub > repo Settings > Secrets > Actions |
| `BACKUP_R2_ACCESS_KEY_ID` + `BACKUP_R2_SECRET` | backup and archive files | no backup, no autopilot | **no**: look in Cloudflare > R2 > Manage API tokens | make a new one for bucket `kl-db-backup` only, then the two GitHub secrets |
| `BRAIN_R2_...`, `VIDEO_R2_...` | Brain job, posting job | those jobs stop | no | same way |
| `BACKUP_DB_PASSWORD` | backup and autopilot read the database | no backup, no autopilot | has no end date | |
| `SUPABASE_SECRET_KEY` | other jobs, kl-push | those stop | has no end date | |
| `BACKUP_PASSPHRASE` | opens every backup and the archive | **lost = every backup and the archive are lost** | has no end date | never change it. Keep it on paper in 2 places |
| `CF_ANALYTICS_TOKEN` | the Cloudflare line of the report | only that line is missing | no | Cloudflare > API Tokens |
| Telegram bot | all messages | **silence** | no. No 08:00 report for 2 days = something is wrong | BotFather |
| Domain `kampus-link.com` | all lesson files and the site | **the app loses its lessons** | e-mail of the seller | keep automatic renewal and a working card |

Never paste a key into a chat, a file or a message.

**Things that change by themselves:** the backup asks Supabase for its Postgres version and installs the same one. After a big Supabase upgrade ("Postgres 18"): run `restore-test`, then `rehearsal`, by hand once.

## 9. The database comes near 500 MB

1. **Above 350 MB** the old answers go after 35 days instead of 90, by itself (when skill D is on).
2. **Give back free room**, at night, one table at a time, alone in the SQL Editor (one line only). It blocks this table for some seconds up to a few minutes and needs free room for a copy:
   ```sql
   vacuum full public.learn_lesson_i18n;
   ```
   Use the table names from "Free space inside tables". This is needed after skill A or B: moving texts out makes room inside, but the number in the report falls only after this line. If the editor answers "cannot run inside a transaction block", skip this step.
3. **Pay Supabase.** Pro plan: **from $25 a month** (price page read on 26 Dec 2026). It has 8 GB of disk (then $0.125 per GB), 250 GB of data out (then $0.09 per GB), a daily backup kept 7 days, and no pause. A spend cap is on by default. Supabase > Organization > Billing > Change plan. Nothing in the app changes. Afterwards tell kl-push the new limit: variable `SUPABASE_DB_MB` = `8000`.

Do this before 480 MB. Above 500 MB Supabase can restrict the project, and then the app has problems for every student.

## 10. Go-live list (for the lead)

1. SQL 242 to 249 (RUN, then TEST), in order; part 2 (250-259) when ready.
2. `privacy.html`: add the text about backups and the archive (`DB_HOT_COLD_PLAN.md`, "Privacy text"; fr and ar need a native check) **before** D or E is switched on.
3. Code on `main` or a protected tag `autopilot-v1` (Settings > Rules > tag rule: nobody may move or delete it). Set `BACKUP_CODE_REF` and `SLIM_CODE_REF` to it. Not a branch: a deleted branch stops every backup.
4. Deploy kl-push.
5. By hand, all green: `rehearsal`, `report`, `night` (all switches off). Then repo variable `SLIM_LIVE = true`.
6. At least 7 nights of reports, read by the advisor. Then one skill at a time, one week apart.
