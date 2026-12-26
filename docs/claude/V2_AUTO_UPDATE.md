# The big lesson update that publishes itself (SQL 280)

What waits: 3001 3002 3003 3005 3007 3011 3012 3014 3020. Order of the answer options, reworded explanations, 2 lesson summaries (3002, 3012), 1 note out of 3014
(sec_5_8_003, a language remark, not a definition). Everything is prepared and frozen; at night nothing is computed or chosen any more.

## What happens every night (05:40 Algiers, file .github/workflows/v2_big_update.yml, program tools/v2auto/run.py)
1. Switch `v2_big_update` must be "armed". 2. Gate: 90 % of the students active in 7 days have build 22+, at least 20 active; not between 20 May and 30 June.
3. A backup under 36 hours old. 4. One module per night (chemistry SE first, maths M last). 5. All prepared files of that module are read from Cloudflare and compared.
6. ONE database transaction: every chapter must still be exactly the prepared "before", the logged functions change it, every chapter must be exactly the prepared "after",
and the same transaction points the phones to the new files. 7. The brain file (names of typical mistakes) of the subject. 8. Telegram.
Why one per night: a mistake would touch one module, and the old phones (at most 10 %) download 0.3 to 1.3 MB on a night (SVT: 5 MB), not all nine modules together (15 MB).

## Why no phone can be marked wrong
- Lessons, revision number and file list change in one transaction. A run that dies leaves the old module or the new module (tested: killed before and after every step).
- A phone with the old file sends the old option number. SQL 219 keeps both numbers valid for 14 days, and answers given before the change count with the old number.
  The phone itself always shows the result of the file it has. Same for builds 18-21 (lessons from Supabase) and 22+ (files): both compare "is the revision another one?".
- Known limit (the same as for the 6 modules done on 25 Dec): a phone that was offline for MORE than 14 days and answers with the old file is counted wrong ON THE SERVER for those answers.
  A quiz stopped in the middle during the change can show an old choice at another place once.
- 3020 keeps the order of its QUESTIONS on purpose: Daily 5 of TM (and GE later) is made from these rows 60 days ahead with the option numbers of today, so after 14 days right answers
  would count as wrong. Its texts and card slides are corrected. Do not re-order 3020 unless its Daily 5 pool and published days are made again.

## Order with the database autopilot (part 2, slim lessons): THIS UPDATE COMES FIRST
A slimmed module cannot be changed (this update would skip it). Line needed in `_slim_lesson_gate` of SQL 250 (branch feat/slim-lessons), as the first reason:
```sql
if p_module in (3001,3002,3003,3005,3007,3011,3012,3014,3020)
   and coalesce((select value #>> '{}' from public.app_config where key = 'v2_big_update'), 'off') <> 'done' then return 'waits for the big lesson update'; end if;
```
If the update is never wanted, a person sets the switch to "done" and the autopilot may go on.

## Arming (lead, once)
1. SQL 246 must have run (it counts the new apps). Run `280_V2_BIG_UPDATE.sql`, then `281_TEST_V2_BIG_UPDATE.sql` (must end with ALL 9 PASSED).
2. On the founder's PC, in C:\kampuslink-v2auto:
   `python tools/v2auto/send.py --dir C:/kampuslink-content/_cdn_out/_v2auto --files` (finished files to Cloudflare; nothing points to them yet), then the same with `--packages`.
3. Merge the workflow file to main. Repo variable `V2_UPDATE_CODE_REF` = the tested commit of this branch.
4. Run the workflow by hand with mode `check` (on a slow laptop each module took at most 4 seconds). It does every module on the real database and takes it back. The last lines must be
   `SAFE TO SWITCH ON big lesson update: yes` and the arm line.
5. Repo variable `V2_UPDATE_LIVE` = true. SQL editor: `select public.v2_update_arm();`
Any V2 change of one of the 9 modules after this = that module is skipped. To include it: switch "off", new export, `freeze.py`, `send.py` again.

## For the founder's runbook
| Telegram message | Meaning | What to do |
|---|---|---|
| "... is updated (3 of 9)" | One module has its corrections. | Nothing. |
| "ALL DONE" | Finished for good. | Nothing. |
| "waits: 62 % of the active students have the new app" (Sundays) | Not enough students have the new app. | Nothing. |
| "waits: there is no good backup" | It never works without a fresh backup. | Look at the backup: runbook, "No good backup". |
| "broke off tonight" / "could not start tonight" | Internet, Supabase or Cloudflare did not answer. | Nothing. It tries again. |
| "was SKIPPED" | Somebody changed these lessons after the update was prepared. They stay as they are. | Nothing. |
| "STOPPED itself" | A check failed. Nothing is half done. | You may leave it like that for ever. To try again: the arm line. If it stops again: the off line. |
| "is stopped (halted)" (Sundays) | Reminder of the line above. | Off line = no more reminders. |
| "has its old lessons again" | Your undo is finished. | Nothing. |

Lines for the SQL editor:
- Arm / go on after a stop: `select public.v2_update_arm();`
- Off: `update public.app_config set value = '"off"' where key = 'v2_big_update';`
- Look: `select module_id, state, why, changed_at from public.kl_v2_update order by place;`
- Take ONE module back to exactly the old lessons: `select public.v2_update_undo(3003);` (stops the update too; the brain file follows the next night; not possible after the autopilot moved the module to Cloudflare only)

## Files
SQL 280 (run), 281 (test), 280_ROLLBACK (off for good, no DROP). tools/v2auto: `freeze.py` (makes the packages), `send.py` (lead), `run.py` (night), `localdb.py` + `test_v2auto.py` (rehearsal).
Packages and files with the right answers: C:\kampuslink-content\_cdn_out\_v2auto, and after loading in the closed table kl_v2_update (so also in the nightly backup). Never in this public repo.
Published Daily 5 days checked 26 Dec: 480 files (26 Dec to 25 Feb, all streams), 0 questions that this update re-orders.
