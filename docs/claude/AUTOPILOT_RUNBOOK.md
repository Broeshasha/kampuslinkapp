# Runbook: the autopilot that keeps the database small

For the founder. No programming needed. **When in doubt: do nothing.** The autopilot stops itself when something is odd, and a stopped autopilot harms nobody: the database only grows a little.

Status 26 Dec 2026: built, everything OFF. Not live yet (section 11 = what is NOT done).

## 1. Your written OK (word for word)

> "I approve the automatic slimming autopilot: it may replace lesson drawings and texts in Supabase with links to Cloudflare, one module per night, only when 90 %+ of active students are on build 22+, the nightly backup succeeded and every check passed. No rows deleted."

> "I approve the autopilot's monthly archive-then-remove of raw answers, events and logs older than their keep time, and of unused content leftovers, only after the archive is checked; never accounts or current student state."

> "I approve the automatic deletion of the push log after 90 days and the daily app-version log after 60 days."

This third OK is the older, simple delete (SQL 244, switch `auto_delete_logs`). It has no archive. While it is ON, skill E leaves these two logs alone (`kl_notif_sends`, `kl_app_seen`): never two at once. The privacy text says "up to 60 days" for the daily counts and the app version.

Accepted: an archived row can be put back exactly for about 14 days only (from the nightly backups).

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
| `slim_logs` (E) | old logs: archive, then remove | push logs 90 days. The notification log and the app version log only when `auto_delete_logs` is off |
| `slim_brain` (F) | nothing to do today (there is no old Brain detail in the database). It only watches | |

Only whole months are removed, so a row can be up to a month older than its keep time.

**Two things you may notice, both normal:**
- **Announcements (founder screen):** when skill E is on, an announcement older than about 90 days shows 0 planned, 0 sent, 0 failed, 0 opened. Its text stays. The daily totals of all announcements together stay in `kl_notif_daily_stats`. Need the numbers of one announcement? Write them down within 3 months.
- **Old answers:** when they leave, one small line per student stays in `kl_answer_memory`: which questions he answered, and if the first answer was right. So "7 of 10 got this wrong" stays correct and nobody is asked the same question again. It is deleted with the account. Without SQL 260 skill D refuses to work.

**Is skill D worth it?** Today no: all answers together were 0.6 MB (26 Dec 2026). It is insurance for the day when many students answer many questions. It can stay off until the report shows `learn_quiz_attempts` in "Biggest tables" with 30 MB or more.

**When may I switch a skill on?** The 08:00 report says it, one line per skill:

`SAFE TO SWITCH ON slim_raw: yes (7 of 7 clean nights). SQL: update ...`

- **yes** = 7 different nights were clean, the gate is open, nothing stopped. Paste the SQL of that line in Supabase > SQL Editor > Run. One skill at a time, one week apart.
- **no** = the reason is in the line. Do nothing. `its SQL has not run` or `SQL 260 has not run` = that part was not finished: leave it off.
- `slim_brain` always says no: it has nothing to do.
- A yes for the data does not replace the privacy page: before D or E, `privacy.html` must have the text about backups and the archive.

Example D:
```sql
update public.app_config set value = 'true'::jsonb where key in ('slim_autopilot', 'slim_raw');
```
`auto_delete_logs` (SQL 244) is a separate switch, with your OK above.

## 5. The morning report (08:00)

| Line | Meaning | What to do |
|---|---|---|
| `Database: 210 MB of 500 (42%)` | size now | nothing below 70 % |
| `Size forecast: 400 MB in about 38 weeks` | at the speed of the last 4 weeks | below 8 weeks: read section 9 |
| `Size forecast: forecast after 14 days` | it still collects numbers | nothing |
| `Free space inside tables: ...` | empty room that new rows will use | nothing. To give it back: section 9 |
| `Autopilot: report only, last run OK, 3 units would go` | switches are off; it only says what it would do | nothing |
| `Autopilot: on (2 skills), last run OK, 5 units done` | it worked | nothing |
| `SAFE TO SWITCH ON slim_raw: no (3 of 7 clean nights)` | the test nights are still running | nothing |
| `SAFE TO SWITCH ON slim_raw: yes ...` | you may switch it on | section 4. You may also leave it off |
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

**Renewing step by step: `KEYS_RENEW.md`.** Since 27 December the job "Keys and release steps" checks every key each morning. The table below says what each key is for.

"READ IT" = Claude cannot see this date. Open the page, read the date, write it here and in your calendar one week before. If the page offers "no end date" for a new key: take it. "Set on" = the day the secret was saved in GitHub (read from GitHub on 26 Dec 2026).

| Key | Where it is used | Set on | Ends | Where YOU read the date | If it ends | Warning before? |
|---|---|---|---|---|---|---|
| `GH_DISPATCH_TOKEN` (GitHub token "kl-push dispatch2") | Cloudflare secret of kl-push: starts the GitHub jobs, switches sleeping jobs on again | about 4 Dec 2026 | **READ IT FIRST: it may already end around 31 Dec - 3 Jan** | github.com > your photo > Settings > Developer settings > Personal access tokens > Fine-grained tokens | jobs run only on GitHub's late clock; after 60 quiet days they stop | yes, if GitHub sends the date (after the kl-push deploy); else an alert the day it fails |
| `CLOUDFLARE_API_TOKEN` | GitHub: Daily 5 files, backup, autopilot | 19 Aug 2026 | READ IT | dash.cloudflare.com > My Profile > API Tokens | no backup, no autopilot, no new Daily 5 files | yes, 21 days before, when the autopilot job is live and the key has a date |
| `BACKUP_R2_ACCESS_KEY_ID` + `BACKUP_R2_SECRET` | backup and archive | 26 Dec 2026 | READ IT | Cloudflare > R2 > Manage API tokens | no backup, no autopilot | no |
| `BRAIN_R2_ACCESS_KEY_ID` + `BRAIN_R2_SECRET` | Brain night job | 19 Dec 2026 | READ IT | same page | Brain job stops | no |
| `VIDEO_R2_KEY_ID` + `VIDEO_R2_SECRET` | posting job (videos) | 24 Dec 2026 | READ IT | same page | posting stops | no |
| `CF_ANALYTICS_TOKEN` (only if you made it) | kl-push: the Cloudflare line of the report | not known | READ IT | Cloudflare > My Profile > API Tokens | only that line is missing | no |
| `BACKUP_DB_PASSWORD` | backup, autopilot (reading) | 26 Dec 2026 | no end date | | no backup, no autopilot | |
| `SUPABASE_SECRET_KEY` | autopilot (writing), Brain job, kl-push | 19 Dec 2026 | no end date; ends only if you delete it in Supabase > Settings > API Keys | | those stop | |
| `SUPABASE_ANON_KEY` | Daily 5, Telegram posts | 19 Aug 2026 | no end date, but it stops if you switch "legacy keys" off | do NOT switch legacy keys off | those jobs and old apps stop | |
| `BACKUP_PASSPHRASE` | opens every backup and the archive | 26 Dec 2026 | no end date | **lost = every backup and the archive are lost.** Never change it. On paper in 2 places | | |
| `BRAIN_ID_KEY` | Brain files | 18 Dec 2026 | no end date | never change it | | |
| `KL_LIVE_ADMIN_TOKEN`, `KL_LIVE_LOADTEST_KEY` | live games jobs | 29 Nov 2026 | our own passwords, no end date | | | |
| `TELEGRAM_BOT_TOKEN`, `FOUNDER_CHAT_ID`, `TELEGRAM_CHANNEL` | all messages | 1-4 Dec 2026 | no end date; ends only if you reset the bot in @BotFather | | **silence.** No 08:00 report for 2 days = something is wrong | no |
| `GEMINI_API_KEY`, `KAMPUS_SITE_TOKEN` | content and site jobs, not the backup or the autopilot | 21 Dec 2026 | READ IT | the page where you made it (Google AI Studio; the token of the site) | those jobs stop | no |
| Domain `kampus-link.com` | all lesson files and the site | | READ IT | the seller of the domain (Cloudflare > Domain Registration, or the other seller) | **the app loses its lessons** | e-mail of the seller. Keep automatic renewal and a working card |

**Renew the GitHub key:** open the token > Regenerate (or a new one: only the repository kampuslinkapp, right **Actions: Read and write**). Then PowerShell in `C:\kampuslink\backend\workers\kl-push`: `wrangler secret put GH_DISPATCH_TOKEN --config wrangler.toml` and paste it at the prompt.
**Renew a Cloudflare key:** make a new one with the same rights; then GitHub > the repository > Settings > Secrets and variables > Actions > the same name > Update. Backup key: only the bucket `kl-db-backup`.

If `GH_DISPATCH_TOKEN` has "Actions: read" only: jobs are not started or switched on again, and you get `kl-push could not start GitHub jobs` or `GitHub switched jobs off ...`. Nothing breaks: the jobs still run on GitHub's own clock until 60 quiet days are over.

Never paste a key into a chat, a file or a message.

**Things that change by themselves:** the backup asks Supabase for its Postgres version and installs the same one. After a big Supabase upgrade ("Postgres 18"): run `restore-test`, then `rehearsal`, by hand once.

## 9. The database comes near 500 MB

1. **Above 350 MB** the old answers go after 35 days instead of 90, by itself (when skill D is on).
2. **Give back free room. Rule: only when the database is above 400 MB, one table per night, between 03:00 and 05:00 Algiers time**, with a fresh backup (`Database backup: OK`), alone in the SQL Editor (one line only). Count the rows before and after (`select count(*) from public.learn_lesson_i18n;`): the number must be the same. It blocks this table for some seconds up to a few minutes and needs free room for a copy:
   ```sql
   vacuum full public.learn_lesson_i18n;
   ```
   Use the table names from "Free space inside tables". This is needed after skill A or B: moving texts out makes room inside, but the number in the report falls only after this line. If the editor answers "cannot run inside a transaction block", skip this step.
3. **Pay Supabase.** Pro plan: **from $25 a month** (price page read on 26 Dec 2026). It has 8 GB of disk (then $0.125 per GB), 250 GB of data out (then $0.09 per GB), a daily backup kept 7 days, and no pause. A spend cap is on by default. Supabase > Organization > Billing > Change plan. Nothing in the app changes. Afterwards tell kl-push the new limit: variable `SUPABASE_DB_MB` = `8000`.

Do this before 480 MB. Above 500 MB Supabase can restrict the project, and then the app has problems for every student.

## 10. Go-live list (for the lead)

0. **246, 247, 248 and 249 of before 26 Dec evening are OLD** (they gave the backup user writing functions). Use the files of this branch.
1. SQL 242 to 249 (RUN, then TEST), in order; part 2 (250-259) when ready; then 260 + 261 (skill D refuses to work without 260).
2. `privacy.html`: add the text about backups and the archive (`DB_HOT_COLD_PLAN.md`, "Privacy text"; fr and ar need a native check) **before** D or E is switched on.
3. The file `.github/workflows/slim_autopilot.yml` on `main` must be the new one (it hands over `SUPABASE_SECRET_KEY`); with the old one every run stops at once. Code on `main` or a protected tag `autopilot-v1` (Settings > Rules > tag rule: nobody may move or delete it). Set `BACKUP_CODE_REF` and `SLIM_CODE_REF` to it. Not a branch: a deleted branch stops every backup.
4. Deploy kl-push (done 26 Dec).
5. By hand, all green: `rehearsal`, `report`, `night` (all switches off). Then repo variable `SLIM_LIVE = true`.
6. At least 7 nights of reports, read by the advisor. Then one skill at a time, one week apart.

## 11. What is live and what is NOT DONE (26 Dec 2026, evening)

**Live:** nightly backup; SQL 242-247; the simple delete of two logs (`auto_delete_logs` = true since 26 Dec 15:41: notification log 90 days, app version log 60 days); kl-push with the watcher and "switch sleeping jobs on again".

**Not done until somebody writes "done" here:**

- [ ] SQL 248 + 249 (skills D and E) and 260 + 261 (memory for skill D). Until they have run, the report says "its SQL has not run" and **these nights do not count** for the 7 clean nights.
- [ ] The job in GitHub: workflow file with the server key on `main`, variable `SLIM_CODE_REF`, then by hand `rehearsal` (real copy, must say `PASSED, identical`), `report`, `night`; then `SLIM_LIVE = true`.
- [ ] 7 clean nights, then the line `SAFE TO SWITCH ON ...: yes`. All skill switches are off until you paste that SQL.
- [ ] `privacy.html` with the archive text ("after about 1 to 3 months") before D or E is switched on.
- [ ] Skills A, B, C (part 2, SQL 250-259).

The calls that write were tested against a stand-in of Supabase's server interface; the first real proof is mode `report`. Very big days or modules (several MB in one undo) were not tested over the server interface.

If the open points are never done, nothing bad happens: the backup works alone and the database only grows (section 9).
