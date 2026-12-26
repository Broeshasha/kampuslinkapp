-- 246_SLIM_CORE.sql  (founder + advisor 26 Dec 2026: the autopilot that keeps the database small)
--
-- What it does: only the SAFETY PART of the autopilot. Nothing in this file can change or delete a lesson, an answer or an account.
--   * Switches in app_config, all false: slim_autopilot (master) and one per skill. Only the exact value true = on.
--   * kl_slim_skills : per skill: the limits for one night, and HALTED yes/no. A failed check halts the skill; only a person clears it.
--   * kl_slim_lock   : one line, "who works now, until when". Two runs at the same time are impossible.
--   * kl_slim_runs / kl_slim_steps : the journal (totals and checksums only, no names, no student ids).
--   * kl_slim_daily  : one small line a day with the sizes, for "400 MB in about N weeks".
--   * _slim_guard()  : every function that changes something (SQL 248, 250-259) must call it first, in the same transaction. It checks again:
--     lock, live run, fresh backup, both switches, not halted, step "verified", night limits.
-- Who may call: everything that writes = ONLY the server key (service_role). The backup user kl_backup (SQL 238) = only the four functions that
--   read: slim_state, slim_db_mb, slim_build_share, slim_open_steps; every other right is taken away from it here. Clearing a halt: only the SQL editor.
-- STOPS (changes nothing) if a table with one of these names exists with another shape.
-- Safe to run twice (switches, limits and halts that exist keep their value). Test: 247_TEST_SLIM_CORE.sql. Rollback: 246_ROLLBACK_SLIM_CORE.sql.
-- Stop everything, any time:  update public.app_config set value = 'false'::jsonb where key = 'slim_autopilot';
-- Expected result: switches_on = 0 | halted = 0 | students_blocked = true | server_ok = true | clear_is_human = true | backup_reads_only = true | ready = true
begin;
set local lock_timeout = '5s';

do $s$
declare r record;
begin
  if (select data_type from information_schema.columns where table_schema = 'public' and table_name = 'app_config' and column_name = 'value') is distinct from 'jsonb' then
    raise exception '246 STOPPED: app_config is not the known table. Nothing changed. Send this line to Claude.'; end if;
  for r in select * from (values ('kl_slim_skills', 'skill,max_units,max_rows,max_mb,halted,halt_reason,halted_at'),
      ('kl_slim_lock', 'one,token,run_id,until'),
      ('kl_slim_runs', 'id,mode,backup_at,status,started_at,finished_at,summary'),
      ('kl_slim_steps', 'id,run_id,skill,unit,state,rows_n,bytes_n,sum_lines,sum_raw,archive_key,archive_sha,backup_night,info,error,tries,created_at,changed_at,updated_at'),
      ('kl_slim_daily', 'day,db_mb,lessons_mb,students_mb,active_7d,dead_mb')) x(t, cols) loop
    if to_regclass('public.' || r.t) is not null and (select string_agg(column_name, ',' order by ordinal_position) from information_schema.columns
        where table_schema = 'public' and table_name = r.t) is distinct from r.cols then
      raise exception '246 STOPPED: % exists with another shape. Nothing changed. Send this line to Claude.', r.t; end if;
  end loop;
end $s$;

create table if not exists public.kl_slim_skills (
  skill       text primary key check (skill ~ '^slim_[a-z0-9_]{1,30}$' and skill <> 'slim_autopilot'),
  max_units   int not null check (max_units >= 0),        -- per night
  max_rows    int not null check (max_rows >= 0),
  max_mb      int not null check (max_mb >= 0),
  halted      boolean not null default false,
  halt_reason text check (length(halt_reason) <= 300),
  halted_at   timestamptz
);
create table if not exists public.kl_slim_lock (
  one    boolean primary key default true check (one),
  token  uuid,
  run_id bigint,
  until  timestamptz not null default '-infinity'
);
create table if not exists public.kl_slim_runs (
  id          bigint generated always as identity primary key,
  mode        text not null check (mode in ('report', 'live', 'undo')),
  backup_at   timestamptz,
  status      text not null default 'running' check (status in ('running', 'ok', 'stopped', 'failed', 'died')),
  started_at  timestamptz not null default now(),
  finished_at timestamptz,
  summary     jsonb not null default '{}'::jsonb check (jsonb_typeof(summary) = 'object' and octet_length(summary::text) <= 16384)
);
create table if not exists public.kl_slim_steps (
  id           bigint generated always as identity primary key,
  run_id       bigint not null references public.kl_slim_runs(id),
  skill        text not null references public.kl_slim_skills(skill),
  unit         text not null check (unit ~ '^[A-Za-z0-9_./:-]{1,120}$'),
  state        text not null check (state in ('planned', 'archived', 'verified', 'changed', 'done', 'failed', 'undone')),
  rows_n       bigint not null default 0 check (rows_n >= 0),
  bytes_n      bigint not null default 0 check (bytes_n >= 0),
  sum_lines    text check (length(sum_lines) <= 64),        -- checksum of what is in the archive file
  sum_raw      text check (length(sum_raw) <= 64),          -- checksum of the exact rows
  archive_key  text check (archive_key like 'db-archive/v1/%' and length(archive_key) <= 300),
  archive_sha  text check (archive_sha ~ '^[0-9a-f]{64}$'),
  backup_night date,
  info         jsonb not null default '{}'::jsonb check (jsonb_typeof(info) = 'object' and octet_length(info::text) <= 8192),
  error        text check (length(error) <= 300),
  tries        int not null default 0,
  created_at   timestamptz not null default now(),
  changed_at   timestamptz,
  updated_at   timestamptz not null default now(),
  unique (skill, unit)
);
create table if not exists public.kl_slim_daily (
  day         date primary key,
  db_mb       numeric not null,
  lessons_mb  numeric,
  students_mb numeric,
  active_7d   int,
  dead_mb     numeric
);

do $r$
declare t text;
begin
  foreach t in array array['kl_slim_skills', 'kl_slim_lock', 'kl_slim_runs', 'kl_slim_steps', 'kl_slim_daily'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated, service_role', t);
  end loop;
end $r$;

insert into public.kl_slim_lock (one) values (true) on conflict do nothing;
insert into public.kl_slim_skills (skill, max_units, max_rows, max_mb) values
  ('slim_lessons', 1, 50000, 60),        -- A: one module a night
  ('slim_old_v1', 1, 50000, 60),         -- B: one module a night
  ('slim_leftovers', 5, 5000, 30),       -- C
  ('slim_raw', 40, 500000, 200),         -- D: a unit = one day of one table
  ('slim_logs', 160, 500000, 200),       -- E
  ('slim_brain', 0, 0, 0)                -- F: nothing to do today (no old Brain detail in this database)
on conflict (skill) do nothing;
insert into public.app_config (key, value)
  select k, 'false'::jsonb from unnest(array['slim_autopilot', 'slim_lessons', 'slim_old_v1', 'slim_leftovers', 'slim_raw', 'slim_logs', 'slim_brain']) k
on conflict (key) do nothing;

-- Refusals carry a code, because the program shows codes only (public log). The list is in docs/claude/AUTOPILOT_INTERFACE.md.
create or replace function public._slim_no(p_code text, p_text text)
returns void language plpgsql set search_path = pg_catalog, pg_temp as $f$
begin raise exception '%', p_text using errcode = p_code; end $f$;

create or replace function public._slim_on(p_skill text)
returns boolean language sql stable security definer set search_path = pg_catalog, pg_temp as $f$
-- both switches exactly true, skill known and not halted. Anything else = off.
  select coalesce((select c.value = 'true'::jsonb from public.app_config c where c.key = 'slim_autopilot'), false)
     and coalesce((select c.value = 'true'::jsonb from public.app_config c where c.key = p_skill), false)
     and exists (select 1 from public.kl_slim_skills s where s.skill = p_skill and not s.halted)
$f$;

create or replace function public.slim_db_mb()
returns numeric language sql stable security definer set search_path = pg_catalog, pg_temp as $f$
  select round(sum(pg_database_size(d.oid)) / 1048576.0, 1) from pg_database d where has_database_privilege(d.oid, 'CONNECT')
$f$;

create or replace function public.slim_build_share(p_build int, p_days int default 7)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, pg_temp set statement_timeout = '60s' as $f$
-- Share of the students active in the last p_days (they studied, or their app reported) whose newest reported app is p_build or newer.
-- A student without a report counts as OLD (apps before 21 do not report). Fewer than 20 active students, a missing table or an odd
-- question = share null = every gate stays closed.
declare v_all int; v_new int; v_from date := (now() at time zone 'Africa/Algiers')::date - (p_days - 1);
begin
  if p_build is null or p_days is null or p_days not between 1 and 31 or to_regclass('public.kl_app_seen') is null or to_regclass('public.study_daily') is null then
    return jsonb_build_object('active', null, 'new', null, 'share', null); end if;
  execute 'with a as (select user_id from public.study_daily where day >= $1 union select user_id from public.kl_app_seen where day >= $1),
                b as (select user_id, (array_agg(build order by day desc, build))[1] as build from public.kl_app_seen where day >= $1 group by user_id)
           select count(*), count(*) filter (where b.build >= $2) from a left join b using (user_id)' into v_all, v_new using v_from, p_build;
  return jsonb_build_object('active', v_all, 'new', v_new, 'share', case when v_all >= 20 then round(v_new::numeric / v_all, 4) end);
end $f$;

-- ---------------------------------------------------------------- one run
create or replace function public.slim_begin(p_mode text, p_backup_at timestamptz default null)
returns jsonb language plpgsql volatile security definer set search_path = pg_catalog, pg_temp set lock_timeout = '5s' as $f$
-- Takes the lock for 60 minutes (each step makes it longer). Another run is working: {"ok": false, "why": "busy"}.
declare v_token uuid := gen_random_uuid(); v_run bigint; l public.kl_slim_lock;
begin
  select * into l from public.kl_slim_lock where one for update;
  if not found then perform public._slim_no('KL001', 'the lock line is missing'); end if;
  if l.until > now() then return jsonb_build_object('ok', false, 'why', 'busy', 'until', l.until); end if;
  update public.kl_slim_runs set status = 'died', finished_at = now() where status = 'running';      -- its lock has run out
  insert into public.kl_slim_runs (mode, backup_at) values (p_mode, p_backup_at) returning id into v_run;
  update public.kl_slim_lock set token = v_token, run_id = v_run, until = now() + interval '60 minutes' where one;
  return jsonb_build_object('ok', true, 'run', v_run, 'token', v_token);
end $f$;

create or replace function public._slim_run(p_token uuid, p_mode text)
returns bigint language plpgsql volatile security definer set search_path = pg_catalog, pg_temp set lock_timeout = '5s' as $f$
-- the caller must hold the lock now; keeps it locked until the end of this transaction, and makes it 60 minutes long again
declare l public.kl_slim_lock; m text;
begin
  select * into l from public.kl_slim_lock where one for update;
  if not found or p_token is null or l.token is distinct from p_token or l.until <= now() then perform public._slim_no('KL001', 'lock lost'); end if;
  select mode into m from public.kl_slim_runs where id = l.run_id and status = 'running';
  if m is null or (p_mode is not null and m <> p_mode) then perform public._slim_no('KL010', 'wrong mode for this'); end if;
  update public.kl_slim_lock set until = now() + interval '60 minutes' where one;
  return l.run_id;
end $f$;

create or replace function public.slim_end(p_token uuid, p_status text, p_summary jsonb default '{}'::jsonb)
returns jsonb language plpgsql volatile security definer set search_path = pg_catalog, pg_temp as $f$
declare v_run bigint;
begin
  if p_status not in ('ok', 'stopped', 'failed') then perform public._slim_no('KL004', 'unknown end'); end if;
  if p_summary::text ~* '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' then perform public._slim_no('KL007', 'a summary never holds an id'); end if;
  v_run := public._slim_run(p_token, null);
  update public.kl_slim_runs set status = p_status, finished_at = now(), summary = coalesce(p_summary, '{}'::jsonb) where id = v_run;
  update public.kl_slim_lock set token = null, until = '-infinity' where one;
  return jsonb_build_object('ok', true);
end $f$;

-- ---------------------------------------------------------------- the journal
create or replace function public.slim_step(p_token uuid, p_skill text, p_unit text, p_state text, p_data jsonb default '{}'::jsonb)
returns jsonb language plpgsql volatile security definer set search_path = pg_catalog, pg_temp as $f$
-- planned -> archived -> verified, and changed -> done. "changed" is written ONLY by the function that made the change (_slim_changed).
-- Planning again is allowed while nothing was changed. A unit that is done, failed or undone is refused.
declare v_run bigint; s public.kl_slim_steps;
begin
  v_run := public._slim_run(p_token, 'live');
  if p_state <> 'done' and not public._slim_on(p_skill) then perform public._slim_no('KL002', 'switched off or halted'); end if;
  select * into s from public.kl_slim_steps where skill = p_skill and unit = p_unit for update;
  if p_state = 'planned' then
    if s.id is not null and s.state not in ('planned', 'archived', 'verified') then perform public._slim_no('KL004', 'this unit is ' || s.state); end if;
    insert into public.kl_slim_steps as k (run_id, skill, unit, state, rows_n, bytes_n, info, tries)
      values (v_run, p_skill, p_unit, 'planned', coalesce((p_data ->> 'rows')::bigint, 0), coalesce((p_data ->> 'bytes')::bigint, 0), coalesce(p_data -> 'info', '{}'::jsonb), 1)
      on conflict (skill, unit) do update set run_id = v_run, state = 'planned', rows_n = excluded.rows_n, bytes_n = excluded.bytes_n, info = excluded.info, tries = k.tries + 1,
        sum_lines = null, sum_raw = null, archive_key = null, archive_sha = null, backup_night = null, error = null, updated_at = now()
      returning * into s;
  elsif p_state = 'archived' then
    if s.state is distinct from 'planned' or s.run_id <> v_run then perform public._slim_no('KL004', 'not planned in this run'); end if;
    if p_data ->> 'sum_lines' is null or p_data ->> 'archive_key' is null or p_data ->> 'archive_sha' is null or p_data ->> 'rows' is null then
      perform public._slim_no('KL006', 'archive facts missing'); end if;
    update public.kl_slim_steps set state = 'archived', rows_n = (p_data ->> 'rows')::bigint, bytes_n = coalesce((p_data ->> 'bytes')::bigint, bytes_n), sum_lines = p_data ->> 'sum_lines',
      sum_raw = p_data ->> 'sum_raw', archive_key = p_data ->> 'archive_key', archive_sha = p_data ->> 'archive_sha', backup_night = (p_data ->> 'backup_night')::date,
      updated_at = now() where id = s.id returning * into s;
  elsif p_state = 'verified' then
    -- p_data = what was computed from the file READ BACK from the archive
    if s.state is distinct from 'archived' or s.run_id <> v_run then perform public._slim_no('KL004', 'not archived in this run'); end if;
    if (p_data ->> 'rows')::bigint is distinct from s.rows_n or p_data ->> 'sum_lines' is distinct from s.sum_lines or p_data ->> 'archive_sha' is distinct from s.archive_sha then
      perform public._slim_no('KL006', 'the archive does not read back equal'); end if;
    update public.kl_slim_steps set state = 'verified', updated_at = now() where id = s.id returning * into s;
  elsif p_state = 'done' then
    if s.state is distinct from 'changed' then perform public._slim_no('KL004', 'not changed'); end if;
    update public.kl_slim_steps set state = 'done', error = null, updated_at = now() where id = s.id returning * into s;
  else
    perform public._slim_no('KL004', 'unknown state');
  end if;
  return jsonb_build_object('ok', true, 'id', s.id, 'state', s.state, 'tries', s.tries);
end $f$;

create or replace function public.slim_fail(p_token uuid, p_skill text, p_unit text, p_reason text)
returns jsonb language plpgsql volatile security definer set search_path = pg_catalog, pg_temp as $f$
-- A check failed: the skill is HALTED until a person clears it. Works also when the switch is off. A unit that was already changed stays
-- "changed" (that is the truth); any other open unit becomes "failed". p_unit may be null.
declare v_why text := left(regexp_replace(coalesce(p_reason, 'no reason given'), '[0-9a-fA-F]{8}-[0-9a-fA-F-]{27}', '(id)', 'g'), 300);
begin
  perform public._slim_run(p_token, null);
  update public.kl_slim_skills set halted = true, halt_reason = v_why, halted_at = now() where skill = p_skill;
  if not found then perform public._slim_no('KL007', 'unknown skill'); end if;
  update public.kl_slim_steps set state = case when state in ('changed', 'done') then state else 'failed' end, error = v_why, updated_at = now()
   where skill = p_skill and unit = p_unit and state <> 'undone';
  return jsonb_build_object('ok', true, 'halted', p_skill);
end $f$;

create or replace function public.slim_clear(p_skill text)
returns text language plpgsql volatile security definer set search_path = pg_catalog, pg_temp as $f$
-- ONLY for a person, in the SQL editor: the skill may work again from the next night. Failed units start from zero.
declare n int;
begin
  update public.kl_slim_skills set halted = false, halt_reason = null, halted_at = null where skill = p_skill;
  if not found then return 'unknown skill: ' || coalesce(p_skill, '(empty)'); end if;
  update public.kl_slim_steps set state = 'planned', error = null, updated_at = now() where skill = p_skill and state = 'failed';
  get diagnostics n = row_count;
  return p_skill || ' may work again. Units that start from zero: ' || n;
end $f$;

-- ---------------------------------------------------------------- for the functions that change something
create or replace function public._slim_guard(p_token uuid, p_skill text, p_unit text)
returns public.kl_slim_steps language plpgsql volatile security definer set search_path = pg_catalog, pg_temp as $f$
declare v_run bigint; s public.kl_slim_steps; k public.kl_slim_skills; b timestamptz; u int; r bigint; m numeric;
begin
  v_run := public._slim_run(p_token, 'live');
  select * into k from public.kl_slim_skills where skill = p_skill for update;
  if k.skill is null then perform public._slim_no('KL007', 'unknown skill'); end if;
  if k.halted then perform public._slim_no('KL003', 'halted'); end if;
  if not public._slim_on(p_skill) then perform public._slim_no('KL002', 'switched off'); end if;
  select backup_at into b from public.kl_slim_runs where id = v_run;
  if b is null or b < now() - interval '36 hours' or b > now() + interval '10 minutes' then perform public._slim_no('KL008', 'no fresh backup'); end if;
  select * into s from public.kl_slim_steps where skill = p_skill and unit = p_unit for update;
  if s.id is null or s.state <> 'verified' or s.run_id <> v_run then perform public._slim_no('KL004', 'not verified in this run'); end if;
  select count(*), coalesce(sum(rows_n), 0), coalesce(sum(bytes_n), 0) / 1048576.0 into u, r, m
    from public.kl_slim_steps where skill = p_skill and changed_at > now() - interval '20 hours';
  if u + 1 > k.max_units or r + s.rows_n > k.max_rows or m + s.bytes_n / 1048576.0 > k.max_mb then perform public._slim_no('KL005', 'night limit'); end if;
  return s;
end $f$;

create or replace function public._slim_changed(p_step bigint, p_info jsonb default '{}'::jsonb)
returns void language plpgsql volatile security definer set search_path = pg_catalog, pg_temp as $f$
begin
  update public.kl_slim_steps set state = 'changed', changed_at = now(), updated_at = now(), info = info || coalesce(p_info, '{}'::jsonb) where id = p_step and state = 'verified';
  if not found then perform public._slim_no('KL004', 'not verified'); end if;
end $f$;

create or replace function public._slim_undo_guard(p_token uuid, p_skill text, p_unit text)
returns public.kl_slim_steps language plpgsql volatile security definer set search_path = pg_catalog, pg_temp as $f$
-- undo works with the switches off and with a halted skill; it needs a run of mode "undo"
declare s public.kl_slim_steps;
begin
  perform public._slim_run(p_token, 'undo');
  select * into s from public.kl_slim_steps where skill = p_skill and unit = p_unit for update;
  if s.id is null or s.state not in ('changed', 'done') then perform public._slim_no('KL004', 'nothing to undo'); end if;
  return s;
end $f$;

create or replace function public._slim_undone(p_step bigint, p_info jsonb default '{}'::jsonb)
returns void language plpgsql volatile security definer set search_path = pg_catalog, pg_temp as $f$
-- an undone unit is never touched again by the autopilot
begin
  update public.kl_slim_steps set state = 'undone', updated_at = now(), info = info || coalesce(p_info, '{}'::jsonb) where id = p_step and state in ('changed', 'done');
  if not found then perform public._slim_no('KL004', 'nothing to undo'); end if;
end $f$;

-- ---------------------------------------------------------------- sizes, forecast, state (totals only)
create or replace function public.slim_daily()
returns jsonb language plpgsql volatile security definer set search_path = pg_catalog, pg_temp set statement_timeout = '30s' as $f$
-- One line for today (UTC); asked twice = the same line. Then the growth of the last 28 days: needs 14 days, else "weeks" is null.
declare h jsonb; v_dead numeric; v_day date := (now() at time zone 'UTC')::date; v_n int; v_slope numeric; v_mb numeric; v_bloat jsonb;
begin
  if to_regprocedure('public.db_health()') is not null then execute 'select public.db_health()' into h; end if;
  v_mb := public.slim_db_mb();
  -- room inside the tables that Postgres keeps for later rows (a careful guess from its own statistics; no table is read)
  select coalesce(round(sum(x.free) / 1048576.0, 1), 0),
         jsonb_agg(jsonb_build_object('t', x.relname, 'mb', round(x.free / 1048576.0)) order by x.free desc) filter (where x.free > 20 * 1048576 and x.free > 0.3 * x.size)
    into v_dead, v_bloat
    from (select c.relname, pg_total_relation_size(c.oid) as size,
                 greatest(0, pg_relation_size(c.oid) - greatest(c.reltuples, 0) * 1.1 * (32 + coalesce((select sum(p.avg_width * (1 - p.null_frac)) from pg_stats p where p.schemaname = n.nspname and p.tablename = c.relname), 0)))::numeric
                 + greatest(0, coalesce(pg_relation_size(nullif(c.reltoastrelid, 0)), 0) - coalesce((select o.n_live_tup from pg_stat_all_tables o where o.relid = c.reltoastrelid), 0) * 2100)::numeric as free
            from pg_class c join pg_namespace n on n.oid = c.relnamespace where c.relkind = 'r' and n.nspname in ('public', 'auth') and c.reltuples >= 0) x;
  insert into public.kl_slim_daily as d (day, db_mb, lessons_mb, students_mb, active_7d, dead_mb)
    values (v_day, v_mb, (h ->> 'lessons_mb')::numeric, (h ->> 'students_mb')::numeric, (h ->> 'active_7d')::int, v_dead)
    on conflict (day) do nothing;
  select count(*), regr_slope(db_mb, day - v_day)::numeric into v_n, v_slope from public.kl_slim_daily where day > v_day - 28;
  return jsonb_build_object('db_mb', v_mb, 'dead_mb', v_dead, 'bloat', coalesce(v_bloat, '[]'::jsonb), 'days', v_n,
    'mb_per_week', case when v_n >= 14 then round(v_slope * 7, 2) end,
    'weeks_to_400', case when v_mb >= 400 then 0 when v_n >= 14 and v_slope * 7 >= 0.1 then least(floor((400 - v_mb) / (v_slope * 7)), 999) end);
end $f$;

create or replace function public.slim_state()
returns jsonb language sql stable security definer set search_path = pg_catalog, pg_temp as $f$
  select jsonb_build_object(
    'master', coalesce((select c.value = 'true'::jsonb from public.app_config c where c.key = 'slim_autopilot'), false),
    'busy', (select l.until > now() from public.kl_slim_lock l where l.one),
    'skills', (select jsonb_object_agg(s.skill, jsonb_build_object('on', public._slim_on(s.skill),
        'switch', coalesce((select c.value = 'true'::jsonb from public.app_config c where c.key = s.skill), false),
        'halted', s.halted, 'why', s.halt_reason, 'since', s.halted_at, 'max_units', s.max_units, 'max_rows', s.max_rows, 'max_mb', s.max_mb,
        'used', (select jsonb_build_object('units', count(*), 'rows', coalesce(sum(t.rows_n), 0), 'bytes', coalesce(sum(t.bytes_n), 0))
                   from public.kl_slim_steps t where t.skill = s.skill and t.changed_at > now() - interval '20 hours'),
        -- nights in a row (last 30 days) that were clean for this skill: the whole run ok, and nothing noted against the skill. For "safe to switch on"
        'clean', (select jsonb_build_object('nights', count(*), 'last', max(z.d)) from
            (select w.d, bool_and(w.ok) over (order by w.d desc) as ok from
              (select (r.started_at at time zone 'UTC')::date as d,
                      bool_and(r.status = 'ok' and jsonb_typeof(r.summary -> 'skills' -> s.skill) = 'object' and r.summary -> 'skills' -> s.skill ->> 'note' is null) as ok
                 from public.kl_slim_runs r where r.mode <> 'undo' and r.status <> 'running' and r.started_at > now() - interval '30 days' group by 1) w) z where z.ok),
        'states', (select coalesce(jsonb_object_agg(y.state, y.n), '{}'::jsonb) from (select t.state, count(*) as n from public.kl_slim_steps t where t.skill = s.skill group by 1) y)))
      from public.kl_slim_skills s),
    'last_run', (select to_jsonb(r) from (select id, mode, status, started_at, finished_at, summary from public.kl_slim_runs where mode <> 'undo' order by id desc limit 1) r),
    'last_good', (select max(finished_at) from public.kl_slim_runs where mode <> 'undo' and status = 'ok'))
$f$;

create or replace function public.slim_open_steps(p_skill text)
returns setof jsonb language sql stable security definer set search_path = pg_catalog, pg_temp as $f$
-- units that a crash left open, and the units nobody may plan again
  select jsonb_build_object('unit', unit, 'state', state, 'rows', rows_n, 'bytes', bytes_n, 'sum_lines', sum_lines, 'sum_raw', sum_raw, 'archive_key', archive_key,
    'archive_sha', archive_sha, 'backup_night', backup_night, 'info', info, 'tries', tries) from public.kl_slim_steps where skill = p_skill order by id
$f$;

-- ---------------------------------------------------------------- rights
do $g$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('_slim_no', '_slim_on', '_slim_run', '_slim_guard', '_slim_changed', '_slim_undo_guard', '_slim_undone', 'slim_clear',
                        'slim_db_mb', 'slim_build_share', 'slim_begin', 'slim_end', 'slim_step', 'slim_fail', 'slim_daily', 'slim_state', 'slim_open_steps') loop
    execute 'revoke all on function ' || f || ' from public, anon, authenticated, service_role';
    if exists (select 1 from pg_roles where rolname = 'kl_backup') then execute 'revoke all on function ' || f || ' from kl_backup'; end if;
    if f !~ '^(public\.)?_slim' and f !~ '^(public\.)?slim_clear\(' then execute 'grant execute on function ' || f || ' to service_role'; end if;
    if f ~ '^(public\.)?(slim_state|slim_db_mb|slim_build_share|slim_open_steps)\(' and exists (select 1 from pg_roles where rolname = 'kl_backup') then
      execute 'grant execute on function ' || f || ' to kl_backup'; end if;
  end loop;
end $g$;
commit;

select x.*, (x.students_blocked and x.server_ok and x.clear_is_human and x.backup_reads_only) as ready from (select
  (select count(*) from public.app_config where key like 'slim\_%' and value = 'true'::jsonb) as switches_on,
  (select count(*) from public.kl_slim_skills where halted) as halted,
  (select bool_and(relrowsecurity and not has_table_privilege('anon', oid, 'select') and not has_table_privilege('authenticated', oid, 'select')) from pg_class
    where relnamespace = 'public'::regnamespace and relname like 'kl\_slim\_%' and relkind = 'r')
   and not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname ~ '^_?slim_'
     and (has_function_privilege('anon', oid, 'execute') or has_function_privilege('authenticated', oid, 'execute'))) as students_blocked,
  has_function_privilege('service_role', 'public.slim_state()', 'execute') and has_function_privilege('service_role', 'public.slim_begin(text, timestamptz)', 'execute') as server_ok,
  not has_function_privilege('service_role', 'public.slim_clear(text)', 'execute') as clear_is_human,
  not exists (select 1 from pg_roles r, pg_proc p where r.rolname = 'kl_backup' and p.pronamespace = 'public'::regnamespace and p.proname ~ '^_?slim_'
     and has_function_privilege(r.oid, p.oid, 'execute') <> (p.proname in ('slim_state', 'slim_db_mb', 'slim_build_share', 'slim_open_steps'))) as backup_reads_only) x;
