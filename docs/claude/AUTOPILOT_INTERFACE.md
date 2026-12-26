# Autopilot: how a skill plugs in (for the engineers of part 1 and part 2)

Order: `C:\kampuslink\docs\claude\AUTOPILOT_ORDER_26DEC.md`. Runbook for the founder: `AUTOPILOT_RUNBOOK.md`. Everything is OFF until the founder switches it on.

## The pieces

| Piece | Where |
|---|---|
| Core, engine, base class `Skill` | `tools/slim/core.py` |
| One file per skill, with `SKILL = MyClass()` (found by itself) | `tools/slim/skills/*.py` |
| Night run and undo tool | `tools/slim/autopilot.py` |
| Rehearsal on a throw-away copy | `tools/slim/rehearse.py` (`--demo` = made-up data) |
| Tests | `tools/slim/test_slim.py`, made-up database `demo_db.py` |
| Switches, lock, journal, halt, guard, gates | SQL 246 (test 247) |
| Skills D + E | SQL 248 (test 249) |
| Part 2 | SQL 250 to 259 (even = RUN, odd = TEST; the rehearsal runs 250-269 even files by itself) |

## What the program may do

It connects as `kl_backup` (SQL 238: read only) over the same connection as the backup. It has **no** table write right. It can only call the functions
that are granted to it. So a new changing function must be granted to `kl_backup` (and `service_role`), revoked from everybody else, and must check
everything itself. Names must start with `slim_` (callable) or `_slim_` (helper, granted to nobody): the tests and rollbacks look for these names.

## One unit

`planned -> archived -> verified -> changed -> done` (or `failed`, `undone`). Each arrow is saved in `kl_slim_steps` before the next one starts.

| Hook of `Skill` | What it must do |
|---|---|
| `name`, `title`, `order` | `name` = switch in `app_config` = line in `kl_slim_skills` |
| `gates(ctx)` | list of reasons why not tonight. Example: `s = ctx.build_share(22)`, closed when `s is None or s < 0.9`. A fresh backup is checked by the core |
| `plan(ctx)` | `[Unit(name, rows, bytes)]`, reading only. Finished, failed and undone units are taken out by the core |
| `stem(unit)` | file start below `db-archive/v1/`, for example `content/3001/lessons` |
| `pack(ctx, unit)` | `Pack(raw, rows, sum_lines, sum_raw, size, backup_night, info)`: all that is needed to undo |
| `sums(raw)` | `(rows, sum_lines)` from bytes read back; must be the same sum that the database computes |
| `before(ctx, unit, pack)` | last checks outside the database (CDN copy complete and equal). Raise `Check` (halt) or `Wait` (try next night) |
| `change(ctx, unit, pack)` | ONE call: `ctx.db.call("slim_...", ctx.token, self.name, unit.name, ...)` |
| `after(ctx, step)` | check the result. Is also used after a crash: only `step` (journal line) is there |
| `harmless(ctx, unit, pack)` | after KL006: True only when the difference is known and harmless |
| `undo(ctx, step)` | ONE call of the undo function, data from `ctx.archive_read(step["archive_key"], step["archive_sha"])` |
| `prepare_copy(q)` | rehearsal only: make a situation with work on the throw-away copy (for example all students on build 22) |
| `note(ctx)` | one extra report line |

## The database function that changes something

```sql
create or replace function public.slim_xyz_change(p_token uuid, p_skill text, p_unit text) returns jsonb
language plpgsql volatile security definer set search_path = pg_catalog, pg_temp set lock_timeout = '5s' set statement_timeout = '10min' as $f$
declare s public.kl_slim_steps;
begin
  s := public._slim_guard(p_token, p_skill, p_unit);      -- lock, live, fresh backup, switches, halt, state verified, night limit
  -- 1. p_skill must be the skill of this function, the unit in the hard-coded allowed list
  -- 2. gate again inside the database (public.slim_build_share(22) ->> 'share')
  -- 3. change; compute rows + checksum of exactly what was changed; compare with s.rows_n, s.sum_lines, s.sum_raw
  --    different: perform public._slim_no('KL006', '...');   (everything rolls back)
  perform public._slim_changed(s.id, '{}');
  return jsonb_build_object('ok', true);
end $f$;
```
Undo: the same with `_slim_undo_guard` and `_slim_undone`. Undo works with all switches off.

Codes (the log shows only the code): KL001 lock lost, KL002 switched off, KL003 halted, KL004 wrong step order, KL005 night limit, KL006 rows or checksums
differ, KL007 not in the allowed list, KL008 no fresh backup, KL009 gate closed, KL010 wrong mode. KL002, 003, 005, 008, 009 = clean stop for tonight.
KL006, 004, 007, 010 = check failed: skill HALTED + Telegram. A broken line (Supabase, R2) = no halt, alert, goes on the next night.

Limits per night: `kl_slim_skills` (`slim_lessons` and `slim_old_v1`: 1 unit = one module; rows and MB as in SQL 246). Change them in your own SQL file if a
module is bigger.

## Never in any allowed list

Accounts, profiles, progress, `study_daily`, streaks, coins, results, Brain state, Kampus Store, `storage`, `auth`. No row of `study_modules`, `specialities`,
`universities` is ever deleted. The founder's OK for A says **no rows deleted**: replace texts, keep rows. C (archived lessons, drafts, unused content) has its
own OK: archive, check, then remove.

## Things to know

- Changing rows does not make the database file smaller by itself: Postgres keeps the free space for later rows. Only `vacuum full <table>` gives it
  back (it locks the table for some seconds and needs free room for a copy). A function cannot do it. Tell the founder which table, in the runbook.
- Every changed module is read again by the nightly backup (Supabase egress) and downloaded again by builds 18-21 if its revision changes: do not
  bump the revision for slimming alone.
- Logs are public. Print counts and table names only. Error texts of the database are never shown, only their code.
- Files in `db-archive/` are never overwritten or deleted (`r2.py` refuses). The name holds the checksum.
