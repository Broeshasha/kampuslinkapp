# Fhemt: detailed update for the lead, 26 December 2026, evening

## 1. In short
- **Backups are live.** The first real backup and a real restore test passed today.
- **Daily 5 and lesson corrections are live** for students.
- **The +22 app is on Internal testing.** It waits for the founder's phone test. This is the most important open step for students.
- **The database autopilot is half finished.** Everything is switched off and nothing of it has run on production.
- **App +23 has its planned code ready.** It is not built and not tried on a phone.

## 2. Decisions we need from you
1. **SQL 242 to 247:** may the founder run them? Order: 244, 245, 242, 243, 246, 247. The texts are in two separate files the founder will send. I have not seen results for any of them yet.
2. **Two older automatic deletes** (push log after 90 days, app version per day after 60 days): SQL 244 pauses them. The draft privacy text promises 60 days for daily counts and app versions, which would stop being true around the end of February 2027. Either the founder gives a written OK before then, or the sentence changes. If the autopilot's log cleaning goes on, it keeps the app version log 31 days, by whole months (about 2 months at most), so the sentence must match that too.
3. **Undo limit:** removed answers and logs can be put back for about 14 days only, from the nightly backups. The archive has no student id, on purpose, so it cannot restore rows. Is that acceptable?
4. **The 7-night dry run will probably end after the founder's Claude plan.** Proposal: the reports arrive on Telegram, you review them, and the founder switches on one skill at a time with one SQL line. Without that line, nothing changes in the database.
5. **Table rewrite after slimming:** Postgres keeps freed room inside the table, so the size Supabase shows would not fall by itself. The design rewrites that one table at night (01:00 to 06:00), with row count and checksum compared. The table is locked while this runs. Do you agree?

## 3. Backups: live
| Check on the real database | Result |
|---|---|
| First backup | 182 tables, 663 parts, 245.5 MB read, encrypted, read back equal |
| Restore test on a throw-away database | 153,598 rows in 105 tables, 0 differences |
| Second backup the same day | 8 parts changed, 1.0 MB read |
| Bucket | private, confirmed by the job |

- It runs every night at 02:40 Algerian time, and on Sundays also a restore test. Backups are kept about 14 days.
- A failed run sends a Telegram message. The 08:00 report warns when the last good backup is older than 36 hours.
- The job is locked to the tested code version, so other work cannot change it.
- Not proven yet: the first automatic night run (tonight).
- The passphrase is in the founder's password manager. Without it the backups cannot be opened outside GitHub.

## 4. Database size
| | |
|---|---|
| Total, as Supabase counts it | 203.5 of 500 MB |
| Lessons | 157 MB |
| Student data | 15.6 MB (608 accounts, 267 studied in the last 7 days) |
| All raw answers | 0.6 MB |

Estimate with today's use: 350 MB at about 2,800 active students, 500 MB at about 5,300. More lessons (LP) bring this closer. Lessons fill the database, not students.

## 5. Autopilot
**Built and pushed (part 1):** switches, one lock, journal, stop-on-error, night limits, encrypted archive, raw answers, logs, size forecast, 36-hour alarm, undo, and a first runbook.
- 24 of 24 autopilot tests passed on made-up data: killed in the middle, storage down, database away, damaged archive, old backup, switch off mid-run, two runs at once.
- After run and undo, all 15 test tables were identical.
- The workflow file is on main (PR 17). Its night run is off.

**Running now:** the first rehearsal on a copy of the real backup, on a temporary GitHub computer. No result yet.

**Found in review, fix in progress (SQL 260):** the notification "7 of 10 students got this wrong" counts each student's first answer. If old answers leave, a later retry would count as the first, and a student could be asked an answered question again. The fix keeps a small memory of first answers. SQL 248 and 249 (removal of answers and logs) wait for it.

**Lesson slimming (part 2), in progress, design finished:**
- **No app change is needed.** Build 22 and newer read the new lessons only from Cloudflare. This is from reading the code; the phone test is still to do.
- Expected saving, measured on a local copy: about 50 MB for new-type lessons and 26 MB for old copies.
- It can start only when 90 % of active students are on build 22 or newer. French and the TM/GE-only modules have no old version, so they wait for 98 %.
- Old exam papers are never slimmed, because the server needs them to count points.
- **Leftovers: nothing qualifies today.** The only drafts are 27 old French lessons (about 1 MB), and the new French lessons still point to them. So this skill has no code that deletes.
- **New lessons (LP): one difference from the order.** They would be imported as now, published to Cloudflare, and slimmed afterwards. Importing links directly would leave no checked original and could show nothing on builds 18 to 21.

**Brain history:** Postgres holds no old Brain detail per student today, so this skill only reports.

**Two risks to handle before the plan ends:**
- GitHub can switch off scheduled jobs in a public project after about 60 days without activity. The code that switches them on again is written but not deployed.
- Some access keys expire. The runbook has a table for the dates; the founder must fill in the ones we cannot read.

## 6. App
**+22 (Internal testing):** waits for the 14-point phone test. After a good test: Production rollout to 100 %, and General Education opens the same day (SQL 229 and 230). Study Buddy, private notes and the rating request are still off for students.

**+23 (code ready, tests and screen checks green, not built):**
- No more empty Brain screens; each one now has a useful button.
- Daily 5 has fallbacks, so it does not end empty.
- Fewer database writes.
- Practice (826 exercises) and exam papers (124) for French, TM and philosophy TM/GE. French has practice only. Progress is saved on that phone only.
- 9 technology papers are hidden because their points do not add up to 20. The content needs completing.
- The biggest exam file is 3.7 MB on a phone.

## 7. Content
- Daily 5: 60 days are online for SE, M, TM and GE, for every main subject except French.
- The corrected old-type lessons for 3012, 3013, 3002 and 3011 are published.
- One larger publish of 9 new-type modules waits until most active students are on build 22 or newer. Until then it would cost 3.5 to 11 MB of Supabase traffic per phone.
- **My mistake, already reported:** about 320 of today's text corrections were written directly, not through the logged functions, so they are not in the change log. From now on I use the logged functions.

## 8. Next, in this order
1. Tonight's automatic backup: check it tomorrow.
2. Founder: phone test of +22, then the Production rollout.
3. Read the rehearsal result, finish the fix for old answers, and rehearse again.
4. Finish and review lesson slimming, then rehearse it on the real copy.
5. Send you SQL 248, 249, 260, 261 and the slimming SQL.
6. After your OK and the SQL: deploy the alarm, start the 7 nights of reports.
7. Finish the runbook.

## 9. What the founder must do
- Test +22 and say what fails.
- Tell us the exact day the Claude plan ends.
- Run SQL 244, 245, 242, 243, 246, 247 after your OK, and send the results.
- Get native checks: 3 Arabic lines for +23, and the French and Arabic privacy sentence, before the first archive.
