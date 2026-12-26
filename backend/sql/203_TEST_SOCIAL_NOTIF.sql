-- 203_TEST_SOCIAL_NOTIF.sql - run AFTER 202 (any time of day; it uses its own clock). Changes nothing: it ends with an
-- error on purpose, so test phones, pairs, switches and log rows are rolled back. Uses 4 students without a phone.
-- Expected last line: "SOCIAL NOTIF TEST: ALL 14 PASSED (rolled back on purpose)".
do $t$
declare
  s uuid[]; r jsonb; v_ok int := 0; p1 uuid; p2 uuid; d date := (now() at time zone 'Africa/Algiers')::date; k text; n int;
  ok_min int; quiet_at timestamptz; day_at timestamptz; eve_at timestamptz; v_err text; f text; want text; h text; v_sid bigint;
begin
  if to_regprocedure('public.social_due(timestamptz)') is null
     or not has_function_privilege('service_role', 'public.social_due(timestamptz)', 'execute') then
    raise exception 'SOCIAL NOTIF TEST: 202 has not run (or was rolled back)'; end if;
  select array_agg(id order by id) into s from (select p.id from public.profiles p
    where nullif(p.username, '') is not null
      and not exists (select 1 from public.push_tokens t where t.user_id = p.id)
      and not exists (select 1 from public.kl_social_prefs t where t.user_id = p.id)
      and not exists (select 1 from public.kl_notif_prefs t where t.user_id = p.id)
      and not exists (select 1 from public.kl_notif_sends t where t.user_id = p.id)
      and not exists (select 1 from public.kl_buddy_pairs x where p.id in (x.user_a, x.user_b))
      and not exists (select 1 from public.study_daily x where x.user_id = p.id and x.day between d - 1 and d + 1)
      and not exists (select 1 from public.kl_daily5_results x where x.user_id = p.id and x.day between d - 1 and d + 1)
      and not exists (select 1 from public.live_results x where x.user_id = p.id and x.created_at > now() - interval '3 days')
    order by p.id limit 4) z;
  if coalesce(cardinality(s), 0) < 4 then raise exception 'SOCIAL NOTIF TEST: needs 4 students without a phone'; end if;

  -- T1: every OLD kind is still accepted, the 5 new ones too, anything else refused
  foreach k in array array['study', 'channels', 'broadcast', 'nb', 'challenge', 'test',
                           'buddy_nudge', 'buddy_reminder_20h', 'desk_reaction', 'note_reaction', 'new_followers'] loop
    insert into public.kl_notif_sends (user_id, day, kind, status, reason) values (s[4], d - 40, k, 'skipped', 'zz_test_203');
  end loop;
  begin
    insert into public.kl_notif_sends (user_id, day, kind, status) values (s[4], d - 40, 'marketing', 'skipped');
    raise exception 'SOCIAL NOTIF TEST T1 FAILED: unknown kind accepted';
  exception when check_violation then null; end;
  v_ok := v_ok + 1;

  -- T2: the old engine is byte for byte the one of 151 / 153 (so it gives the same results)
  for f, want in select * from (values
      ('_notif_android_channel', 'a65c4b3ff5707740f4c1b47edf9d47be'),
      ('_notif_cfg', 'b97aa546e5abd5972576809c8b6e4576'),
      ('_notif_dispatch', 'dc7afb55b57b054c2b284707718a553d'),
      ('_notif_held', '35a0a3ef9616d3baf9f2565511903335'),
      ('_notif_paused', '1c4a002f48582016d81d02aed9b4786e'),
      ('_notif_studied', 'ce32c4baf5aaaedf406eaafad26e3dd3'),
      ('_notif_switch_on', '8fe8a1080ed5470f7ad580c92e7c780c'),
      ('_notif_tokens', 'f5012171df2e0ddabb9255524ad84d3e'),
      ('get_notif_prefs', 'dd65b9e56a77078f2d474c1e3c186663'),
      ('notif_close_day', '81388333a78c34c19513c88a77f11f44'),
      ('notif_due', 'd5b4397846b07b662044e34dc980f81b'),
      ('notif_event_commit', '48efe43013099c0a7d76bf245ea306c1'),
      ('notif_hold_kind', '309e24ff212723ff10e6a8eb0251556e'),
      ('notif_plan_commit', '06d7bb246e9cba7c5389639859240c64'),
      ('notif_plan_inputs', '9ce00fc2c7d24ed4e28b20a77ab4f97a'),
      ('notif_release_kind', 'df8553cf502bff73eb172e6076dd6996'),
      ('notif_report', 'eb087f1dd74ea25ed616d2dabb1bb08a'),
      ('notif_watch', '46e8080abb5dad024bc0c37b2fdad3e0'),
      ('set_notif_prefs', 'bf54ebb7c0ec06e049b506547911ce2c')
    ) v(a, b) loop
    select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = f;
    if h is distinct from want then raise exception 'SOCIAL NOTIF TEST T2 FAILED: % is not the expected text (md5 %)', f, h; end if;
  end loop;
  v_ok := v_ok + 1;

  -- T3: switches: nothing saved = all off, "asked" false; one change touches only that switch; an unknown key is ignored
  perform set_config('request.jwt.claims', json_build_object('sub', s[1], 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', s[1]::text, true);
  set local role authenticated;
  r := public.get_social_prefs();
  if (r ->> 'asked')::boolean or (r ->> 'buddy_nudge')::boolean or (r ->> 'buddy_reminder')::boolean or (r ->> 'desk_reactions')::boolean
     or (r ->> 'note_reactions')::boolean or (r ->> 'new_followers')::boolean then reset role; raise exception 'SOCIAL NOTIF TEST T3 FAILED: %', r; end if;
  r := public.set_social_prefs('{"buddy_nudge": true, "from_the_future": true}');
  if not (r ->> 'buddy_nudge')::boolean or (r ->> 'buddy_reminder')::boolean or not (r ->> 'asked')::boolean
     or r -> 'ignored' <> '["from_the_future"]'::jsonb then reset role; raise exception 'SOCIAL NOTIF TEST T3 FAILED: %', r; end if;
  if public.set_social_prefs('{"buddy_nudge": "yes"}') ->> 'error' <> 'bad_value' then reset role; raise exception 'SOCIAL NOTIF TEST T3 FAILED: bad value'; end if;
  begin
    select count(*) into n from public.kl_social_prefs;
    reset role; raise exception 'SOCIAL NOTIF TEST T3 FAILED: table readable';
  exception when insufficient_privilege then null; end;
  reset role;
  v_ok := v_ok + 1;

  -- T4: build +20's get / set_notif_prefs know nothing of the new switches and work as before
  r := public.get_notif_prefs();
  if r ? 'buddy_nudge' or not (r ->> 'study')::boolean or public.set_notif_prefs('{"buddy_nudge": true}') ->> 'error' <> 'bad_key'
     or (public.set_notif_prefs('{"nb": false}') ->> 'nb')::boolean then raise exception 'SOCIAL NOTIF TEST T4 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- clock: an allowed minute of the day, an allowed minute 20:00-21:59, and a quiet one (23:00)
  select min(g) into ok_min from generate_series(8 * 60, 21 * 60 + 59) g where not public._social_quiet(d + make_interval(mins => g));
  if ok_min is null then raise exception 'SOCIAL NOTIF TEST: no allowed minute today?'; end if;
  day_at := (d + make_interval(mins => ok_min)) at time zone 'Africa/Algiers';
  select (d + make_interval(mins => min(g))) at time zone 'Africa/Algiers' into eve_at from generate_series(20 * 60, 21 * 60 + 59) g
   where not public._social_quiet(d + make_interval(mins => g));
  quiet_at := (d + time '23:00') at time zone 'Africa/Algiers';

  -- T5: 22:00-08:00 is always quiet, and the existing quiet rule is included minute by minute
  for n in 0..1439 loop
    if public._social_quiet(d + make_interval(mins => n)) <> (n >= 1320 or n < 480 or public._push_quiet_reason(d + make_interval(mins => n)) is not null) then
      raise exception 'SOCIAL NOTIF TEST T5 FAILED: minute %', n; end if;
  end loop;
  v_ok := v_ok + 1;

  -- pair s1-s2 (s2 studied, s1 not); phones: s1 has the social build, a +20 phone, one with alerts off and one with
  -- social_v3 blocked; s2 only a +20 phone
  update public.app_config set value = 'true'::jsonb where key = 'social_buddy';
  update public.app_config set value = '23'::jsonb where key = 'social_min_build';
  update public.app_config set value = value || '{"mode": "on"}' where key = 'notif_v2';
  update public.app_config set value = '{}'::jsonb where key = 'notif_v2_held';
  update public.kl_notif_prefs set nb = true where user_id = s[1];
  insert into public.push_tokens (token, user_id, platform, updated_at, notif_v, lang, notif_perm, app_build, blocked_channels) values
    ('zz-test-203-social-11111111', s[1], 'android', now(), 3, 'fr', true, 23, '{}'),
    ('zz-test-203-b20-1111111111', s[1], 'android', now(), 3, 'fr', true, 20, '{}'),
    ('zz-test-203-permoff-111111', s[1], 'android', now(), 3, 'fr', false, 23, '{}'),
    ('zz-test-203-blocked-111111', s[1], 'android', now(), 3, 'fr', true, 23, '{social_v3}'),
    ('zz-test-203-b20-2222222222', s[2], 'android', now(), 3, 'fr', true, 20, '{}');
  insert into public.kl_buddy_pairs (user_a, user_b, first_day) values (least(s[1], s[2]), greatest(s[1], s[2]), d - 1) returning id into p1;
  insert into public.kl_buddy_pairs (user_a, user_b, first_day) values (least(s[1], s[3]), greatest(s[1], s[3]), d - 1) returning id into p2;
  insert into public.study_daily (user_id, day, answers) values (s[2], d, 5), (s[3], d, 5);
  insert into public.kl_buddy_nudges (pair_id, from_user, to_user, day) values (p1, s[2], s[1], d);

  -- T6: mode not on = nothing; a quiet minute = the nudge waits
  update public.app_config set value = value || '{"mode": "shadow"}' where key = 'notif_v2';
  if jsonb_array_length(public.social_due(day_at) -> 'sends') <> 0 then raise exception 'SOCIAL NOTIF TEST T6 FAILED: shadow'; end if;
  update public.app_config set value = value || '{"mode": "on"}' where key = 'notif_v2';
  if jsonb_array_length(public.social_due(quiet_at) -> 'sends') <> 0 or (select state from public.kl_buddy_nudges where pair_id = p1) <> 'new' then
    raise exception 'SOCIAL NOTIF TEST T6 FAILED: quiet'; end if;
  v_ok := v_ok + 1;

  -- T7: at an allowed minute the nudge goes out: only to the social build phone, no name, one log row, once
  r := public.social_due(day_at) -> 'sends';
  select x into r from jsonb_array_elements(r) x where x ->> 'u' = s[1]::text;
  v_sid := (r ->> 'sid')::bigint;
  if r ->> 'kind' <> 'buddy_nudge' or r ->> 'channel_id' <> 'social_v3' or jsonb_array_length(r -> 'tokens') <> 1
     or r #>> '{tokens,0,t}' <> 'zz-test-203-social-11111111'
     or position((select username from public.profiles where id = s[2]) in r::text) > 0 or position(s[2]::text in r::text) > 0
     or (select status from public.kl_notif_sends where id = v_sid) <> 'queued' then raise exception 'SOCIAL NOTIF TEST T7 FAILED: %', r; end if;
  if exists (select 1 from jsonb_array_elements(public.social_due(day_at) -> 'sends') x where x ->> 'u' = s[1]::text) then
    raise exception 'SOCIAL NOTIF TEST T7 FAILED: twice'; end if;
  v_ok := v_ok + 1;

  -- T8: the old engine never picks a social row up again (it would send it to +20 phones as a study reminder)
  update public.kl_notif_sends set queued_at = now() - interval '10 minutes' where id = v_sid;
  if exists (select 1 from jsonb_array_elements(public.notif_due(now()) -> 'sends') x where (x ->> 'sid')::bigint = v_sid) then
    raise exception 'SOCIAL NOTIF TEST T8 FAILED: retried by notif_due'; end if;
  update public.kl_notif_sends set queued_at = day_at where id = v_sid;
  v_ok := v_ok + 1;

  -- T9: a second buddy's nudge within 60 minutes is dropped ("gap"), later it would pass
  insert into public.kl_buddy_nudges (pair_id, from_user, to_user, day) values (p2, s[3], s[1], d);
  perform public.social_due(day_at);
  if (select state || ':' || reason from public.kl_buddy_nudges where pair_id = p2) is distinct from 'skipped:gap' then raise exception 'SOCIAL NOTIF TEST T9 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T10: Firebase's answer lands in the same log (notif_report unchanged)
  perform public.notif_report(jsonb_build_array(jsonb_build_object('sid', v_sid, 'status', 'sent', 'ok', 1, 'variant', 'buddy_nudge.nudge.1')));
  if (select status || ':' || variant_id from public.kl_notif_sends where id = v_sid) is distinct from 'sent:buddy_nudge.nudge.1' then
    raise exception 'SOCIAL NOTIF TEST T10 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T11: 20:00 reminder: not when a nudge already came today; not with the switch off; else once
  if eve_at is not null then
    update public.kl_social_prefs set buddy_reminder = true where user_id = s[1];
    if exists (select 1 from jsonb_array_elements(public.social_due(eve_at) -> 'sends') x where x ->> 'u' = s[1]::text) then
      raise exception 'SOCIAL NOTIF TEST T11 FAILED: after a nudge'; end if;
    update public.kl_notif_sends set day = d - 1 where id = v_sid;
    update public.kl_social_prefs set buddy_reminder = false where user_id = s[1];
    if exists (select 1 from jsonb_array_elements(public.social_due(eve_at) -> 'sends') x where x ->> 'u' = s[1]::text) then
      raise exception 'SOCIAL NOTIF TEST T11 FAILED: switch off'; end if;
    update public.kl_social_prefs set buddy_reminder = true where user_id = s[1];
    if ok_min < 20 * 60 and exists (select 1 from jsonb_array_elements(public.social_due(day_at) -> 'sends') x where x ->> 'u' = s[1]::text) then
      raise exception 'SOCIAL NOTIF TEST T11 FAILED: before 20:00'; end if;
    select x into r from jsonb_array_elements(public.social_due(eve_at) -> 'sends') x where x ->> 'u' = s[1]::text;
    if r ->> 'kind' is distinct from 'buddy_reminder_20h'
       or exists (select 1 from jsonb_array_elements(public.social_due(eve_at + interval '5 minutes') -> 'sends') x where x ->> 'u' = s[1]::text) then
      raise exception 'SOCIAL NOTIF TEST T11 FAILED: %', r; end if;
  end if;
  v_ok := v_ok + 1;

  -- T12: a student who only has a +20 phone gets nothing; the log says why
  update public.study_daily set answers = 0 where user_id = s[2] and day = d;
  insert into public.kl_social_prefs (user_id, buddy_nudge) values (s[2], true);
  insert into public.kl_buddy_nudges (pair_id, from_user, to_user, day) values (p1, s[1], s[2], d);
  r := public.social_due(day_at) -> 'sends';          -- own statement: the next one must see its log row
  if exists (select 1 from jsonb_array_elements(r) x where x ->> 'u' = s[2]::text)
     or not exists (select 1 from public.kl_notif_sends where user_id = s[2] and kind = 'buddy_nudge' and status = 'skipped' and reason = 'no_token') then
    raise exception 'SOCIAL NOTIF TEST T12 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T13: the social alerts do not eat the 2-a-day budget, and the auto-pause works for the new kinds
  if exists (select 1 from public.kl_notif_sends where user_id = s[1] and kind in ('study', 'channels', 'broadcast'))
     or public.social_hold_kind('study') ->> 'error' <> 'bad_kind' then raise exception 'SOCIAL NOTIF TEST T13 FAILED: budget'; end if;
  perform public.social_hold_kind('buddy_nudge', 'test');
  if not public._notif_held('buddy_nudge') then raise exception 'SOCIAL NOTIF TEST T13 FAILED: hold'; end if;
  perform public.notif_release_kind('buddy_nudge');
  if public._notif_held('buddy_nudge') then raise exception 'SOCIAL NOTIF TEST T13 FAILED: release'; end if;
  v_ok := v_ok + 1;

  -- T14: students cannot call the Worker functions
  if has_function_privilege('authenticated', 'public.social_due(timestamptz)', 'execute')
     or has_function_privilege('authenticated', 'public.social_hold_kind(text, text)', 'execute')
     or has_function_privilege('authenticated', 'public._social_send(uuid, text, text, timestamptz, text, jsonb)', 'execute')
     or has_function_privilege('anon', 'public.set_social_prefs(jsonb)', 'execute') then raise exception 'SOCIAL NOTIF TEST T14 FAILED'; end if;
  v_ok := v_ok + 1;

  raise exception 'SOCIAL NOTIF TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
