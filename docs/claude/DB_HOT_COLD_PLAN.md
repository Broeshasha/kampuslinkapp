# Database: hot, cold, and how big it gets (plan, 26 Dec 2026)

Nothing here has run. Any delete needs the founder's written OK. "237" = the read-only size check; its numbers fill the empty cells.

## 1. Hot and cold, per table

Hot = stays in Supabase. Cold = older raw rows as encrypted files, by month and table, in the private bucket (`db-archive/v1/`).

| Table | What | Plan | Why it is safe (who reads it) |
|---|---|---|---|
| `learn_quiz_attempts` | every answer | **hot 90 days, then cold** | see the proof below |
| `kl_push_log`, `kl_channel_push_log`, `kl_nb_push_log` | old push logs | **hot 90 days, then cold** | push functions look only at `day = today`; the founder dashboard at one day |
| `kl_notif_sends` | new push log | 90 days, then deleted (**already so**, SQL 153, approved) | its totals stay in `kl_notif_daily_stats`; the Brain job reads 60 days |
| `client_ops` | "already received" marks | 30 days, then deleted (**already so**, SQL 44) | only against double sending |
| `kl_app_seen` | app version per day | 60 days, then deleted (**already so**, SQL 186) | dashboard only |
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
| "N of 10 got this wrong" (SQL 85, `_refresh_question_stats`) | all first answers | becomes "first answers of the last 90 days": still real numbers, still at least 30 answers. **Small change** |
| Comeback push "a question you never answered" (SQL 85 to 129) | all | could offer a question answered more than 90 days ago. **Small change** |
| Stories: last studied module (SQL 35) | newest row | uses the reading position when there is no newer answer |
| Founder dashboard (SQL 186) | one day / 30 days | same, as long as days older than 90 are not computed again |

The live functions can differ from the files: before the first delete, run one read-only check of the live function texts for this table name.

## 2. The month job (code ready: `tools/backup/archive.py`, not scheduled)

1. **Report** (default): rows and MB per table and month. Writes nothing. The first run stops here: the founder sees the numbers.
2. **Archive** (`--write`): only whole months whose last day is older than 90 days. The rows are taken from the nightly backup in R2, so Supabase sends almost nothing. Every day is compared with a checksum Supabase computes at that moment.
3. **Check**: read the file back, count the rows, compare sha256.
4. **Only then** it writes a delete SQL **as a file** for the advisor. The founder runs it. The SQL locks the table, computes every day again, and stops without deleting if one row differs from the archive.
5. The program cannot delete: its database user can only read, and the code refuses to delete below `db-archive/`.

First possible month: the first month whose last day is more than 90 days old. After a delete Postgres reuses the space; the file itself gets smaller only after `vacuum full` of that table (it locks the table for a moment: at night, advisor decides).

**Deleted accounts:** the archive keeps old answers under a number, without a name, and nothing ever links it back once the account is gone. If the founder wants these rows gone too, the archive must be rewritten when an account is deleted: a decision for the founder.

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

**MB freed** = `content_v2_items` + the three `_i18n` tables + `learn_practice` + `learn_exam_papers` + `learn_card_sets` (column `mb` of 237), minus about 5 % for the thin rows. Known so far: 12 V2 modules took the database from 106 to 156 MB, about 4 MB per V2 module.

| Table | MB (237) |
|---|---|
| `content_v2_items` | |
| `learn_lesson_i18n` + `learn_card_i18n` + `learn_question_i18n` | |
| `learn_practice` + `learn_exam_papers` + `learn_card_sets` | |
| **Freed (sum x 0.95)** | |

## 4. How big it gets

**Today's MB per active student** = m = student MB / students active in 7 days. SQL 240 gives both every morning (student MB = all of `public` + `auth` that is not lessons).

**Size with N active students** = lessons MB + system MB + N x m

- lessons MB, m: from SQL 240. System MB = database MB - lessons MB - student MB.
- m includes old, inactive accounts. That is right as long as the share of inactive accounts stays the same.

| Active students | Formula | MB |
|---|---|---|
| 1,000 | L + S + 1,000 x m | |
| 10,000 | L + S + 10,000 x m | |
| 50,000 | L + S + 50,000 x m | |

**m will still grow**, because the app is young and few students have 90 days of answers yet. Raw answers of one student, full 90 days:

answers a day x 90 x bytes per answer, where bytes per answer = MB of `learn_quiz_attempts` x 1,048,576 / its rows (237).

Example, **assumed** 20 answers a day and 200 bytes (from the table design: about 90 for the row, 100 for its indexes): 20 x 90 x 200 = 0.36 MB per student who studies every day. Then 1,000 such students = 360 MB of answers alone. So:

- 90 days of raw answers is comfortable for a few hundred daily students, not for thousands, on the 500 MB plan.
- Nothing the student sees needs more than the same day, and the dashboard needs 30 days. **Keeping 35 days instead of 90 cuts this part by about 60 %.** Recommendation: start with 90 as ordered, change the number in `tables.json` when the database passes 350 MB.
- At 10,000 active students the free plan is not realistic with today's design, with or without the archive.
