# Database: hot, cold, and how big it gets (plan, 26 Dec 2026)

Any delete needs the founder's written OK. No archive and no delete has run. Numbers: production, 26 Dec 2026 (SQL 237 + 240).

**Decision (advisor + founder, 26 Dec):** raw answers stay 90 days; 35 days when the database passes 350 MB. No new automatic delete without the founder's written OK (SQL 244 puts the new ones behind one switch, off).

## 1. Hot and cold, per table

Hot = stays in Supabase. Cold = older raw rows as encrypted files, by month and table, in the private bucket (`db-archive/v1/`).

| Table | What | Plan | Why it is safe (who reads it) |
|---|---|---|---|
| `learn_quiz_attempts` | every answer | **hot 90 days, then cold** | see the proof below |
| `kl_push_log`, `kl_channel_push_log`, `kl_nb_push_log` | old push logs | **hot 90 days, then cold** | push functions look only at `day = today`; the founder dashboard at one day |
| `kl_notif_sends` | new push log | **stays until the founder says yes** (switch of SQL 244); then 90 days | its totals stay in `kl_notif_daily_stats`; the Brain job reads 60 days |
| `client_ops` | "already received" marks | 30 days, then deleted (**already so** since November, SQL 44) | only against double sending |
| `kl_app_seen` | app version per day | **stays until the founder says yes** (switch of SQL 244); then 60 days | dashboard only |
| `study_daily` | one line per student and day | **hot for good** | streak, total study time, first-week invite rule and the review prompt add up all days |
| `kl_daily5_results`, `live_results`, `kl_freeze_ledger`, `kl_xp_spend`, `learn_exam_attempts` | results the student sees | **hot for good** | last 10 games (any age), coin balance = sum of all lines, exam marks; "did Daily 5 once" |
| progress, card boxes, `brain_*`, streak, accounts, settings, buddies, notes, notifications | current state | **hot for good** | the app shows it |
| lessons, questions, cards, V2 | content | see section 3 | |
| Kampus Store | | never touched | rule 2 (the backup only reads it) |

### Proof for `learn_quiz_attempts` (all SQL files, app code, Workers and Brain job searched)

| Who reads it | Rows needed | After the archive |
|---|---|---|
| Grading + XP (`submit` functions, newest: SQL 219) | the same day only | same |
| Streak | none (it reads `study_daily.answers`) | same |
| Leaderboard / live | none (`live_results`, `kl_live_profile`) | same |
| Brain nightly job | none (its events are in R2 + `brain_*`) | same |
| App | never reads the table | same |
| "N of 10 got this wrong" (SQL 85, `_refresh_question_stats`) | the first answer of every student to every question | **same numbers**: SQL 260 keeps the first answers that left in `kl_answer_memory` |
| Comeback push "a question you never answered", "a subject you studied" (SQL 129, `_push_batch_at`) | all | **same**: SQL 260 lets it look at rows + memory |
| Stories: last studied module (SQL 35) | newest row | uses the reading position when there is no newer answer |
| Founder dashboard (SQL 186) | one day / 30 days | same, as long as days older than 90 are not computed again |

The live functions can differ from the files: before the first delete, run one read-only check of the live function texts for this table name.

## 2. The month job (code ready: `tools/backup/archive.py`, not scheduled)

1. **Report** (default): rows and MB per table and month. Writes nothing, makes no number. The first run stops here: the founder sees the numbers.
2. **Archive** (`--write`): only whole months whose last day is older than 90 days, and only when a fresh nightly backup holds the same rows. SQL 242 gives each student of that month a random number; the database puts it in place of the student id **before** the rows leave it.
3. **Check**: read the file back; count and checksum per day must equal what Supabase computes on the same lines without ids.
4. **Only then** it writes a delete SQL **as a file** for the advisor. The founder runs it. The SQL locks the table, makes every archive line again from the live rows, and stops without deleting if one line differs.
5. The program cannot delete: its database user can only read, and the code refuses to delete below `db-archive/`.

### What an archived row holds

| Table | Kept | Left out |
|---|---|---|
| `learn_quiz_attempts` | number, day, lesson, question, chosen answer, right or wrong, try (1st, 2nd ... that day) | student id, row id, exact time |
| `kl_push_log` | number, day, step, kind | student id, row id, exact time, number of phones |
| `kl_channel_push_log` | number, day, channel | student id, exact time, number of phones |
| `kl_nb_push_log` | number, day | student id, exact time, number of phones |

Days are UTC days. Lines are sorted by the random number, so their order tells nothing.

**This makes the delete final:** the archive answers "how did students do with this question", but it cannot put the exact rows back. The exact rows are in the nightly backups for about 14 more days, then gone.

First possible month: the first month whose last day is more than 90 days old. After a delete Postgres reuses the space; the file itself gets smaller only after `vacuum full` of that table (it locks the table for a moment: at night, advisor decides).

### Privacy: who can link an archived row to a student

- The link student -> number is only in the table `kl_archive_numbers` (SQL 242): server only, no date, never shown. It is deleted with the account (on delete cascade). After that, nothing in the database says whose archived rows they were.
- **Honest limit 1:** the nightly backups hold this table too, encrypted. A deleted account's link is therefore gone everywhere only when those backups have expired: normally 14 days, longer if the backup job is broken (it always keeps the last 7).
- **Honest limit 2:** while the account exists, the link exists: archived rows are then still personal data, only under a number.
- **Honest limit 3:** all rows of one number stay together. Somebody who already knows exactly what a student answered on which days could recognise the pattern. No name, e-mail, wilaya or time of day is there to help.
- If a month is archived again before its delete, the rows of accounts deleted since leave the file too.

### Privacy text: what should change (proposal, live page not touched)

In section 7 of `privacy.html`, the last paragraph now says: "When you delete your account, we delete your account and the data linked to it. Copies in our backups disappear when those backups expire." Put this after it, **before the first archive**:

| | Text |
|---|---|
| en | Backups are kept for about 14 days. After about 1 to 3 months, answers may be moved to a private archive under a random number, without your name, email or account ID. When you delete your account, the link between you and that number is deleted, so once the backups have expired we can no longer connect those answers to you. |
| fr | Les sauvegardes sont conservées environ 14 jours. Après environ 1 à 3 mois, les réponses peuvent être déplacées dans une archive privée sous un numéro aléatoire, sans ton nom, ton e-mail ni l'identifiant de ton compte. Quand tu supprimes ton compte, le lien entre toi et ce numéro est supprimé : une fois les sauvegardes expirées, nous ne pouvons plus relier ces réponses à toi. |
| ar | نحتفظ بالنسخ الاحتياطية حوالي 14 يومًا. قد تُنقل الإجابات التي مرّ عليها أكثر من 3 أشهر تقريبًا إلى أرشيف خاص تحت رقم عشوائي، دون اسمك أو بريدك الإلكتروني أو معرّف حسابك. عندما تحذف حسابك يُحذف الرابط بينك وبين هذا الرقم، وبعد انتهاء مدة النسخ الاحتياطية لا يمكننا ربط هذه الإجابات بك. |

Advisor + founder, 26 Dec 2026: publish before the first archive, with "after about 1 to 3 months" (35 days when the database is above 350 MB). The Arabic line above still says 3 months: use the wording of the live page.

Also: the draft privacy text for build 21 promises "Daily feature counts and app version: 60 days". While the switch of SQL 244 is off, that is not true once the oldest row passes 60 days (end of February 2027). The founder approved switching it on (26 Dec 2026, his sentence is in AUTOPILOT_RUNBOOK.md, section 1). The text stays: "up to 60 days".

### Everything that is deleted by time today

| What | After | Where | Since | State |
|---|---|---|---|---|
| `kl_notif_sends` (push log) | 90 days | SQL 153, pg_cron `notif-retention` + kl-push at 00:10 | Dec 2026 | 0 rows so far; first would be 17 March 2027; **switch SQL 244** |
| `kl_app_seen` | 60 days | SQL 186, inside `god_compute_day` | Dec 2026 | 0 rows so far; **switch SQL 244** |
| `client_ops` ("already received") | 30 days | SQL 44, pg_cron `purge-client-ops` | Nov 2026 | works, stays |
| Note and desk drafts + their photos | 3 days | SQL 204 / 206 `media_delete_due`, kl-media | Dec 2026 | behind its own switch `social_file_delete` (created as off) |
| Desk photos after they expire (24 h) | at expiry | SQL 206, kl-media | Dec 2026 | behind its own switch `desk_expiry` (created as off) |
| Brain events (anonymous, R2 `kl-brain-private`) | 60 days | R2 lifecycle rule `brain-events-60d` | Dec 2026 | works; promised in the privacy text |
| A challenge between friends | 9 days (48 h + 7) | kl-challenge, in its own memory | 5 Dec 2026 | works |
| League groups of old weeks | 8 weeks | kl-live, in its own memory | 29 Nov 2026 | works |
| Player card copy | 24 hours | kl-live, KV | 29 Nov 2026 | works (only a copy) |
| Traffic numbers per day | 31 days | kl-push, in its own memory | Dec 2026 | no student data |
| "Posted today" list | 30 days | `telegram_post.py`, GitHub | 1 Dec 2026 | no student data |
| Nightly backups | 14 days, at least 7 kept | `tools/backup/backup.py` | when switched on | ordered 26 Dec |

Days for Workers and scripts = when the code was first saved, not when it was switched on. The switch states of the social tables are what the SQL files create, not a check of production.

## 3. Lesson text out of the database (plan only, later)

**Stays** (grading, progress, Brain): `learn_lessons` (id, module, chapter, position, ref, state), `learn_questions` (id, lesson, right answer, skill, type, difficulty), `learn_cards` (id, lesson, skill), ids of practice / exams / sets, `learn_skills`, `learn_option_orders`, `module_content_versions`, `content_v2_releases`. Progress rows point to these ids: the ids must never change.

**Only in R2 later:** `learn_lesson_i18n`, `learn_card_i18n`, `learn_question_i18n`, the bodies of `content_v2_items`, `learn_practice`, `learn_exam_papers`, `learn_card_sets.slides`.

| Function that reads lesson text today | Used by | Before the text can go |
|---|---|---|
| `get_my_content_v2`, `_content_v2_chapter` | builds 18 to 21 (V2 from Supabase) | these builds almost gone |
| `get_module_manifest`, `get_practice`, `get_exam_paper`, `get_module_extras`, `_lesson_json` | V1 when the CDN file is missing | every module has its CDN file |
| `get_my_catalog`, `content_v2_index` | all builds: counts and "has exams" | keep thin rows (id, module, kind, state) |
| `_apply_exam_attempt`, `_apply_practice_progress`, `_apply_case_progress`, `get_my_exam_attempts` | saving progress; exam title and points | keep id, title, total points |
| `content_v2_export`, `content_v2_import`, `content_fix_texts`, `content_fix_blocks`, `content_reorder_options` | our own tools | tools work on the content repo + R2 instead |
| `god_compute_day` | dashboard: question text in the lists | read the text from the CDN |
| `_apply_content_report` | report button | ids only: nothing |

Order: tools first, then builds 18 to 21 under about 2 % of active students, then a private full copy of the text in R2 with a tested restore, then thin rows, one module as a test, then the rest. The nightly backup already keeps the text per module.

**MB freed: about 128 MB** (database 203.5 -> about 75 MB). The 5 % for the thin rows that stay is a guess.

| Table | MB |
|---|---|
| `learn_lesson_i18n` | 67.9 |
| `content_v2_items` | 27.5 |
| `learn_question_i18n` | 16.4 |
| `learn_practice` | 8.6 |
| `learn_card_i18n` | 7.3 |
| `learn_exam_papers` | 5.1 |
| `learn_card_sets` | 2.4 |
| **Sum** | **135.2** |
| **Freed (sum x 0.95)** | **about 128** |

`learn_cards` (8.1) and `learn_questions` (8.1) stay: they hold the ids and the right answers.

## 4. How big it gets

| Today (26 Dec 2026) | MB |
|---|---|
| Lessons | 157.0 |
| Students (`public` + `auth`) | 15.6 |
| System and the rest | 30.9 |
| **Database as Supabase counts it** | **203.5** (41 % of 500) |

608 accounts; 267 students active in 7 days, 309 in 30 days.

**MB per active student** = 15.6 / 267 = **0.058 MB**. **Size** = 157.0 + 30.9 + active x 0.058

| Active students (7 days) | MB | 500 MB plan |
|---|---|---|
| 1,000 | about 246 | fits |
| 2,800 | about 350 | alert, 35-day rule starts |
| 5,300 | about 500 | full |
| 10,000 | about 770 | too big |
| 50,000 | about 3,100 | too big |

Today's design, same lessons, same habits, same share of inactive accounts. New lessons (LP, LE) come on top. With the lesson text out (section 3), 10,000 active students would be about 640 MB: still over the free plan.

**Raw answers are small today.** `learn_quiz_attempts` = 2,774 rows, 0.6 MB, so about 227 bytes per answer with indexes. That is at most 9 answers per student active in the last 30 days, **about 0.3 a day** (my first example assumed 20 a day: far too high).

| Answers a day per active student | 90 days, per student | 1,000 students | 10,000 students | 35 days, 10,000 students |
|---|---|---|---|---|
| 0.3 (today) | 0.006 MB | 6 MB | 58 MB | 23 MB |
| 5 (the streak rule, every day) | 0.10 MB | 97 MB | 974 MB | 379 MB |

**With the memory of SQL 260** an answer that leaves still costs about 6 bytes (measured: 191 bytes per raw row with indexes against 6.3, 200 answers per student), or about 20 bytes when a student has only 9 answers. So the archive still saves 90 to 97 % of these rows: about 0.5 MB if all of today's answers left. So today the archive frees almost nothing. It matters only if students start to answer much more. The biggest log today is `client_ops` (1.7 MB, 5,562 rows, 30 days). **What fills the database now is lesson text, not students.**
