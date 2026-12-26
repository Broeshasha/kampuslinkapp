# Database backup (private)

Every night a GitHub job saves the database, encrypted, in the private Cloudflare bucket `kl-db-backup`. 14 days are kept.

## How it stays small (a full copy each night would eat the 5 GB a month)
- Every table is cut in parts: whole table, or one day (answers, pushes, study days), or one module (lessons).
- Supabase computes a checksum per part. Only changed parts travel. A quiet night is about the checksums only.
- Each night has a list ("manifest") of all parts it needs, so each night is a complete backup.
- Limit 500 MB of Supabase traffic in 30 days: over it, changed lesson content waits, student data never waits, and Telegram says so.

## What is in it
| In | Not in |
|---|---|
| All tables of the app and Kampus Store (read only), accounts (`auth.users`, Google links), rights, functions, rules | Login tokens (`auth.sessions`, `auth.refresh_tokens`): students sign in again |
| Lesson content, one copy per module, new copy when it changes | Files (photos, clips, lesson files): they live on R2, not in the database |
| Tables added later: saved by themselves | Supabase's own logs and extension data; Edge Function code and dashboard settings |

`tables.json` holds the lists.

## What a restore gives back, and what is lost
- Back: everything as it was at 02:40 Algiers of the chosen night. Lost at most: what students did since then (up to 24 hours, more if a night failed: Telegram says so).
- Guests (no Google / e-mail link) cannot sign in again on a NEW project, because login tokens are not copied. On the same project their account rows come back.
- Deleted accounts: gone from the backup after 14 days; their old answers (a number, no name) at most 30 + 14 days later, and a restore never brings those answers back.

## Safety
- Encrypted with GnuPG AES-256 before it leaves the runner. Key = secret `BACKUP_PASSPHRASE`; the founder keeps a copy outside GitHub, because GitHub never shows a secret again: without that copy a restore outside GitHub is impossible.
- The database user `kl_backup` (SQL 238) can only read.
- The job refuses to run if Cloudflare does not confirm: r2.dev link off, no public domain.
- The log is public: totals only.

## Files
| File | What |
|---|---|
| `setup_secrets.py` | founder, once: puts the 5 secrets in GitHub |
| `backup.py` | the nightly job (`--plan` = only sizes) |
| `restore_local.py` | restores into a throw-away Postgres and compares; also every Sunday on the runner |
| `archive.py` | monthly cold archive: report, archive, check, delete SQL as a file (not switched on; plan: `docs/claude/DB_HOT_COLD_PLAN.md`) |
| `test_backup.py` | the whole chain with made-up data |
| `../../.github/workflows/db_backup.yml` | the schedule |

Do not add a lifecycle rule to the bucket: old backups share parts with new ones, so the job itself removes only what no kept backup needs.

A real restore into Supabase is not automated on purpose: it is decided with the advisor, step by step.
