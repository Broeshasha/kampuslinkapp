-- 241_TEST_DB_HEALTH.sql - run AFTER 240. Changes nothing: it ends with an error on purpose (all rolled back).
-- Expected last line: "DB HEALTH TEST: ALL 4 PASSED (rolled back on purpose)"
do $t$
declare v_ok int := 0; h jsonb; n int; t0 timestamptz := clock_timestamp();
begin
  if to_regprocedure('public.db_health()') is null then raise exception 'DB HEALTH TEST T1 FAILED: 240 has not run'; end if;
  h := public.db_health();
  -- T1: the size is the size Postgres gives, and the parts fit inside it
  if abs((h ->> 'db_mb')::numeric - (select sum(pg_database_size(d.oid)) / 1048576.0 from pg_database d where has_database_privilege(d.oid, 'CONNECT'))) > 5
     or (h ->> 'lessons_mb')::numeric + (h ->> 'students_mb')::numeric > (h ->> 'db_mb')::numeric + 1 then raise exception 'DB HEALTH TEST T1 FAILED: %', h; end if;
  v_ok := v_ok + 1;
  -- T2: five tables, biggest first; totals only (these six keys and nothing else)
  if jsonb_array_length(h -> 'top') <> 5 or (h #>> '{top,0,mb}')::numeric < (h #>> '{top,4,mb}')::numeric
     or (select array_agg(k order by k) from jsonb_object_keys(h) k) <> array['active_7d', 'db_mb', 'lessons_mb', 'mb_per_active', 'students_mb', 'top'] then raise exception 'DB HEALTH TEST T2 FAILED: %', h; end if;
  v_ok := v_ok + 1;
  -- T3: the number of active students is right
  select count(distinct user_id) into n from public.study_daily where day > (now() at time zone 'Africa/Algiers')::date - 7;
  if (h ->> 'active_7d')::int <> n then raise exception 'DB HEALTH TEST T3 FAILED'; end if;
  v_ok := v_ok + 1;
  -- T4: only the server may ask, and it is quick
  if has_function_privilege('anon', 'public.db_health()', 'execute') or has_function_privilege('authenticated', 'public.db_health()', 'execute')
     or not has_function_privilege('service_role', 'public.db_health()', 'execute') or clock_timestamp() - t0 > interval '10 seconds' then raise exception 'DB HEALTH TEST T4 FAILED'; end if;
  v_ok := v_ok + 1;
  raise exception 'DB HEALTH TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
