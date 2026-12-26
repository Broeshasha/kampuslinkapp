-- 248_SLIM_ROWS.sql  (founder + advisor 26 Dec 2026: old raw answers and old logs leave the database, after the archive is checked)
--
-- What it does: the functions of skill D (slim_raw) and skill E (slim_logs). Creating them moves and deletes NOTHING; both switches are off.
--   Only these tables, and only days of months whose LAST day is older than the keep time:
--     learn_quiz_attempts 90 days (35 when the database is above 350 MB) | kl_push_log, kl_channel_push_log, kl_nb_push_log, kl_notif_sends 90 | kl_app_seen 31
--   Accounts, progress, streak, coins, results, Brain state, lessons and the Kampus Store are not in the list. The list is in the code
--   (_slim_table): the job cannot add a table.
--   * slim_ready         : which days could go (counts only)
--   * slim_prepare       : gives each student of that day an archive number (SQL 242) and answers with count, checksums and the archive lines:
--                          number, day, answer. Never a student id, a row id or an exact time
--   * slim_rows_remove   : after _slim_guard (SQL 246). It takes the rows of one day out and, in the SAME transaction, makes the archive lines
--                          again from exactly these rows. One line different from the archive that was read back = everything stays.
--   Who may call: only the server key (service_role). The backup user kl_backup gets nothing from this file.
--   * slim_rows_restore  : undo. Puts one day back from the nightly backup (about 14 days long), only for accounts that still exist.
--   kl_notif_sends: its daily totals go to kl_notif_daily_stats first, exactly like notif_retention (SQL 153); undo takes them out again.
--   learn_quiz_attempts is refused until SQL 260 has run (the memory of first answers) and while the two functions that need it do not read it.
--   kl_notif_sends and kl_app_seen are refused while the older automatic delete can touch them (SQL 244 missing, or auto_delete_logs = true).
-- STOPS (changes nothing) when 242 or 246 has not run, or a table does not have the known columns.
-- Safe to run twice. Test: 249_TEST_SLIM_ROWS.sql. Rollback: 248_ROLLBACK_SLIM_ROWS.sql.
-- Expected result: tables = 6 | students_blocked = true | backup_user_blocked = true | ready = true
begin;
set local lock_timeout = '5s';

do $s$
declare r record; n int;
begin
  if to_regclass('public.kl_archive_numbers') is null then raise exception '248 STOPPED: run 242 first. Nothing changed.'; end if;
  if to_regprocedure('public._slim_guard(uuid, text, text)') is null then raise exception '248 STOPPED: run 246 first. Nothing changed.'; end if;
  for r in select * from (values
      ('learn_quiz_attempts', array['id', 'user_id', 'lesson_id', 'question_id', 'chosen_index', 'is_correct', 'created_at']),
      ('kl_push_log', array['user_id', 'sent_at', 'step', 'kind']), ('kl_channel_push_log', array['user_id', 'day', 'channel_id']), ('kl_nb_push_log', array['user_id', 'day']),
      ('kl_notif_sends', array['user_id', 'created_at', 'day', 'kind', 'form', 'variant_id', 'status', 'reason', 'lang', 'test', 'opened_at', 'studied_2h']),
      ('kl_app_seen', array['user_id', 'day', 'build', 'flags']),
      ('kl_notif_daily_stats', array['day', 'kind', 'form', 'variant_id', 'status', 'reason', 'test', 'n', 'opened', 'studied_2h'])) x(t, cols) loop
    select count(*) into n from information_schema.columns where table_schema = 'public' and table_name = r.t and column_name = any(r.cols);
    if n <> cardinality(r.cols) then raise exception '248 STOPPED: table % does not have the known columns. Nothing changed. Send this line to Claude.', r.t; end if;
  end loop;
end $s$;

create or replace function public._slim_table(p_table text, out skill text, out col text, out is_date boolean, out keep int, out cols text)
returns record language plpgsql stable security definer set search_path = pg_catalog, pg_temp as $f$
-- THE allowed list. cols = what the archive keeps besides the number and the day (UTC). Not in the list = refused.
begin
  select x.s, x.c, x.d, x.k, x.e into skill, col, is_date, keep, cols from (values
    ('learn_quiz_attempts', 'slim_raw', 'created_at', false, 90, ', t.lesson_id, t.question_id, t.chosen_index, t.is_correct, row_number() over (partition by t.user_id, t.question_id order by t.created_at, t.id)'),
    ('kl_push_log', 'slim_logs', 'sent_at', false, 90, ', t.step, t.kind'),
    ('kl_channel_push_log', 'slim_logs', 'day', true, 90, ', t.channel_id'),
    ('kl_nb_push_log', 'slim_logs', 'day', true, 90, ''),
    ('kl_notif_sends', 'slim_logs', 'created_at', false, 90, ', t.kind, t.form, t.variant_id, t.status, t.reason, t.lang, t.test, t.opened_at is not null, t.studied_2h'),
    ('kl_app_seen', 'slim_logs', 'day', true, 31, ', t.build, t.flags')) x(t, s, c, d, k, e) where x.t = p_table;
  if skill is null then perform public._slim_no('KL007', 'this table is not in the list'); end if;
  if p_table = 'learn_quiz_attempts' and public.slim_db_mb() > 350 then keep := 35; end if;
end $f$;

create or replace function public._slim_table_free(p_table text)
returns boolean language plpgsql stable security definer set search_path = pg_catalog, pg_temp as $f$
-- answers: false until SQL 260 is complete: the memory exists AND both live functions that need old answers read it.
-- two logs: false while the older automatic delete (SQL 153 / 186, switch of SQL 244) may work on the same table: never two at once
declare v boolean;
begin
  if p_table = 'learn_quiz_attempts' then
    return to_regclass('public.kl_answer_memory') is not null and to_regprocedure('public._slim_memory_add(date)') is not null and to_regprocedure('public._slim_memory_undo(date)') is not null
      and coalesce((select position('public.kl_answer_memory' in p.prosrc) > 0 from pg_proc p where p.oid = to_regprocedure('public._refresh_question_stats()')), false)
      and coalesce((select position('public._answer_left(' in p.prosrc) > 0 and position('public._answer_left_modules(' in p.prosrc) > 0
                      from pg_proc p where p.oid = to_regprocedure('public._push_batch_at(integer, timestamptz)')), false);
  end if;
  if p_table not in ('kl_notif_sends', 'kl_app_seen') then return true; end if;
  if to_regprocedure('public._auto_delete_on()') is null then return false; end if;
  execute 'select public._auto_delete_on()' into v;
  return v is false;
end $f$;

create or replace function public._slim_day_ok(p_day date, p_keep int)
returns boolean language sql stable set search_path = pg_catalog, pg_temp as $f$
-- the whole month of this day is older than the keep time
  select p_day is not null and p_keep >= 30 and (date_trunc('month', p_day) + interval '1 month - 1 day')::date < (now() at time zone 'UTC')::date - p_keep
$f$;

create or replace function public._slim_span(p_col text, p_is_date boolean, p_day date)
returns text language sql immutable set search_path = pg_catalog, pg_temp as $f$
  select case when p_is_date then format('t.%I = %L::date', p_col, p_day)
              else format('t.%I >= %L::timestamptz and t.%I < %L::timestamptz', p_col, p_day::text || ' 00:00+00', p_col, (p_day + 1)::text || ' 00:00+00') end
$f$;

create or replace function public._slim_unit(p_unit text, out tab text, out day date)
returns record language plpgsql immutable set search_path = pg_catalog, pg_temp as $f$
-- 'learn_quiz_attempts/2026-09-14'
begin
  if p_unit is null or p_unit !~ '^[a-z0-9_]+/[0-9]{4}-[0-9]{2}-[0-9]{2}$' then perform public._slim_no('KL007', 'unknown unit'); end if;
  tab := split_part(p_unit, '/', 1); day := split_part(p_unit, '/', 2)::date;
end $f$;

create or replace function public.slim_ready(p_skill text)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, pg_temp set timezone = 'UTC' set statement_timeout = '90s' as $f$
-- report: {"units": the days that are old enough [{"unit", "rows", "bytes"}], "open": tables, "closed": tables that may not go now}. Counts only; changes nothing.
-- One answer, not many lines: the server interface cuts lists after 1,000 lines without a word.
declare t text; x record; v_cut date; j jsonb; v_units jsonb := '[]'; v_open jsonb := '[]'; v_closed jsonb := '[]';
begin
  foreach t in array array['learn_quiz_attempts', 'kl_push_log', 'kl_channel_push_log', 'kl_nb_push_log', 'kl_notif_sends', 'kl_app_seen'] loop
    select * into x from public._slim_table(t);
    continue when x.skill <> p_skill;
    if not public._slim_table_free(t) then v_closed := v_closed || to_jsonb(t); continue; end if;
    v_open := v_open || to_jsonb(t);
    v_cut := date_trunc('month', ((now() at time zone 'UTC')::date - x.keep)::timestamp)::date;    -- first day of the month that stays
    execute format('select coalesce(jsonb_agg(jsonb_build_object(''unit'', %L || ''/'' || d, ''rows'', n, ''bytes'', b) order by d), ''[]'') from (select d, count(*) as n, sum(b) as b from (select %s as d, pg_column_size(t.*) + 60 as b from only public.%I t where t.%I < %L) z
        group by d order by d limit 400) y', t, case when x.is_date then format('t.%I', x.col) else format('(t.%I at time zone ''UTC'')::date', x.col) end, t, x.col, v_cut::text || case when x.is_date then '' else ' 00:00+00' end) into j;
    v_units := v_units || j;
  end loop;
  return jsonb_build_object('units', v_units, 'open', v_open, 'closed', v_closed);
end $f$;

create or replace function public.slim_prepare(p_token uuid, p_unit text)
returns jsonb language plpgsql volatile security definer set search_path = pg_catalog, pg_temp set timezone = 'UTC' set datestyle = 'ISO, MDY' set intervalstyle = 'postgres'
  set bytea_output = 'hex' set extra_float_digits = 1 set lock_timeout = '5s' set statement_timeout = '90s' as $f$
-- Gives archive numbers where missing, then in ONE statement (one moment in time): rows, checksum of the exact rows (the same sum as the nightly backup),
-- the archive lines and their checksum. Sorted by the random number: the order tells nothing.
declare u record; x record; n bigint; h text; g text; l bigint; b bigint; v_lines jsonb;
begin
  perform public._slim_run(p_token, 'live');
  select * into u from public._slim_unit(p_unit);
  select * into x from public._slim_table(u.tab);
  if not public._slim_on(x.skill) then perform public._slim_no('KL002', 'switched off or halted'); end if;
  if not public._slim_day_ok(u.day, x.keep) or not public._slim_table_free(u.tab) then perform public._slim_no('KL009', 'this day may not go'); end if;
  execute format('insert into public.kl_archive_numbers (user_id, num)
      select y.user_id, (''x'' || substr(replace(gen_random_uuid()::text, ''-'', ''''), 1, 12) || substr(gen_random_uuid()::text, 1, 1))::bit(52)::bigint
        from (select distinct t.user_id from only public.%I t where %s) y
       where not exists (select 1 from public.kl_archive_numbers a where a.user_id = y.user_id) on conflict (user_id) do nothing', u.tab, public._slim_span(x.col, x.is_date, u.day));
  execute format('select a.*, z.* from (select count(*), md5(string_agg(md5(t::text), '''' order by md5(t::text))), coalesce(sum(octet_length(t::text)), 0) from only public.%I t where %s) a,
      (select count(*), md5(string_agg(md5(line), '''' order by md5(line))), coalesce(jsonb_agg(line order by line), ''[]'') from public._slim_lines($1) line) z', u.tab, public._slim_span(x.col, x.is_date, u.day))
    into n, h, b, l, g, v_lines using p_unit;
  if l <> n then perform public._slim_no('KL006', 'a student without a number'); end if;
  return jsonb_build_object('rows', n, 'sum_raw', h, 'sum_lines', g, 'bytes', b, 'lines', v_lines);
end $f$;

create or replace function public._slim_lines(p_unit text)
returns setof text language plpgsql stable security definer set search_path = pg_catalog, pg_temp set timezone = 'UTC' set datestyle = 'ISO, MDY' as $f$
declare u record; x record;
begin
  select * into u from public._slim_unit(p_unit);
  select * into x from public._slim_table(u.tab);
  return query execute format('select jsonb_build_array(a.num, %L::date%s)::text from only public.%I t join public.kl_archive_numbers a on a.user_id = t.user_id where %s',
    u.day, x.cols, u.tab, public._slim_span(x.col, x.is_date, u.day));
end $f$;

create or replace function public.slim_rows_remove(p_token uuid, p_skill text, p_unit text)
returns jsonb language plpgsql volatile security definer set search_path = pg_catalog, pg_temp set timezone = 'UTC' set datestyle = 'ISO, MDY' set intervalstyle = 'postgres'
  set bytea_output = 'hex' set extra_float_digits = 1 set lock_timeout = '5s' set statement_timeout = '90s' as $f$
declare s public.kl_slim_steps; u record; x record; n bigint; l bigint; h text; g text; v_stats text := ''; v_mem int;
begin
  s := public._slim_guard(p_token, p_skill, p_unit);
  select * into u from public._slim_unit(p_unit);
  select * into x from public._slim_table(u.tab);
  if x.skill is distinct from p_skill then perform public._slim_no('KL007', 'this table belongs to another skill'); end if;
  if not public._slim_day_ok(u.day, x.keep) or not public._slim_table_free(u.tab) then perform public._slim_no('KL009', 'this day may not go'); end if;
  if s.rows_n < 1 or s.sum_raw is null or s.backup_night is null then perform public._slim_no('KL006', 'journal facts missing'); end if;
  if u.tab = 'kl_notif_sends' then
    v_stats := ', ins as (insert into public.kl_notif_daily_stats as d (day, kind, form, variant_id, status, reason, test, n, opened, studied_2h)
      select day, kind, coalesce(form, ''''), coalesce(variant_id, ''''), status, coalesce(reason, ''''), test, count(*), count(opened_at), count(*) filter (where studied_2h) from gone group by 1, 2, 3, 4, 5, 6, 7
      on conflict (day, kind, form, variant_id, status, reason, test) do update set n = d.n + excluded.n, opened = d.opened + excluded.opened, studied_2h = d.studied_2h + excluded.studied_2h returning 1)';
  end if;
  -- SQL 260: the first answers among these rows stay known. Same transaction: if the rows stay, this is taken back too
  if u.tab = 'learn_quiz_attempts' then execute 'select public._slim_memory_add($1)' into v_mem using u.day; end if;
  -- one statement: what is counted and summed here is exactly what was taken out
  execute format('with gone as (delete from only public.%I t where %s returning t.*)%s
      select (select count(*) from gone), (select md5(string_agg(md5(t::text), '''' order by md5(t::text))) from gone t), z.l, z.g
        from (select count(*) as l, md5(string_agg(md5(line), '''' order by md5(line))) as g
                from (select jsonb_build_array(a.num, %L::date%s)::text as line from gone t join public.kl_archive_numbers a on a.user_id = t.user_id) y) z',
    u.tab, public._slim_span(x.col, x.is_date, u.day), v_stats, u.day, x.cols) into n, h, l, g;
  if n <> s.rows_n or l <> s.rows_n or h is distinct from s.sum_raw or g is distinct from s.sum_lines then
    perform public._slim_no('KL006', 'the rows are not the rows in the archive: nothing removed'); end if;
  perform public._slim_changed(s.id, jsonb_strip_nulls(jsonb_build_object('removed', n, 'remembered', v_mem)));
  return jsonb_build_object('ok', true, 'removed', n);
end $f$;

create or replace function public.slim_rows_left(p_unit text)
returns bigint language plpgsql stable security definer set search_path = pg_catalog, pg_temp set timezone = 'UTC' as $f$
declare u record; x record; n bigint;
begin
  select * into u from public._slim_unit(p_unit);
  select * into x from public._slim_table(u.tab);
  execute format('select count(*) from only public.%I t where %s', u.tab, public._slim_span(x.col, x.is_date, u.day)) into n;
  return n;
end $f$;

create or replace function public.slim_rows_restore(p_token uuid, p_skill text, p_unit text, p_cols text[], p_rows jsonb)
returns jsonb language plpgsql volatile security definer set search_path = pg_catalog, pg_temp set timezone = 'UTC' set datestyle = 'ISO, MDY' set intervalstyle = 'postgres'
  set bytea_output = 'hex' set extra_float_digits = 1 set lock_timeout = '5s' set statement_timeout = '90s' as $f$
-- p_rows = [[value or null, ...], ...] as text, in the order of p_cols: the rows of this day out of the nightly backup.
declare s public.kl_slim_steps; u record; x record; n bigint; h text; v_vals text; v_names text; v_known int; v_total int;
begin
  s := public._slim_undo_guard(p_token, p_skill, p_unit);
  select * into u from public._slim_unit(p_unit);
  select * into x from public._slim_table(u.tab);
  if x.skill is distinct from p_skill then perform public._slim_no('KL007', 'this table belongs to another skill'); end if;
  if public.slim_rows_left(p_unit) <> 0 then perform public._slim_no('KL006', 'this day is not empty'); end if;
  select string_agg(format('%I', a.attname), ', ' order by c.o), string_agg(format('(r.v ->> %s)::%s', c.o - 1, format_type(a.atttypid, a.atttypmod)), ', ' order by c.o), count(*)
    into v_names, v_vals, v_known from unnest(p_cols) with ordinality c(name, o)
    join pg_attribute a on a.attrelid = format('public.%I', u.tab)::regclass and a.attname = c.name and a.attnum > 0 and not a.attisdropped and a.attgenerated = '';
  select count(*) into v_total from pg_attribute a where a.attrelid = format('public.%I', u.tab)::regclass and a.attnum > 0 and not a.attisdropped and a.attgenerated = '';
  if v_known <> cardinality(p_cols) or v_known <> v_total or jsonb_typeof(p_rows) <> 'array' then perform public._slim_no('KL006', 'the columns of the backup are not the columns of today'); end if;
  execute format('insert into public.%I (%s) overriding system value select %s from jsonb_array_elements($1) r(v)
      where exists (select 1 from public.profiles p where p.id = (r.v ->> %s)::uuid)', u.tab, v_names, v_vals, array_position(p_cols, 'user_id') - 1) using p_rows;
  execute format('select count(*), md5(string_agg(md5(t::text), '''' order by md5(t::text))) from only public.%I t where %s', u.tab, public._slim_span(x.col, x.is_date, u.day)) into n, h;
  -- fewer = accounts deleted since; the same number must be exactly the same rows
  if n > s.rows_n or (n = s.rows_n and h is distinct from s.sum_raw) then perform public._slim_no('KL006', 'not the rows that were removed: nothing put back'); end if;
  if u.tab = 'learn_quiz_attempts' then execute 'select public._slim_memory_undo($1)' using u.day; end if;
  if u.tab = 'kl_notif_sends' then
    -- the totals that slim_rows_remove added go out again (rows of accounts deleted since stay counted, like everywhere)
    with g as (select t.day, t.kind, coalesce(t.form, '') as form, coalesce(t.variant_id, '') as variant_id, t.status, coalesce(t.reason, '') as reason, t.test,
                      count(*)::int as n, count(t.opened_at)::int as opened, (count(*) filter (where t.studied_2h))::int as studied
                 from public.kl_notif_sends t where t.created_at >= u.day::timestamp at time zone 'UTC' and t.created_at < (u.day + 1)::timestamp at time zone 'UTC' group by 1, 2, 3, 4, 5, 6, 7)
    update public.kl_notif_daily_stats d set n = d.n - g.n, opened = d.opened - g.opened, studied_2h = d.studied_2h - g.studied from g
     where (d.day, d.kind, d.form, d.variant_id, d.status, d.reason, d.test) = (g.day, g.kind, g.form, g.variant_id, g.status, g.reason, g.test);
    delete from public.kl_notif_daily_stats d where d.n <= 0 and d.day in (select t.day from public.kl_notif_sends t
      where t.created_at >= u.day::timestamp at time zone 'UTC' and t.created_at < (u.day + 1)::timestamp at time zone 'UTC');
  end if;
  perform public._slim_undone(s.id, jsonb_build_object('put_back', n));
  return jsonb_build_object('ok', true, 'put_back', n, 'accounts_gone_rows', s.rows_n - n);
end $f$;

do $g$
declare f text;
begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('_slim_table', '_slim_table_free', '_slim_day_ok', '_slim_span', '_slim_unit', '_slim_lines', 'slim_ready', 'slim_prepare', 'slim_rows_remove', 'slim_rows_left', 'slim_rows_restore') loop
    execute 'revoke all on function ' || f || ' from public, anon, authenticated, service_role';
    if exists (select 1 from pg_roles where rolname = 'kl_backup') then execute 'revoke all on function ' || f || ' from kl_backup'; end if;
    if f !~ '^(public\.)?_slim' then execute 'grant execute on function ' || f || ' to service_role'; end if;
  end loop;
end $g$;
commit;

select x.*, (x.tables = 6 and x.students_blocked and x.backup_user_blocked) as ready from (select
  (select count(*) from unnest(array['learn_quiz_attempts', 'kl_push_log', 'kl_channel_push_log', 'kl_nb_push_log', 'kl_notif_sends', 'kl_app_seen']) t, public._slim_table(t)) as tables,
  not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname ~ '^_?slim_'
     and (has_function_privilege('anon', oid, 'execute') or has_function_privilege('authenticated', oid, 'execute'))) as students_blocked,
  not exists (select 1 from pg_roles r, pg_proc p where r.rolname = 'kl_backup' and p.pronamespace = 'public'::regnamespace and p.proname ~ '^_?slim_'
     and p.proname not in ('slim_state', 'slim_db_mb', 'slim_build_share', 'slim_open_steps') and has_function_privilege(r.oid, p.oid, 'execute')) as backup_user_blocked) x;
