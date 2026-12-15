-- 158_TEST_NOTIF_V2_ON.sql - run AFTER 157 (any time). Changes nothing: it ends with an error on purpose.
-- Expected last line: "NOTIF V2 ON TEST: ALL 5 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; r jsonb; u uuid; d date := (now() at time zone 'Africa/Algiers')::date + 1;
begin
  -- T1: V2 is on
  if (select value ->> 'mode' from public.app_config where key = 'notif_v2') is distinct from 'on' then
    raise exception 'NOTIF V2 ON TEST T1 FAILED: mode is not on'; end if;
  v_ok := v_ok + 1;

  -- T2: the SQL 129 Night Battle server reminder is off: no game night for it, so the old path sends no NB push
  if (select value -> 'enabled' from public.app_config where key = 'nb_server_reminder') is distinct from 'false'::jsonb
     or public._nb_server_cfg('2026-12-14') is not null or public._nb_server_cfg(d) is not null then
    raise exception 'NOTIF V2 ON TEST T2 FAILED: NB server reminder still on'; end if;
  v_ok := v_ok + 1;

  -- T3: the old path is intact (rollback = it sends again): push_batch / _push_batch_at / register_push_token unchanged
  if (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'push_batch') <> '261dba98b9d2e6957ddfa6529c7b649a'
     or (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = '_push_batch_at') <> '4b76802e5a94f993906583a2a0975ad4'
     or (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'register_push_token') <> 'ee2d74da3aa5f254820707b94fe2881e' then
    raise exception 'NOTIF V2 ON TEST T3 FAILED: an old function changed'; end if;
  v_ok := v_ok + 1;

  -- T4: the engine accepts a plan now (mode on), and still refuses a quiet minute (23:40)
  select p.id into u from public.profiles p order by p.id limit 1;
  insert into public.push_tokens (token, user_id, platform, updated_at, notif_v, notif_perm)
  values ('zz-test-158-v3-aaaaaaaaaaaaaaa', u, 'android', now(), 3, true) on conflict (token) do nothing;
  r := public.notif_plan_commit(d, 'rules_v1', jsonb_build_array(jsonb_build_object('u', u, 'kind', 'study', 'form', 'regular', 'minute', 23 * 60 + 40)));
  if r ->> 'mode' <> 'on' or (r -> 'reasons' ->> 'quiet')::int is distinct from 1 then
    raise exception 'NOTIF V2 ON TEST T4 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T5: the Worker functions are callable by the service key only, the app ones by students
  if exists (select 1 from pg_roles where rolname = 'service_role')
     and not has_function_privilege('service_role', 'public.notif_due(timestamptz, jsonb)', 'execute') then
    raise exception 'NOTIF V2 ON TEST T5 FAILED: Worker cannot call notif_due'; end if;
  if has_function_privilege('authenticated', 'public.notif_due(timestamptz, jsonb)', 'execute')
     or not has_function_privilege('authenticated', 'public.set_notif_prefs(jsonb)', 'execute') then
    raise exception 'NOTIF V2 ON TEST T5 FAILED: grants'; end if;
  v_ok := v_ok + 1;

  raise exception 'NOTIF V2 ON TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
