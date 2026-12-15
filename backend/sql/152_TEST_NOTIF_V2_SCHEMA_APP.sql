-- 152_TEST_NOTIF_V2_SCHEMA_APP.sql - run AFTER 151 (any time). Changes nothing: it ends with an error on purpose,
-- so every change made by the test (test phones, test switches, test log rows) is rolled back. Nothing deleted.
-- Expected last line: "NOTIF V2 APP TEST: ALL 11 PASSED (rolled back on purpose)".
do $t$
declare
  u uuid; o uuid; r jsonb; v_ok int := 0; v_err text; v_sid bigint; v_other_sid bigint; rec record;
  v_today date := (now() at time zone 'Africa/Algiers')::date;
begin
  select p.id into u from public.profiles p
   where not exists (select 1 from public.kl_notif_prefs x where x.user_id = p.id) order by p.id limit 1;
  select p.id into o from public.profiles p where p.id <> u order by p.id limit 1;
  if u is null or o is null then raise exception 'NOTIF V2 APP TEST: needs 2 profiles (one without switches saved)'; end if;
  if (select value ->> 'mode' from public.app_config where key = 'notif_v2') is null then
    raise exception 'NOTIF V2 APP TEST: 151 has not run (no notif_v2)'; end if;
  if not has_function_privilege('authenticated', 'public.set_notif_prefs(jsonb)', 'execute') then
    raise exception 'NOTIF V2 APP TEST: 151 was rolled back (students cannot call the app functions)'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u::text, true);
  set local role authenticated;

  -- T1: the new build registers a token: notif_v 3, language, permission, blocked channels kept
  r := public.register_push_token_v2('zz-test-152-token-aaaaaaaaaaaa', 'android', 3::smallint, 16, 'AR', true, array['channels_v3', 'Bad Id!']);
  reset role;
  select * into rec from public.push_tokens where token = 'zz-test-152-token-aaaaaaaaaaaa';
  if not (r ->> 'ok')::boolean or rec.notif_v <> 3 or rec.lang <> 'ar' or not rec.notif_perm or rec.app_build <> 16
     or rec.blocked_channels <> array['channels_v3'] or rec.user_id <> u or rec.last_seen_at is null then
    raise exception 'NOTIF V2 APP TEST T1 FAILED: % %', r, row_to_json(rec); end if;
  v_ok := v_ok + 1;

  -- T2: permission off is still registered (stats only, notif_perm = false); a bad language = kept; short token refused
  set local role authenticated;
  r := public.register_push_token_v2('zz-test-152-token-aaaaaaaaaaaa', 'android', 3::smallint, 16, 'xx', false, null);
  if (public.register_push_token_v2('short', 'android', 3::smallint, null, null, null, null) ->> 'error') <> 'invalid_token' then
    reset role; raise exception 'NOTIF V2 APP TEST T2 FAILED: short token accepted'; end if;
  reset role;
  select * into rec from public.push_tokens where token = 'zz-test-152-token-aaaaaaaaaaaa';
  if rec.notif_perm is distinct from false or rec.lang <> 'ar' then
    raise exception 'NOTIF V2 APP TEST T2 FAILED: %', row_to_json(rec); end if;
  v_ok := v_ok + 1;

  -- T3: Play 1.4.0 path unchanged: register_push_token writes a token with notif_v null (= old app)
  set local role authenticated;
  perform public.register_push_token('zz-test-152-old-app-bbbbbbbbbb', 'android');
  reset role;
  if (select notif_v from public.push_tokens where token = 'zz-test-152-old-app-bbbbbbbbbb') is not null
     or not exists (select 1 from public.push_tokens where token = 'zz-test-152-old-app-bbbbbbbbbb' and user_id = u) then
    raise exception 'NOTIF V2 APP TEST T3 FAILED: old app token not legacy'; end if;
  v_ok := v_ok + 1;

  -- T4: no row = all 5 switches ON, no pause
  set local role authenticated;
  r := public.get_notif_prefs();
  reset role;
  if not ((r ->> 'study')::boolean and (r ->> 'channels')::boolean and (r ->> 'nb')::boolean
          and (r ->> 'challenges')::boolean and (r ->> 'announcements')::boolean) or (r ->> 'paused')::boolean then
    raise exception 'NOTIF V2 APP TEST T4 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T5: each switch alone: turning one off never touches another (5 categories independent)
  set local role authenticated;
  r := public.set_notif_prefs('{"channels": false}');
  if (r ->> 'channels')::boolean or not (r ->> 'study')::boolean or not (r ->> 'nb')::boolean
     or not (r ->> 'challenges')::boolean or not (r ->> 'announcements')::boolean then
    reset role; raise exception 'NOTIF V2 APP TEST T5 FAILED (channels): %', r; end if;
  r := public.set_notif_prefs('{"study": false}');
  if (r ->> 'study')::boolean or (r ->> 'channels')::boolean or not (r ->> 'nb')::boolean then
    reset role; raise exception 'NOTIF V2 APP TEST T5 FAILED (study): %', r; end if;
  r := public.set_notif_prefs('{"channels": true, "nb": false, "challenges": false}');
  if not (r ->> 'channels')::boolean or (r ->> 'study')::boolean or (r ->> 'nb')::boolean or (r ->> 'challenges')::boolean
     or not (r ->> 'announcements')::boolean then
    reset role; raise exception 'NOTIF V2 APP TEST T5 FAILED (mix): %', r; end if;
  reset role;
  if (select count(*) from public.push_tokens where user_id = u and token like 'zz-test-152-%') <> 2 then
    raise exception 'NOTIF V2 APP TEST T5 FAILED: a switch touched the tokens'; end if;
  v_ok := v_ok + 1;

  -- T6: pause 1 week on / off; other switches unchanged
  set local role authenticated;
  r := public.set_notif_prefs('{"pause_week": true}');
  if not (r ->> 'paused')::boolean or (r ->> 'paused_until')::timestamptz < now() + interval '6 days 23 hours'
     or (r ->> 'study')::boolean then
    reset role; raise exception 'NOTIF V2 APP TEST T6 FAILED (on): %', r; end if;
  r := public.set_notif_prefs('{"pause_week": false}');
  if (r ->> 'paused')::boolean then reset role; raise exception 'NOTIF V2 APP TEST T6 FAILED (off): %', r; end if;
  reset role;
  v_ok := v_ok + 1;

  -- T7: study time HH:MM or null; a bad time / unknown key / wrong type is refused and changes nothing
  set local role authenticated;
  r := public.set_notif_prefs('{"study_time": "18:30"}');
  if r ->> 'study_time' <> '18:30' then reset role; raise exception 'NOTIF V2 APP TEST T7 FAILED: %', r; end if;
  if (public.set_notif_prefs('{"study_time": "25:00"}') ->> 'error') <> 'bad_value'
     or (public.set_notif_prefs('{"name": "x"}') ->> 'error') <> 'bad_key'
     or (public.set_notif_prefs('{"study": "yes"}') ->> 'error') <> 'bad_value' then
    reset role; raise exception 'NOTIF V2 APP TEST T7 FAILED: bad input accepted'; end if;
  r := public.set_notif_prefs('{"study_time": null}');
  if r ->> 'study_time' is not null then reset role; raise exception 'NOTIF V2 APP TEST T7 FAILED (null): %', r; end if;
  reset role;
  v_ok := v_ok + 1;

  -- T8: events: opened on my own notification is saved; a sid of another student is ignored
  insert into public.kl_notif_sends (user_id, day, kind, form, status, sent_at, test)
  values (u, v_today, 'study', 'daily5', 'sent', now() - interval '30 minutes', true) returning id into v_sid;
  insert into public.kl_notif_sends (user_id, day, kind, form, status, sent_at, test)
  values (o, v_today, 'study', 'daily5', 'sent', now() - interval '30 minutes', true) returning id into v_other_sid;
  set local role authenticated;
  r := public.notif_events(jsonb_build_array(jsonb_build_object('sid', v_sid, 'type', 'opened', 'at', now()),
         jsonb_build_object('sid', v_other_sid, 'type', 'opened', 'at', now()),
         jsonb_build_object('sid', v_sid, 'type', 'dismissed', 'at', '2099-01-01T00:00:00Z')));
  reset role;
  if (r ->> 'n')::int <> 2 or (select opened_at from public.kl_notif_sends where id = v_sid) is null
     or (select opened_at from public.kl_notif_sends where id = v_other_sid) is not null
     or (select dismissed_at from public.kl_notif_sends where id = v_sid) > now() + interval '6 minutes' then
    raise exception 'NOTIF V2 APP TEST T8 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T8b: nb_lobby: tonight's Night Battle start push (planned) is skipped 'in_lobby'
  insert into public.kl_notif_sends (user_id, day, kind, seq, form, status, exact_at)
  values (u, v_today, 'nb', 2, 'nb_start', 'planned', now() + interval '1 hour') returning id into v_other_sid;
  set local role authenticated;
  r := public.notif_events(jsonb_build_array(jsonb_build_object('type', 'nb_lobby', 'at', now())));
  reset role;
  if (select status || '/' || reason from public.kl_notif_sends where id = v_other_sid) <> 'skipped/in_lobby' then
    raise exception 'NOTIF V2 APP TEST T8 FAILED (nb_lobby): %', r; end if;

  -- T9: study_start marks studied_2h on what was sent in the 2 hours before, and learns the study minute
  set local role authenticated;
  r := public.notif_events(jsonb_build_array(jsonb_build_object('type', 'study_start', 'at', now())));
  reset role;
  if (select studied_2h from public.kl_notif_sends where id = v_sid) is not true
     or (select study_minute_ema from public.kl_notif_state where user_id = u) is null then
    raise exception 'NOTIF V2 APP TEST T9 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T10: limits + privacy: 51 events refused; students cannot read the new tables; anon cannot call the functions
  set local role authenticated;
  if (public.notif_events((select jsonb_agg(jsonb_build_object('type', 'received', 'sid', 1)) from generate_series(1, 51))) ->> 'error') <> 'too_many' then
    reset role; raise exception 'NOTIF V2 APP TEST T10 FAILED: 51 accepted'; end if;
  begin
    perform 1 from public.kl_notif_sends limit 1;
    reset role; raise exception 'NOTIF V2 APP TEST T10 FAILED: kl_notif_sends readable';
  exception when others then
    get stacked diagnostics v_err = message_text;
    if v_err like 'NOTIF V2 APP TEST%' then raise; end if;
  end;
  reset role;
  if has_function_privilege('anon', 'public.set_notif_prefs(jsonb)', 'execute')
     or has_function_privilege('anon', 'public.register_push_token_v2(text, text, smallint, integer, text, boolean, text[])', 'execute')
     or has_table_privilege('authenticated', 'public.kl_notif_prefs', 'select') then
    raise exception 'NOTIF V2 APP TEST T10 FAILED: grants too wide'; end if;
  v_ok := v_ok + 1;

  -- T11: signed out = ok false, no error; mode is still off unless 157 ran; 1.4.0's function untouched
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
  if (public.get_notif_prefs() ->> 'error') <> 'signed_out' or (public.notif_events('[]') ->> 'error') <> 'signed_out' then
    raise exception 'NOTIF V2 APP TEST T11 FAILED: signed out'; end if;
  if (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'register_push_token') <> 'ee2d74da3aa5f254820707b94fe2881e' then
    raise exception 'NOTIF V2 APP TEST T11 FAILED: register_push_token changed'; end if;
  v_ok := v_ok + 1;

  raise exception 'NOTIF V2 APP TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
