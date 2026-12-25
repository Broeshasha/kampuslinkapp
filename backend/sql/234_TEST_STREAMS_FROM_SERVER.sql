-- 234_TEST_STREAMS_FROM_SERVER.sql - run AFTER 233. Changes nothing: it ends with an error on purpose (all rolled back).
-- It sends no push: test phones exist only inside this test. Uses 2 students without a phone.
-- Expected last line: "STREAMS TEST: ALL 9 PASSED (rolled back on purpose)"
do $t$
declare
  v_ok int := 0; s uuid[]; u uuid; r jsonb; c text; j jsonb; at timestamptz; n int; d date; k int;
  ge int := (select speciality_id from public.kl_bac_streams where code = 'GE');
begin
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_onboarding_options') <> 'd1e88c5afe24e42aab0a39b5d28f30f7' then raise exception 'STREAMS TEST T1 FAILED: 233 has not run'; end if;
  if not has_function_privilege('service_role', 'public.stream_open_due(timestamptz)', 'execute') then raise exception 'STREAMS TEST T1 FAILED: the push function is closed'; end if;
  select array_agg(id order by id) into s from (select p.id from public.profiles p
    where not exists (select 1 from public.push_tokens t where t.user_id = p.id) and not exists (select 1 from public.kl_waitlist t where t.user_id = p.id)
      and not exists (select 1 from public.kl_stream_waits t where t.user_id = p.id) and not exists (select 1 from public.kl_notif_prefs t where t.user_id = p.id)
      and not exists (select 1 from public.kl_notif_sends t where t.user_id = p.id) order by p.id limit 2) z;
  if coalesce(cardinality(s), 0) < 2 then raise exception 'STREAMS TEST: needs 2 students without a phone'; end if;
  u := s[1];
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u::text, true);
  update public.profiles set speciality_id = (select speciality_id from public.kl_bac_streams where code = 'SE') where id = any(s);
  -- real waiting lines and phones stay out of this test
  update public.kl_stream_waits set pushed_at = now() where pushed_at is null;
  update public.app_config set value = value || '{"mode": "on", "budget": 2, "gap_min": 60}'::jsonb where key = 'notif_v2';
  update public.app_config set value = '{}'::jsonb where key = 'notif_v2_held';
  -- T1: 6 streams with icon and name, in the server's order
  r := public.get_onboarding_options() #> '{bac,streams}';
  if jsonb_array_length(r) < 6 or exists (select 1 from jsonb_array_elements(r) x where x ->> 'icon' is null and x ->> 'code' in ('SE', 'M', 'MTM', 'GE', 'LP', 'LE'))
     or array(select x ->> 'code' from jsonb_array_elements(r) with ordinality q(x, o) order by o) <> array(select code from public.kl_bac_streams order by position) then raise exception 'STREAMS TEST T1 FAILED: %', r; end if;
  v_ok := v_ok + 1;
  -- T2: each stream opened, then closed: the answer for the phone follows at once
  for c in select code from public.kl_bac_streams order by position loop
    update public.kl_offers set enabled = true where year = '3AS' and speciality_id = (select speciality_id from public.kl_bac_streams where code = c);
    insert into public.kl_offers (speciality_id, year, enabled) select b.speciality_id, '3AS', true from public.kl_bac_streams b
     where b.code = c and not exists (select 1 from public.kl_offers o where o.speciality_id = b.speciality_id and o.year = '3AS');
    if not exists (select 1 from jsonb_array_elements(public.get_onboarding_options() #> '{bac,streams}') x where x ->> 'code' = c and (x ->> 'active')::boolean) then raise exception 'STREAMS TEST T2 FAILED: % does not open', c; end if;
    update public.kl_offers set enabled = false where year = '3AS' and speciality_id = (select speciality_id from public.kl_bac_streams where code = c);
    if exists (select 1 from jsonb_array_elements(public.get_onboarding_options() #> '{bac,streams}') x where x ->> 'code' = c and (x ->> 'active')::boolean) then raise exception 'STREAMS TEST T2 FAILED: % does not close', c; end if;
  end loop;
  v_ok := v_ok + 1;
  -- T3: order and icon change on the server only
  update public.kl_bac_streams set position = 0, icon = 'star' where code = 'LE';
  r := public.get_onboarding_options() #> '{bac,streams,0}';
  if r ->> 'code' <> 'LE' or r ->> 'icon' <> 'star' then raise exception 'STREAMS TEST T3 FAILED: %', r; end if;
  v_ok := v_ok + 1;
  -- T4: the student waits for GE, then starts with another stream (the kl_waitlist line goes away): still waiting for GE
  insert into public.kl_waitlist (user_id, speciality_id, year) values (u, ge, '3AS');
  delete from public.kl_waitlist where user_id = u;
  if not exists (select 1 from jsonb_array_elements(public.get_onboarding_options() #> '{bac,streams}') x where x ->> 'code' = 'GE' and (x ->> 'waiting')::boolean) then raise exception 'STREAMS TEST T4 FAILED: the wait is lost'; end if;
  v_ok := v_ok + 1;
  -- a good minute (not quiet) within the next day, and a night minute
  select g into at from generate_series(date_trunc('hour', now()), now() + interval '40 hours', interval '10 minutes') g
   where not public._social_quiet(g at time zone 'Africa/Algiers') and not public._social_quiet((g + interval '65 minutes') at time zone 'Africa/Algiers')
     and ((g + interval '65 minutes') at time zone 'Africa/Algiers')::date = (g at time zone 'Africa/Algiers')::date order by g limit 1;
  if at is null then raise exception 'STREAMS TEST T5 FAILED: no allowed minute found'; end if;
  d := (at at time zone 'Africa/Algiers')::date;
  insert into public.push_tokens (token, user_id, notif_v, notif_perm, app_build, lang) values ('zz_test_233_' || repeat('x', 30), u, 3, true, 21, 'fr');
  -- T5: closed stream = no push; open stream but old app build = no push, the line waits
  if jsonb_array_length(public.stream_open_due(at) -> 'sends') <> 0 then raise exception 'STREAMS TEST T5 FAILED: push for a closed stream'; end if;
  update public.kl_offers set enabled = true where speciality_id = ge and year = '3AS';
  if jsonb_array_length(public.stream_open_due(at) -> 'sends') <> 0 or not exists (select 1 from public.kl_stream_waits where user_id = u and pushed_at is null) then raise exception 'STREAMS TEST T5 FAILED: old build'; end if;
  update public.push_tokens set app_build = 22 where user_id = u;
  v_ok := v_ok + 1;
  -- T6: never at night, not with Announcements off, not after 2 pushes that day
  if jsonb_array_length(public.stream_open_due(((d + 1)::timestamp - interval '1 hour') at time zone 'Africa/Algiers') -> 'sends') <> 0 then raise exception 'STREAMS TEST T6 FAILED: push at 23:00'; end if;
  insert into public.kl_notif_prefs (user_id, announcements) values (u, false);
  if jsonb_array_length(public.stream_open_due(at) -> 'sends') <> 0 then raise exception 'STREAMS TEST T6 FAILED: switch off'; end if;
  update public.kl_notif_prefs set announcements = true where user_id = u;
  insert into public.kl_notif_sends (user_id, day, kind, seq, status, queued_at) values (u, d, 'study', 1, 'sent', at - interval '5 hours'), (u, d, 'channels', 1, 'sent', at - interval '4 hours');
  if jsonb_array_length(public.stream_open_due(at) -> 'sends') <> 0 then raise exception 'STREAMS TEST T6 FAILED: third push of the day'; end if;
  update public.kl_notif_sends set status = 'skipped' where user_id = u and kind = 'channels';
  v_ok := v_ok + 1;
  -- T7: exactly one push, right text, never a second one (also after close and open again)
  j := public.stream_open_due(at) -> 'sends';
  if jsonb_array_length(j) <> 1 or j #>> '{0,broadcast,body,fr}' not like 'La filière % est maintenant ouverte.' or j #>> '{0,u}' <> u::text
     or (select count(*) from public.kl_notif_sends where user_id = u and kind = 'broadcast' and form = 'stream_open' and status = 'queued') <> 1 then raise exception 'STREAMS TEST T7 FAILED: %', j; end if;
  update public.kl_notif_sends set status = 'skipped' where user_id = u;
  update public.kl_offers set enabled = false where speciality_id = ge; update public.kl_offers set enabled = true where speciality_id = ge and year = '3AS';
  if jsonb_array_length(public.stream_open_due(at + interval '65 minutes') -> 'sends') <> 0 then raise exception 'STREAMS TEST T7 FAILED: a second push'; end if;
  v_ok := v_ok + 1;
  -- T8: a student who already is in the stream gets nothing
  insert into public.kl_waitlist (user_id, speciality_id, year) values (s[2], ge, '3AS');
  insert into public.push_tokens (token, user_id, notif_v, notif_perm, app_build, lang) values ('zz_test_233b_' || repeat('x', 30), s[2], 3, true, 22, 'ar');
  update public.profiles set speciality_id = ge where id = s[2];
  if jsonb_array_length(public.stream_open_due(at) -> 'sends') <> 0 then raise exception 'STREAMS TEST T8 FAILED'; end if;
  v_ok := v_ok + 1;
  -- T9: students can neither read the waiting list nor call the push function
  if has_table_privilege('authenticated', 'public.kl_stream_waits', 'select') or has_table_privilege('anon', 'public.kl_stream_waits', 'select')
     or has_function_privilege('authenticated', 'public.stream_open_due(timestamptz)', 'execute') or has_function_privilege('anon', 'public.stream_open_due(timestamptz)', 'execute') then raise exception 'STREAMS TEST T9 FAILED'; end if;
  v_ok := v_ok + 1;
  raise exception 'STREAMS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
