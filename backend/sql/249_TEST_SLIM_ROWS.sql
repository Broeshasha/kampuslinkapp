-- 249_TEST_SLIM_ROWS.sql - run AFTER 248. Changes nothing: it ends with an error on purpose (all rolled back).
-- It uses two made-up accounts and made-up rows of the year 2001 that exist only inside this test. No real student is touched.
-- Expected last line: "SLIM ROWS TEST: ALL 8 PASSED (rolled back on purpose)"
do $t$
declare v_ok int := 0; a uuid := gen_random_uuid(); c uuid := gen_random_uuid(); b jsonb; k uuid; p jsonb; t text; v_unit text; v_code text; i int; n int; m int;
  v_sha text := repeat('b', 64); v_cols text[]; v_rows jsonb; v_all jsonb := '{}'::jsonb; v_colmap jsonb := '{}'::jsonb; v_les bigint; v_q bigint; v_sk text; v_line text; v_raw jsonb := '{}'::jsonb;
  v_tabs text[] := array['learn_quiz_attempts', 'kl_push_log', 'kl_channel_push_log', 'kl_nb_push_log', 'kl_notif_sends', 'kl_app_seen'];
begin
  if to_regprocedure('public.slim_rows_remove(uuid, text, text)') is null then raise exception 'SLIM ROWS TEST T1 FAILED: 248 has not run'; end if;
  set local lock_timeout = '5s'; set local timezone = 'UTC'; set local datestyle = 'ISO, MDY';
  if (select until > now() from public.kl_slim_lock) then raise exception 'SLIM ROWS TEST: the autopilot works right now. Try again in an hour. Nothing changed.'; end if;
  -- T1: rights
  if exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname ~ '^_?slim_' and (has_function_privilege('anon', oid, 'execute') or has_function_privilege('authenticated', oid, 'execute')))
     then raise exception 'SLIM ROWS TEST T1 FAILED'; end if;
  v_ok := v_ok + 1;
  -- T2: only the list; everything that must never go is refused
  foreach t in array array['profiles', 'study_daily', 'live_results', 'kl_xp_spend', 'brain_skill_state', 'learn_lessons', 'ks_orders', 'users', 'kl_archive_numbers'] loop
    v_code := null;
    begin perform public._slim_table(t); exception when others then v_code := sqlstate; end;
    if v_code is distinct from 'KL007' then raise exception 'SLIM ROWS TEST T2 FAILED: %', t; end if;
  end loop;
  if public._slim_day_ok((now() at time zone 'UTC')::date - 31, 90) or public._slim_day_ok('2001-01-10', 5) or not public._slim_day_ok('2001-01-10', 90) then raise exception 'SLIM ROWS TEST T2 FAILED: days'; end if;
  v_ok := v_ok + 1;
  -- made-up rows
  insert into auth.users (id) values (a), (c);
  insert into public.profiles (id) values (a), (c) on conflict (id) do nothing;
  select q.lesson_id, q.id into v_les, v_q from public.learn_questions q limit 1;
  if v_q is null then raise exception 'SLIM ROWS TEST FAILED: no question in this database'; end if;
  insert into public.learn_quiz_attempts (user_id, lesson_id, question_id, chosen_index, is_correct, created_at) values (a, v_les, v_q, 1, false, '2001-01-10 08:00+00'), (a, v_les, v_q, 2, true, '2001-01-10 23:59:59+00'), (c, v_les, v_q, 0, true, '2001-01-10 00:00+00');
  insert into public.kl_push_log (user_id, day, step, sent_at) values (a, '2001-01-10', 1, '2001-01-10 10:00+00'), (c, '2001-01-10', 1, '2001-01-10 11:00+00');
  insert into public.kl_channel_push_log (user_id, day, channel_id) values (a, '2001-01-10', 'x'), (c, '2001-01-10', 'x');
  insert into public.kl_nb_push_log (user_id, day) values (a, '2001-01-10');
  insert into public.kl_notif_sends (user_id, day, kind, seq, status, created_at, opened_at, studied_2h) values (a, '2001-01-10', 'study', 1, 'sent', '2001-01-10 10:00+00', '2001-01-10 11:00+00', true), (c, '2001-01-10', 'study', 1, 'skipped', '2001-01-10 10:00+00', null, null);
  insert into public.kl_app_seen (user_id, day, build, flags) values (a, '2001-01-10', 22, '{"reels": 2}');
  update public.kl_slim_skills set halted = false, max_units = 50, max_rows = 1000000, max_mb = 1000 where skill in ('slim_raw', 'slim_logs');
  delete from public.kl_slim_steps where unit like '%/2001-01-10';
  insert into public.app_config (key, value) values ('slim_autopilot', 'true'), ('slim_raw', 'true'), ('slim_logs', 'true') on conflict (key) do update set value = 'true'::jsonb;
  -- T3: never together with the older automatic delete
  if to_regprocedure('public._auto_delete_on()') is null then
    if public._slim_table_free('kl_notif_sends') or public._slim_table_free('kl_app_seen') then raise exception 'SLIM ROWS TEST T3 FAILED'; end if;
    v_tabs := v_tabs[1:4];                                     -- SQL 244 has not run: these two stay closed
  else
    update public.app_config set value = 'true'::jsonb where key = 'auto_delete_logs';
    if public._slim_table_free('kl_notif_sends') or public._slim_table_free('kl_app_seen') then raise exception 'SLIM ROWS TEST T3 FAILED'; end if;
    update public.app_config set value = 'false'::jsonb where key = 'auto_delete_logs';
    if not public._slim_table_free('kl_notif_sends') then raise exception 'SLIM ROWS TEST T3 FAILED: free'; end if;
  end if;
  -- answers: only after SQL 260 (this test may run before it)
  if not public._slim_table_free('learn_quiz_attempts') then
    if public.slim_ready('slim_raw') <> '{"units": [], "open": [], "closed": ["learn_quiz_attempts"]}'::jsonb then raise exception 'SLIM ROWS TEST T3 FAILED: answers without 260'; end if;
    v_tabs := array_remove(v_tabs, 'learn_quiz_attempts');
  end if;
  v_ok := v_ok + 1;
  b := public.slim_begin('live', now()); k := (b ->> 'token')::uuid;
  if not ('learn_quiz_attempts' = any(v_tabs)) then
    v_code := null;
    begin perform public.slim_prepare(k, 'learn_quiz_attempts/2001-01-10'); exception when others then v_code := sqlstate; end;
    if v_code is distinct from 'KL009' then raise exception 'SLIM ROWS TEST T3 FAILED: answers without 260 %', v_code; end if;
  end if;
  select count(*) into m from public.kl_notif_daily_stats;
  -- T4: the whole way for every table, and no id in a line
  foreach t in array v_tabs loop
    v_unit := t || '/2001-01-10'; v_sk := case t when 'learn_quiz_attempts' then 'slim_raw' else 'slim_logs' end;
    select array_agg(attname::text order by attnum) into v_cols from pg_attribute where attrelid = format('public.%I', t)::regclass and attnum > 0 and not attisdropped and attgenerated = '';
    -- the same text form as the nightly backup file
    execute format('select jsonb_agg(jsonb_build_array(%s)) from public.%I t where t.user_id in ($1, $2)', (select string_agg(format('t.%I::text', x), ', ') from unnest(v_cols) x), t) into v_rows using a, c;
    v_all := v_all || jsonb_build_object(t, v_rows); v_colmap := v_colmap || jsonb_build_object(t, to_jsonb(v_cols));
    perform public.slim_step(k, v_sk, v_unit, 'planned');
    p := public.slim_prepare(k, v_unit);
    v_raw := v_raw || jsonb_build_object(t, p);
    if (p ->> 'rows')::int <> jsonb_array_length(v_rows) then raise exception 'SLIM ROWS TEST T4 FAILED: % %', t, p; end if;
    for v_line in select * from jsonb_array_elements_text(p -> 'lines') loop
      if v_line like '%' || a || '%' or v_line like '%' || c || '%' or v_line like '%08:00%' then raise exception 'SLIM ROWS TEST T4 FAILED: id in %', t; end if;
    end loop;
    perform public.slim_step(k, v_sk, v_unit, 'archived', p || jsonb_build_object('archive_sha', v_sha, 'archive_key', 'db-archive/v1/test', 'backup_night', current_date));
    perform public.slim_step(k, v_sk, v_unit, 'verified', p || jsonb_build_object('archive_sha', v_sha));
    if t in ('learn_quiz_attempts', 'kl_push_log') then
      -- T5 inside: a changed row, another skill, an account deleted in between: nothing is removed
      foreach i in array array[1, 2, 3] loop
        v_code := null;
        begin
          if i = 1 then update public.learn_quiz_attempts set chosen_index = 3 where user_id = c; update public.kl_push_log set step = 3 where user_id = c;
          elsif i = 3 then delete from public.profiles where id = c; delete from auth.users where id = c; end if;   -- profile first: the order of delete_my_account
          perform public.slim_rows_remove(k, case when (i = 2) <> (v_sk = 'slim_raw') then 'slim_raw' else 'slim_logs' end, v_unit);
        exception when others then v_code := sqlstate; end;
        if v_code is distinct from (array['KL006', 'KL004', 'KL006'])[i] or public.slim_rows_left(v_unit) <> jsonb_array_length(v_rows) then raise exception 'SLIM ROWS TEST T5 FAILED: % %', i, v_code; end if;
      end loop;
    end if;
    p := public.slim_rows_remove(k, v_sk, v_unit);
    if (p ->> 'removed')::int <> jsonb_array_length(v_rows) or public.slim_rows_left(v_unit) <> 0 then raise exception 'SLIM ROWS TEST T4 FAILED: remove %', t; end if;
    v_code := null;
    begin perform public.slim_rows_remove(k, v_sk, v_unit); exception when others then v_code := sqlstate; end;        -- a second time: refused
    if v_code is distinct from 'KL004' then raise exception 'SLIM ROWS TEST T4 FAILED: twice %', t; end if;
    perform public.slim_step(k, v_sk, v_unit, 'done');
  end loop;
  v_ok := v_ok + 2;
  -- T6: the totals of the push log were kept
  if 'kl_notif_sends' = any(v_tabs) and (select count(*) from public.kl_notif_daily_stats) <> m + 2 then raise exception 'SLIM ROWS TEST T6 FAILED'; end if;
  v_ok := v_ok + 1;
  perform public.slim_end(k, 'ok');
  -- T7: undo: exactly the same rows, and the totals as before; wrong rows are refused
  b := public.slim_begin('undo'); k := (b ->> 'token')::uuid;
  foreach t in array v_tabs loop
    v_unit := t || '/2001-01-10'; v_sk := case t when 'learn_quiz_attempts' then 'slim_raw' else 'slim_logs' end;
    select array_agg(x order by o) into v_cols from jsonb_array_elements_text(v_colmap -> t) with ordinality y(x, o);
    if t = 'learn_quiz_attempts' then
      v_code := null;
      begin perform public.slim_rows_restore(k, v_sk, v_unit, v_cols, jsonb_set(v_all -> t, array['0', (array_position(v_cols, 'chosen_index') - 1)::text], '"9"')); exception when others then v_code := sqlstate; end;
      if v_code is distinct from 'KL006' or public.slim_rows_left(v_unit) <> 0 then raise exception 'SLIM ROWS TEST T7 FAILED: wrong rows %', v_code; end if;
    end if;
    p := public.slim_rows_restore(k, v_sk, v_unit, v_cols, v_all -> t);
    if (p ->> 'put_back')::int <> (v_raw -> t ->> 'rows')::int then raise exception 'SLIM ROWS TEST T7 FAILED: % %', t, p; end if;
  end loop;
  if (select count(*) from public.kl_notif_daily_stats) <> m then raise exception 'SLIM ROWS TEST T7 FAILED: totals'; end if;
  perform public.slim_end(k, 'ok');
  v_ok := v_ok + 1;
  -- T8: an undone day is never planned again
  b := public.slim_begin('live', now()); k := (b ->> 'token')::uuid; v_code := null;
  begin perform public.slim_step(k, 'slim_logs', 'kl_push_log/2001-01-10', 'planned'); exception when others then v_code := sqlstate; end;
  if v_code is distinct from 'KL004' then raise exception 'SLIM ROWS TEST T8 FAILED: %', v_code; end if;
  v_ok := v_ok + 1;
  raise exception 'SLIM ROWS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
