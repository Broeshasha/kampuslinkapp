-- 247_TEST_SLIM_CORE.sql - run AFTER 246. Changes nothing: it ends with an error on purpose (all rolled back).
-- It uses only the autopilot's own tables. No lesson, answer or account is touched.
-- Expected last line: "SLIM CORE TEST: ALL 10 PASSED (rolled back on purpose)"
do $t$
declare v_ok int := 0; b jsonb; k uuid; k2 uuid; s record; v_sha text := repeat('a', 64); v_code text; i int; j jsonb;
begin
  if to_regprocedure('public.slim_begin(text, timestamptz)') is null then raise exception 'SLIM CORE TEST T1 FAILED: 246 has not run'; end if;
  set local lock_timeout = '5s';
  if (select until > now() from public.kl_slim_lock) then raise exception 'SLIM CORE TEST: the autopilot works right now. Try again in an hour. Nothing changed.'; end if;
  -- T1: students cannot read a table or call a function; a halt can only be cleared by a person
  if exists (select 1 from pg_class where relnamespace = 'public'::regnamespace and relname like 'kl\_slim\_%' and relkind = 'r'
       and (not relrowsecurity or has_table_privilege('anon', oid, 'select') or has_table_privilege('authenticated', oid, 'select') or has_table_privilege('service_role', oid, 'update')))
     or exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname ~ '^_?slim_'
       and (has_function_privilege('anon', oid, 'execute') or has_function_privilege('authenticated', oid, 'execute')
            or ((proname like '\_%' or proname = 'slim_clear') and has_function_privilege('service_role', oid, 'execute'))))
    then raise exception 'SLIM CORE TEST T1 FAILED'; end if;
  -- T1b: exact lists. Server key = every slim_ function but slim_clear, no helper. Backup user = the four that read, no other right anywhere
  if exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname ~ '^_?slim_'
       and has_function_privilege('service_role', oid, 'execute') <> (proname !~ '^_' and proname <> 'slim_clear')) then raise exception 'SLIM CORE TEST T1 FAILED: server list'; end if;
  if exists (select 1 from pg_roles where rolname = 'kl_backup') then
    if (select array_agg(proname::text order by proname) from pg_proc where pronamespace = 'public'::regnamespace and proname ~ '^_?slim_' and has_function_privilege('kl_backup', oid, 'execute'))
         is distinct from array['slim_build_share', 'slim_db_mb', 'slim_open_steps', 'slim_state'] then raise exception 'SLIM CORE TEST T1 FAILED: backup list'; end if;
    -- a function with owner rights that students cannot call, but the backup user can: only those four and the size report (SQL 240)
    if exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef and has_function_privilege('kl_backup', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')
         and p.proname not in ('slim_build_share', 'slim_db_mb', 'slim_open_steps', 'slim_state', 'db_health')) then raise exception 'SLIM CORE TEST T1 FAILED: backup user, other function'; end if;
    if exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace where c.relkind in ('r', 'p', 'v') and n.nspname in ('public', 'auth', 'storage') and has_table_privilege('kl_backup', c.oid, 'insert, update, delete, truncate'))
       or exists (select 1 from pg_auth_members m where m.member = 'kl_backup'::regrole and m.roleid <> 'pg_read_all_data'::regrole)
       or (select rolsuper or rolcreaterole or rolcreatedb from pg_roles where rolname = 'kl_backup') then raise exception 'SLIM CORE TEST T1 FAILED: backup user can write'; end if;
  end if;
  v_ok := v_ok + 1;
  -- T2: everything off, missing or odd = off; only the exact value true is on
  update public.kl_slim_skills set halted = false, max_units = 2, max_rows = 100, max_mb = 1 where skill = 'slim_raw';
  delete from public.app_config where key = 'slim_autopilot';
  update public.app_config set value = 'true'::jsonb where key = 'slim_raw';
  if public._slim_on('slim_raw') then raise exception 'SLIM CORE TEST T2 FAILED: missing'; end if;
  insert into public.app_config (key, value) values ('slim_autopilot', '"true"'::jsonb);
  if public._slim_on('slim_raw') then raise exception 'SLIM CORE TEST T2 FAILED: text'; end if;
  update public.app_config set value = 'true'::jsonb where key = 'slim_autopilot';
  if not public._slim_on('slim_raw') or public._slim_on('slim_nothing') or public._slim_on(null) then raise exception 'SLIM CORE TEST T2 FAILED: on'; end if;
  v_ok := v_ok + 1;
  -- T3: two runs at once
  b := public.slim_begin('live', now()); k := (b ->> 'token')::uuid;
  if not (b ->> 'ok')::boolean or (public.slim_begin('live', now()) ->> 'why') is distinct from 'busy' then raise exception 'SLIM CORE TEST T3 FAILED'; end if;
  v_ok := v_ok + 1;
  -- T4: the order of the steps cannot be broken, and what is read back must be equal
  perform public.slim_step(k, 'slim_raw', 'test_unit_1', 'planned', '{"rows": 60, "bytes": 1000}');
  foreach i in array array[1, 2, 3, 4, 5] loop
    v_code := null;
    begin
      if i = 1 then perform public.slim_step(k, 'slim_raw', 'test_unit_1', 'verified');
      elsif i = 2 then perform public.slim_step(k, 'slim_raw', 'test_unit_1', 'done');
      elsif i = 3 then perform public._slim_guard(k, 'slim_raw', 'test_unit_1');
      elsif i = 4 then perform public.slim_step(gen_random_uuid(), 'slim_raw', 'test_unit_1', 'planned');
      else
        perform public.slim_step(k, 'slim_raw', 'test_unit_1', 'archived', jsonb_build_object('rows', 60, 'sum_lines', 'x', 'archive_sha', v_sha, 'archive_key', 'db-archive/v1/test'));
        perform public.slim_step(k, 'slim_raw', 'test_unit_1', 'verified', jsonb_build_object('rows', 59, 'sum_lines', 'x', 'archive_sha', v_sha));
      end if;
    exception when others then v_code := sqlstate; end;
    if v_code is distinct from (array['KL004', 'KL004', 'KL004', 'KL001', 'KL006'])[i] then raise exception 'SLIM CORE TEST T4 FAILED: % %', i, v_code; end if;
  end loop;
  perform public.slim_step(k, 'slim_raw', 'test_unit_1', 'archived', jsonb_build_object('rows', 60, 'sum_lines', 'x', 'archive_sha', v_sha, 'archive_key', 'db-archive/v1/test'));
  perform public.slim_step(k, 'slim_raw', 'test_unit_1', 'verified', jsonb_build_object('rows', 60, 'sum_lines', 'x', 'archive_sha', v_sha));
  s := public._slim_guard(k, 'slim_raw', 'test_unit_1');
  v_ok := v_ok + 1;
  -- T5: switch off in the middle, old backup, halted: each closes the door at once
  foreach i in array array[1, 2, 3, 4] loop
    v_code := null;
    begin
      if i = 1 then update public.app_config set value = 'false'::jsonb where key = 'slim_autopilot';
      elsif i = 2 then update public.kl_slim_runs set backup_at = now() - interval '37 hours' where id = s.run_id;
      elsif i = 3 then update public.kl_slim_runs set backup_at = null where id = s.run_id;
      else update public.kl_slim_skills set halted = true where skill = 'slim_raw'; end if;
      perform public._slim_guard(k, 'slim_raw', 'test_unit_1');
    exception when others then v_code := sqlstate; end;                                      -- the change above is rolled back too
    if v_code is distinct from (array['KL002', 'KL008', 'KL008', 'KL003'])[i] then raise exception 'SLIM CORE TEST T5 FAILED: % %', i, v_code; end if;
  end loop;
  v_ok := v_ok + 1;
  -- T6: changed -> done, and a finished unit is never planned again
  perform public._slim_changed(s.id, '{"a": 1}');
  perform public.slim_step(k, 'slim_raw', 'test_unit_1', 'done');
  v_code := null;
  begin perform public.slim_step(k, 'slim_raw', 'test_unit_1', 'planned'); exception when others then v_code := sqlstate; end;
  if v_code is distinct from 'KL004' then raise exception 'SLIM CORE TEST T6 FAILED: %', v_code; end if;
  v_ok := v_ok + 1;
  -- T7: night limit (60 + 60 rows > 100)
  perform public.slim_step(k, 'slim_raw', 'test_unit_2', 'planned', '{"rows": 60, "bytes": 1000}');
  perform public.slim_step(k, 'slim_raw', 'test_unit_2', 'archived', jsonb_build_object('rows', 60, 'sum_lines', 'x', 'archive_sha', v_sha, 'archive_key', 'db-archive/v1/test'));
  perform public.slim_step(k, 'slim_raw', 'test_unit_2', 'verified', jsonb_build_object('rows', 60, 'sum_lines', 'x', 'archive_sha', v_sha));
  v_code := null;
  begin perform public._slim_guard(k, 'slim_raw', 'test_unit_2'); exception when others then v_code := sqlstate; end;
  if v_code is distinct from 'KL005' then raise exception 'SLIM CORE TEST T7 FAILED: %', v_code; end if;
  v_ok := v_ok + 1;
  -- T8: a failed check halts the skill, keeps "done" units, hides ids; a person clears it
  perform public.slim_fail(k, 'slim_raw', 'test_unit_2', 'test ' || gen_random_uuid());
  if public._slim_on('slim_raw') or (select state from public.kl_slim_steps where unit = 'test_unit_2') <> 'failed' or (select state from public.kl_slim_steps where unit = 'test_unit_1') <> 'done'
     or (select halt_reason from public.kl_slim_skills where skill = 'slim_raw') <> 'test (id)' then raise exception 'SLIM CORE TEST T8 FAILED'; end if;
  perform public.slim_clear('slim_raw');
  if not public._slim_on('slim_raw') or (select state from public.kl_slim_steps where unit = 'test_unit_2') <> 'planned' then raise exception 'SLIM CORE TEST T8 FAILED: clear'; end if;
  v_ok := v_ok + 1;
  -- T9: a run that died: the next one can start only when the lock has run out, and the old key is worth nothing
  update public.kl_slim_lock set until = now() - interval '1 second';
  b := public.slim_begin('undo'); k2 := (b ->> 'token')::uuid;
  if (select status from public.kl_slim_runs where id = s.run_id) <> 'died' then raise exception 'SLIM CORE TEST T9 FAILED'; end if;
  v_code := null;
  begin perform public.slim_end(k, 'ok'); exception when others then v_code := sqlstate; end;
  if v_code is distinct from 'KL001' then raise exception 'SLIM CORE TEST T9 FAILED: %', v_code; end if;
  s := public._slim_undo_guard(k2, 'slim_raw', 'test_unit_1'); perform public._slim_undone(s.id);
  perform public.slim_end(k2, 'ok', '{"units": 1}');
  if (select until > now() from public.kl_slim_lock) then raise exception 'SLIM CORE TEST T9 FAILED: lock'; end if;
  v_ok := v_ok + 1;
  -- T10: sizes, forecast and state answer; too few students or an odd question = share unknown = closed
  delete from public.kl_slim_daily;
  insert into public.kl_slim_daily (day, db_mb) select (now() at time zone 'UTC')::date - n, public.slim_db_mb() - n from generate_series(1, 27) n;
  j := public.slim_daily();
  if (j ->> 'days')::int <> 28 or (j ->> 'mb_per_week')::numeric not between 6.9 and 7.1 or (public.slim_daily() ->> 'days')::int <> 28 then raise exception 'SLIM CORE TEST T10 FAILED: %', j; end if;
  if public.slim_build_share(22, 99) ->> 'share' is not null or public.slim_build_share(null) ->> 'share' is not null
     or coalesce((public.slim_build_share(99999) ->> 'share')::numeric, 0) <> 0 or public.slim_state() -> 'skills' -> 'slim_raw' is null then raise exception 'SLIM CORE TEST T10 FAILED'; end if;
  v_ok := v_ok + 1;
  raise exception 'SLIM CORE TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
