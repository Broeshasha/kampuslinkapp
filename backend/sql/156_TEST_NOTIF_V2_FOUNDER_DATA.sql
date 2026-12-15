-- 156_TEST_NOTIF_V2_FOUNDER_DATA.sql - run AFTER 155 (any time). Changes nothing: it ends with an error on purpose,
-- so everything it does (a test founder, test announcements, test pushes) is rolled back. Nothing deleted.
-- Expected last line: "NOTIF V2 FOUNDER TEST: ALL 10 PASSED (rolled back on purpose)".
do $t$
declare
  a uuid; o uuid; r jsonb; v_ok int := 0; v_id bigint; v_id2 bigint; n int; v_s timestamptz; v_err text;
begin
  if not has_function_privilege('authenticated', 'public.notif_admin_whoami()', 'execute') then
    raise exception 'NOTIF V2 FOUNDER TEST: 155 has not run (or was rolled back)'; end if;
  select p.id into a from public.profiles p where not exists (select 1 from public.kl_notif_admins x where x.user_id = p.id)
     and not exists (select 1 from public.kl_push_testers x where x.user_id = p.id) order by p.id limit 1;
  select p.id into o from public.profiles p where p.id <> a and not exists (select 1 from public.kl_notif_admins x where x.user_id = p.id)
     and not exists (select 1 from public.kl_push_testers x where x.user_id = p.id) order by p.id limit 1;
  if a is null or o is null then raise exception 'NOTIF V2 FOUNDER TEST: needs 2 students'; end if;
  v_s := now() + interval '1 day';

  -- T1: a normal student: every founder function says not_allowed; whoami admin = false
  perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', o::text, true);
  set local role authenticated;
  if (public.notif_admin_whoami() ->> 'admin')::boolean
     or public.notif_broadcast_save(jsonb_build_object('title', '{"fr":"x"}'::jsonb, 'body', '{"fr":"x"}'::jsonb,
          'starts_at', v_s, 'ends_at', v_s + interval '1 hour')) ->> 'error' <> 'not_allowed'
     or public.notif_broadcast_preview(1) ->> 'error' <> 'not_allowed' or public.notif_broadcast_send(1, 1) ->> 'error' <> 'not_allowed'
     or public.notif_broadcast_cancel(1) ->> 'error' <> 'not_allowed' or public.notif_broadcast_list(5) ->> 'error' <> 'not_allowed'
     or public.notif_admin_stats(7) ->> 'error' <> 'not_allowed' or public.notif_test_me('study', null) ->> 'error' <> 'not_allowed' then
    reset role; raise exception 'NOTIF V2 FOUNDER TEST T1 FAILED'; end if;
  reset role;
  v_ok := v_ok + 1;

  -- T2: the founder (test row): {name}, a long title, a bad route, a bad audience are refused; a good draft is saved
  insert into public.kl_notif_admins (user_id) values (a);
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', a::text, true);
  set local role authenticated;
  if not (public.notif_admin_whoami() ->> 'admin')::boolean
     or public.notif_broadcast_save(jsonb_build_object('title', '{"fr":"{name}, salut"}'::jsonb, 'body', '{"fr":"x"}'::jsonb,
          'starts_at', v_s, 'ends_at', v_s + interval '1 hour')) ->> 'error' <> 'no_names'
     or public.notif_broadcast_save(jsonb_build_object('title', jsonb_build_object('fr', repeat('a', 51)), 'body', '{"fr":"x"}'::jsonb,
          'starts_at', v_s, 'ends_at', v_s + interval '1 hour')) ->> 'error' <> 'bad_length'
     or public.notif_broadcast_save(jsonb_build_object('title', '{"fr":"t"}'::jsonb, 'body', '{"fr":"x"}'::jsonb, 'route', 'http://x',
          'starts_at', v_s, 'ends_at', v_s + interval '1 hour')) ->> 'error' <> 'bad_route'
     or public.notif_broadcast_save(jsonb_build_object('title', '{"fr":"t"}'::jsonb, 'body', '{"fr":"x"}'::jsonb,
          'audience', '{"streams": ["zz"]}'::jsonb, 'starts_at', v_s, 'ends_at', v_s + interval '1 hour')) ->> 'error' <> 'bad_audience'
     or public.notif_broadcast_save(jsonb_build_object('title', '{"fr":"t"}'::jsonb, 'body', '{"fr":"x"}'::jsonb,
          'starts_at', v_s, 'ends_at', v_s + interval '15 days')) ->> 'error' <> 'bad_time' then
    reset role; raise exception 'NOTIF V2 FOUNDER TEST T2 FAILED (refusals)'; end if;
  r := public.notif_broadcast_save(jsonb_build_object('title', '{"ar":"فهمت","fr":"Fhemt","en":"Fhemt"}'::jsonb,
         'body', '{"ar":"تجربة","fr":"Essai","en":"Test"}'::jsonb, 'route', '/daily5', 'audience', '{"all": true}'::jsonb,
         'starts_at', v_s, 'ends_at', v_s + interval '3 hours'));
  reset role;
  v_id := (r ->> 'id')::bigint;
  if v_id is null or (select status from public.kl_broadcasts where id = v_id) <> 'draft' then
    raise exception 'NOTIF V2 FOUNDER TEST T2 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T3: preview = real counts ("N students"): all profiles for {"all": true}; a new-app phone of o counts as push
  insert into public.push_tokens (token, user_id, platform, updated_at, notif_v, notif_perm)
  values ('zz-test-156-v3-aaaaaaaaaaaaaaaa', o, 'android', now(), 3, true) on conflict (token) do nothing;
  set local role authenticated;
  r := public.notif_broadcast_preview(v_id);
  reset role;
  if (r ->> 'n')::int <> (select count(*) from public.profiles) or (r ->> 'with_push')::int < 1
     or (r ->> 'with_push')::int + (r ->> 'card_only')::int <> (r ->> 'n')::int then
    raise exception 'NOTIF V2 FOUNDER TEST T3 FAILED: %', r; end if;
  n := (r ->> 'n')::int;
  v_ok := v_ok + 1;

  -- T4: send: a wrong count is refused; the right one schedules it; a 2nd push announcement that day is refused
  set local role authenticated;
  if public.notif_broadcast_send(v_id, n + 1000) ->> 'error' <> 'count_changed' then
    reset role; raise exception 'NOTIF V2 FOUNDER TEST T4 FAILED (count)'; end if;
  r := public.notif_broadcast_send(v_id, n);
  if r ->> 'status' <> 'scheduled' then reset role; raise exception 'NOTIF V2 FOUNDER TEST T4 FAILED: %', r; end if;
  v_id2 := (public.notif_broadcast_save(jsonb_build_object('title', '{"fr":"Deux"}'::jsonb, 'body', '{"fr":"x"}'::jsonb,
          'starts_at', v_s + interval '1 hour', 'ends_at', v_s + interval '2 hours')) ->> 'id')::bigint;
  r := public.notif_broadcast_send(v_id2, n);
  reset role;
  if r ->> 'error' <> 'one_per_day' then raise exception 'NOTIF V2 FOUNDER TEST T4 FAILED (one a day): %', r; end if;
  v_ok := v_ok + 1;

  -- T5: cancel: the planned pushes of it are skipped 'cancelled'; it leaves the Home card list
  insert into public.kl_notif_sends (user_id, day, kind, ref, planned_minute, status)
  values (o, (v_s at time zone 'Africa/Algiers')::date, 'broadcast', v_id::text, 600, 'planned');
  set local role authenticated;
  r := public.notif_broadcast_cancel(v_id);
  reset role;
  if (r ->> 'pushes_stopped')::int <> 1 or (select status from public.kl_broadcasts where id = v_id) <> 'cancelled'
     or exists (select 1 from jsonb_array_elements(public.notif_broadcasts_active(v_s)) e where e ->> 'id' = 'bc_' || v_id) then
    raise exception 'NOTIF V2 FOUNDER TEST T5 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T6: list + stats answer (counts only, no user id anywhere)
  set local role authenticated;
  r := public.notif_broadcast_list(10) || jsonb_build_object('stats', public.notif_admin_stats(7));
  reset role;
  if not (r ->> 'ok')::boolean or jsonb_array_length(r -> 'items') < 2 or not (r #>> '{stats,ok}')::boolean
     or r::text like '%' || o::text || '%' then
    raise exception 'NOTIF V2 FOUNDER TEST T6 FAILED: %', left(r::text, 300); end if;
  v_ok := v_ok + 1;

  -- T7: founder test push: saved as a test row, handed out by notif_due in ANY mode (even off) and any time; 20 s limit
  insert into public.push_tokens (token, user_id, platform, updated_at, notif_v, notif_perm)
  values ('zz-test-156-v3-founder-bbbbbbbbb', a, 'android', now(), 3, true) on conflict (token) do nothing;
  set local role authenticated;
  r := public.notif_test_me('challenge', 'single');
  if not (r ->> 'ok')::boolean or (r ->> 'phones')::int <> 1 or public.notif_test_me('study', null) ->> 'error' <> 'too_soon'
     or public.notif_test_me('zz', null) ->> 'error' <> 'bad_kind' then
    reset role; raise exception 'NOTIF V2 FOUNDER TEST T7 FAILED: %', r; end if;
  reset role;
  v_id2 := (r ->> 'sid')::bigint;
  -- comeback_q test: a REAL "N of 10 got it wrong" number (a stat with 30+ answers), never an invented one
  update public.kl_notif_sends set created_at = created_at - interval '1 minute' where user_id = a and test;
  insert into public.kl_question_stats (question_id, n, wrong) values (999999001, 40000, 20000) on conflict (question_id) do nothing;
  set local role authenticated;
  r := public.notif_test_me('study', 'comeback_q');
  reset role;
  if not (r ->> 'ok')::boolean or (select params ->> 'n_wrong' from public.kl_notif_sends where id = (r ->> 'sid')::bigint) is null
     or (select (params ->> 'n_wrong')::int from public.kl_notif_sends where id = (r ->> 'sid')::bigint) not between 3 and 9 then
    raise exception 'NOTIF V2 FOUNDER TEST T7 FAILED (comeback_q): %', r; end if;
  r := public.notif_due(now(), '{}');
  if not exists (select 1 from jsonb_array_elements(r -> 'sends') e where (e ->> 'sid')::bigint = v_id2 and (e ->> 'test')::boolean
                  and (e ->> 'channel_id') = 'challenges_v3') then
    raise exception 'NOTIF V2 FOUNDER TEST T7 FAILED (due): %', r; end if;
  v_ok := v_ok + 1;

  -- T8: no enabled template with {name}; the ids switched off are noted for the rollback
  if exists (select 1 from public.kl_notification_templates where enabled and position('{name}' in title || body) > 0)
     or (select jsonb_typeof(value -> 'disabled_templates') from public.app_config where key = 'notif_v2_155') <> 'array' then
    raise exception 'NOTIF V2 FOUNDER TEST T8 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T9: summer 2027 is no longer "school": Mon 12 Jul 2027 10:00 not quiet; 15 Aug (Mawlid) row kept as it was
  if (select count(*) from public.kl_calendar_days where to_jsonb(kl_calendar_days) ->> 'source' = 'notif_v2_155') <> 53
     or public._push_quiet_reason('2027-07-12 10:00') is not null
     or (select kind from public.kl_calendar_days where day = '2027-08-15') <> 'public_holiday' then
    raise exception 'NOTIF V2 FOUNDER TEST T9 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T10: anon cannot call any founder function; the internal helpers are not callable by students
  if has_function_privilege('anon', 'public.notif_broadcast_send(bigint, integer)', 'execute')
     or has_function_privilege('anon', 'public.notif_test_me(text, text)', 'execute')
     or has_function_privilege('authenticated', 'public._notif_is_admin()', 'execute')
     or has_function_privilege('authenticated', 'public._notif_bc_count(jsonb, timestamptz)', 'execute') then
    raise exception 'NOTIF V2 FOUNDER TEST T10 FAILED'; end if;
  v_ok := v_ok + 1;

  raise exception 'NOTIF V2 FOUNDER TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
