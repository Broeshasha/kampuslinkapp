# Order: database autopilot (founder + advisor, 26 Dec 2026)

Priority: 1) backups live 2) +22 on Play 3) autopilot 4) runbook.

Founder's written OK (verbatim):
- "I approve the automatic slimming autopilot: it may replace lesson drawings and texts in Supabase with links to Cloudflare, one module per night, only when 90 %+ of active students are on build 22+, the nightly backup succeeded and every check passed. No rows deleted."
- "I approve the autopilot's monthly archive-then-remove of raw answers, events and logs older than their keep time, and of unused content leftovers, only after the archive is checked; never accounts or current student state."
- NOT approved yet: deleting R2 files of deleted notes/accounts (social_file_delete stays OFF).

Skills (each its own switch, all OFF; master slim_autopilot): A slim lessons | B slim old V1 copies (builds < 22 under 2 % for 30 days) | C leftovers | D raw answers/events 90 days (35 above 350 MB), random archive number | E logs | F Brain history | G forecast, bloat, weekly restore test. New content: drawings straight to R2.
Rules: archive -> read back -> count + checksum -> only then change. Caps per night. Idempotent. Any failed check = that skill stops + Telegram, no automatic retry. Undo tool per skill, tested. No secrets, totals only in logs. Free limits.
Tests: unit; full rehearsal on a restored COPY (run, undo, identical); failure tests; app test on a phone; 7 nights dry run on production, advisor reviews; dead-man alarm 36 h.
Runbook: AUTOPILOT_RUNBOOK.md, plain English.

Who builds: part 1 (base, D E F G, runbook) C:\kampuslink-infra feat/db-health, SQL 246-249 + 260-269. Part 2 (A B C, importer) C:\kampuslink-slim feat/slim-lessons, SQL 250-259.
