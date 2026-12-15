-- 154_TEST_NOTIF_V2_ENGINE.sql - run AFTER 153 (any time of day; it plans for TOMORROW with chosen clocks).
-- Changes nothing: it ends with an error on purpose, so everything it does (test phones, test plan rows, mode on /
-- shadow, held kinds) is rolled back. Uses 9 students that have no phone, no switches and no Night Battle row yet.
-- Expected last line: "NOTIF V2 ENGINE TEST: ALL 17 PASSED (rolled back on purpose)".
do $t$
declare
  s uuid[]; v_ok int := 0; r jsonb; x jsonb; v_err text; c int; v_id bigint; v_bc bigint;
  today date := (now() at time zone 'Africa/Algiers')::date; d date := (now() at time zone 'Africa/Algiers')::date + 1;
  m1 int; m2 int; m3 int; mq int := 23 * 60 + 40; w jsonb; q text; m int;
begin
  if to_regprocedure('public.notif_due(timestamptz, jsonb)') is null
     or (exists (select 1 from pg_roles where rolname = 'service_role')
         and not has_function_privilege('service_role', 'public.notif_due(timestamptz, jsonb)', 'execute')) then
    raise exception 'NOTIF V2 ENGINE TEST: 153 has not run (or was rolled back)'; end if;
  select array_agg(id order by id) into s from (select p.id from public.profiles p
    where not exists (select 1 from public.push_tokens t where t.user_id = p.id)
      and not exists (select 1 from public.kl_notif_prefs t where t.user_id = p.id)
      and not exists (select 1 from public.kl_notif_state t where t.user_id = p.id)
      and not exists (select 1 from public.kl_nb_reminders t where t.user_id = p.id)
      and not exists (select 1 from public.kl_notif_sends t where t.user_id = p.id)
      and not exists (select 1 from public.kl_push_testers t where t.user_id = p.id)
    order by p.id limit 9) z;
  if coalesce(cardinality(s), 0) < 9 then raise exception 'NOTIF V2 ENGINE TEST: needs 9 students without a phone'; end if;
  -- three allowed minutes of tomorrow, each 60+ min apart (07:00 is never quiet), from THE quiet rule
  m1 := 7 * 60;
  select min(g) into m2 from generate_series(m1 + 65, 1300) g where public._push_quiet_reason(d + make_interval(mins => g)) is null;
  select min(g) into m3 from generate_series(m2 + 65, 1315) g where public._push_quiet_reason(d + make_interval(mins => g)) is null;
  if m2 is null or m3 is null then raise exception 'NOTIF V2 ENGINE TEST: no allowed minutes tomorrow?'; end if;
  -- phones: s1 old app only (1.4.0) | s2..s9 new app; s4 notifications off on the phone; s5 one on + one off
  insert into public.push_tokens (token, user_id, platform, updated_at) values ('zz-test-154-legacy-1111111111', s[1], 'android', now());
  insert into public.push_tokens (token, user_id, platform, updated_at, notif_v, lang, notif_perm)
  select 'zz-test-154-v3-' || i || '-22222222222', s[i], 'android', now(), 3, 'fr', i <> 4 from generate_series(2, 9) i;
  insert into public.push_tokens (token, user_id, platform, updated_at, notif_v, lang, notif_perm)
  values ('zz-test-154-v3-5-off-333333333', s[5], 'android', now(), 3, 'ar', false);

  -- T1: day windows = the quiet rule, minute by minute (school day, Ramadan day, summer Tuesday, tomorrow)
  foreach q in array array['2026-12-13', '2027-02-15', '2027-07-06', d::text] loop
    w := public.notif_day_windows(q::date);
    for m in 0..1439 loop
      if (public._push_quiet_reason(q::date + make_interval(mins => m)) is null) <>
         exists (select 1 from jsonb_array_elements(w -> 'allowed') a where m >= (a ->> 0)::int and m < (a ->> 1)::int) then
        raise exception 'NOTIF V2 ENGINE TEST T1 FAILED: % minute %', q, m; end if;
    end loop;
  end loop;
  if public.notif_day_windows('2027-02-15') ->> 'day_type' <> 'ramadan' or public.notif_day_windows('2026-12-13') ->> 'day_type' <> 'school' then
    raise exception 'NOTIF V2 ENGINE TEST T1 FAILED: day types'; end if;
  v_ok := v_ok + 1;

  -- T2: mode off = nothing planned, nothing handed out
  update public.app_config set value = value || '{"mode": "off"}' where key = 'notif_v2';
  r := public.notif_plan_commit(d, 'rules_v1', jsonb_build_array(jsonb_build_object('u', s[2], 'kind', 'study', 'form', 'daily5', 'minute', m1)));
  if r ->> 'error' <> 'mode_off' or exists (select 1 from public.kl_notif_sends where user_id = s[2]) then
    raise exception 'NOTIF V2 ENGINE TEST T2 FAILED: %', r; end if;
  update public.app_config set value = value || '{"mode": "on"}' where key = 'notif_v2';
  v_ok := v_ok + 1;

  -- T3: plan inputs: notif_perm=false-only student never listed; old-app student listed as legacy
  r := public.notif_plan_inputs(d, null, null, 5000);
  if exists (select 1 from jsonb_array_elements(r -> 'students') e where (e ->> 'u')::uuid = s[4])
     or not exists (select 1 from jsonb_array_elements(r -> 'students') e where (e ->> 'u')::uuid = s[1]
                     and (e ->> 'legacy')::boolean and not (e ->> 'v3')::boolean)
     or r -> 'windows' is null then
    raise exception 'NOTIF V2 ENGINE TEST T3 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T4: Play 1.4.0 phone: ONLY the study "comeback"; anything else refused (legacy_kind)
  r := public.notif_plan_commit(d, 'rules_v1', jsonb_build_object('rows', jsonb_build_array(
         jsonb_build_object('u', s[1], 'kind', 'study', 'form', 'comeback', 'minute', m1),
         jsonb_build_object('u', s[1], 'kind', 'channels', 'minute', m2))));
  if (select status from public.kl_notif_sends where user_id = s[1] and kind = 'study') <> 'planned'
     or (select reason from public.kl_notif_sends where user_id = s[1] and kind = 'channels') <> 'legacy_kind' then
    raise exception 'NOTIF V2 ENGINE TEST T4 FAILED: %', r; end if;
  r := public.notif_plan_commit(d, 'rules_v1', jsonb_build_array(jsonb_build_object('u', s[1], 'kind', 'study', 'form', 'daily5', 'minute', m1)));
  if (r ->> 'planned')::int <> 0 then raise exception 'NOTIF V2 ENGINE TEST T4 FAILED: a planned row was replaced'; end if;
  v_ok := v_ok + 1;

  -- T5: budget: max 2 unasked a day (study + channels; a broadcast on top = 'budget'), 60-min gap
  insert into public.kl_broadcasts (title, body, audience, starts_at, ends_at, status, created_by, confirmed_at)
  values ('{"fr": "Test"}', '{"fr": "Test"}', '{"all": true}', (d + make_interval(mins => m3)) at time zone 'Africa/Algiers',
          (d + make_interval(mins => m3 + 180)) at time zone 'Africa/Algiers', 'scheduled', s[2], now()) returning id into v_bc;
  r := public.notif_plan_commit(d, 'rules_v1', jsonb_build_array(
         jsonb_build_object('u', s[2], 'kind', 'study', 'form', 'daily5', 'minute', m1),
         jsonb_build_object('u', s[2], 'kind', 'channels', 'minute', m2),
         jsonb_build_object('u', s[2], 'kind', 'broadcast', 'ref', v_bc::text, 'minute', m3),
         jsonb_build_object('u', s[3], 'kind', 'study', 'form', 'regular', 'minute', m1),
         jsonb_build_object('u', s[3], 'kind', 'channels', 'minute', m1 + 30)));   -- 07:30: never quiet
  -- broadcast first (priority): s2 gets broadcast + study, channels = budget
  if (select count(*) from public.kl_notif_sends where user_id = s[2] and status = 'planned') <> 2
     or (select reason from public.kl_notif_sends where user_id = s[2] and kind = 'channels') <> 'budget'
     or (select reason from public.kl_notif_sends where user_id = s[3] and kind = 'channels') <> 'gap' then
    raise exception 'NOTIF V2 ENGINE TEST T5 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T6: quiet minute (23:40) never planned; perm=false only = no_token
  r := public.notif_plan_commit(d, 'rules_v1', jsonb_build_array(
         jsonb_build_object('u', s[6], 'kind', 'study', 'form', 'regular', 'minute', mq),
         jsonb_build_object('u', s[4], 'kind', 'study', 'form', 'regular', 'minute', m1)));
  if (select reason from public.kl_notif_sends where user_id = s[6] and kind = 'study') <> 'quiet'
     or (select reason from public.kl_notif_sends where user_id = s[4] and kind = 'study') <> 'no_token' then
    raise exception 'NOTIF V2 ENGINE TEST T6 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T7: a skipped slot can be re-planned later (s6 at an allowed minute now)
  r := public.notif_plan_commit(d, 'rules_v1', jsonb_build_array(jsonb_build_object('u', s[6], 'kind', 'study', 'form', 'regular', 'minute', m1)));
  if (select status from public.kl_notif_sends where user_id = s[6] and kind = 'study') <> 'planned' then
    raise exception 'NOTIF V2 ENGINE TEST T7 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T8: switches independent + pause week: s7 channels OFF (study still planned), s8 paused (nothing)
  insert into public.kl_notif_prefs (user_id, channels) values (s[7], false);
  insert into public.kl_notif_prefs (user_id, paused_until) values (s[8], now() + interval '7 days');
  r := public.notif_plan_commit(d, 'rules_v1', jsonb_build_array(
         jsonb_build_object('u', s[7], 'kind', 'study', 'form', 'regular', 'minute', m1),
         jsonb_build_object('u', s[7], 'kind', 'channels', 'minute', m2),
         jsonb_build_object('u', s[8], 'kind', 'study', 'form', 'regular', 'minute', m1)));
  if (select status from public.kl_notif_sends where user_id = s[7] and kind = 'study') <> 'planned'
     or (select reason from public.kl_notif_sends where user_id = s[7] and kind = 'channels') <> 'switch_off'
     or (select reason from public.kl_notif_sends where user_id = s[8] and kind = 'study') <> 'paused' then
    raise exception 'NOTIF V2 ENGINE TEST T8 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T9: due at m1: legacy phone gets the comeback on its legacy token only; perm=false token of s5 never handed out;
  -- the study row of s7 is skipped at send time if the switch went off in between
  insert into public.kl_notif_sends (user_id, day, kind, form, planned_minute, status) values (s[5], d, 'study', 'regular', m1, 'planned');
  update public.kl_notif_prefs set study = false where user_id = s[7];
  r := public.notif_due((d + make_interval(mins => m1)) at time zone 'Africa/Algiers', '{}');
  x := (select e from jsonb_array_elements(r -> 'sends') e where e ->> 'kind' = 'study'
          and (e ->> 'sid')::bigint = (select id from public.kl_notif_sends where user_id = s[1] and kind = 'study'));
  if x is null or jsonb_array_length(x -> 'tokens') <> 1 or not (x #>> '{tokens,0,legacy}')::boolean or (x ->> 'u')::uuid <> s[1] then
    raise exception 'NOTIF V2 ENGINE TEST T9 FAILED (legacy): %', r; end if;
  x := (select e from jsonb_array_elements(r -> 'sends') e
         where (e ->> 'sid')::bigint = (select id from public.kl_notif_sends where user_id = s[5] and kind = 'study'));
  if x is null or jsonb_array_length(x -> 'tokens') <> 1 or x #>> '{tokens,0,t}' like '%off%' then
    raise exception 'NOTIF V2 ENGINE TEST T9 FAILED (perm): %', x; end if;
  if (select reason from public.kl_notif_sends where user_id = s[7] and kind = 'study') <> 'switch_off' then
    raise exception 'NOTIF V2 ENGINE TEST T9 FAILED (switch at send time)'; end if;
  v_ok := v_ok + 1;

  -- T10: report: sent only when FCM said OK; failed otherwise; dead token removed via push_dead_tokens
  select id into v_id from public.kl_notif_sends where user_id = s[5] and kind = 'study';
  r := public.notif_report(jsonb_build_object('results', jsonb_build_array(
         jsonb_build_object('sid', v_id, 'status', 'sent', 'ok', 1, 'legacy', 0, 'variant', 'study.regular.01'),
         jsonb_build_object('sid', (select id from public.kl_notif_sends where user_id = s[1] and kind = 'study'), 'status', 'sent', 'ok', 0,
                            'error', '503 UNAVAILABLE')),
         'dead', jsonb_build_array('zz-test-154-v3-9-22222222222')));
  r := public.notif_report(jsonb_build_array(jsonb_build_object('sid', (select id from public.kl_notif_sends where user_id = s[3] and kind = 'study'),
         'status', 'skipped', 'reason', 'outbox_dup')));
  if (select status || '/' || reason from public.kl_notif_sends where user_id = s[3] and kind = 'study') <> 'skipped/outbox_dup' then
    raise exception 'NOTIF V2 ENGINE TEST T10 FAILED (skipped): %', r; end if;
  if (select status from public.kl_notif_sends where id = v_id) <> 'sent'
     or (select status from public.kl_notif_sends where user_id = s[1] and kind = 'study') <> 'failed'
     or exists (select 1 from public.push_tokens where token = 'zz-test-154-v3-9-22222222222') then
    raise exception 'NOTIF V2 ENGINE TEST T10 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T11: crash recovery: queued and never reported for 3+ min = handed back ONCE (retry true), then never again
  select id into v_id from public.kl_notif_sends where user_id = s[6] and kind = 'study';
  if (select status from public.kl_notif_sends where id = v_id) <> 'queued' then raise exception 'NOTIF V2 ENGINE TEST T11 FAILED: not queued'; end if;
  r := public.notif_due((d + make_interval(mins => m1 + 4)) at time zone 'Africa/Algiers', '{}');
  if not exists (select 1 from jsonb_array_elements(r -> 'sends') e where (e ->> 'sid')::bigint = v_id and (e ->> 'retry')::boolean) then
    raise exception 'NOTIF V2 ENGINE TEST T11 FAILED (retry): %', r; end if;
  r := public.notif_due((d + make_interval(mins => m1 + 9)) at time zone 'Africa/Algiers', '{}');
  if exists (select 1 from jsonb_array_elements(r -> 'sends') e where (e ->> 'sid')::bigint = v_id) then
    raise exception 'NOTIF V2 ENGINE TEST T11 FAILED (twice)'; end if;
  v_ok := v_ok + 1;

  -- T12: at send time the budget is checked again: a 3rd unasked row slipped in (bug) is skipped 'budget'
  insert into public.kl_notif_sends (user_id, day, kind, form, planned_minute, status, sent_at)
  values (s[5], d, 'channels', null, m1, 'sent', now());
  insert into public.kl_notif_sends (user_id, day, kind, ref, planned_minute, status)
  values (s[5], d, 'broadcast', v_bc::text, m3, 'planned') returning id into v_id;
  perform public.notif_due((d + make_interval(mins => m3 + 1)) at time zone 'Africa/Algiers', '{}');
  if (select reason from public.kl_notif_sends where id = v_id) <> 'budget' then
    raise exception 'NOTIF V2 ENGINE TEST T12 FAILED: %', (select row_to_json(z) from public.kl_notif_sends z where id = v_id); end if;
  v_ok := v_ok + 1;

  -- T13: shadow = logged as 'skipped/shadow', nothing handed out; held kind = 'held'
  update public.app_config set value = value || '{"mode": "shadow"}' where key = 'notif_v2';
  insert into public.kl_notif_sends (user_id, day, kind, seq, form, planned_minute, status, ref, params)
  values (s[6], d, 'challenge', 9, 'single', m3, 'planned', 'ZZ13', '{"friend": "test_friend", "their": 1, "mine": 2, "n": 10}')
  returning id into v_id;
  r := public.notif_due((d + make_interval(mins => m3)) at time zone 'Africa/Algiers', '{}');
  if jsonb_array_length(r -> 'sends') <> 0 or (select reason from public.kl_notif_sends where id = v_id) <> 'shadow' then
    raise exception 'NOTIF V2 ENGINE TEST T13 FAILED (shadow): % / %', r, (select reason from public.kl_notif_sends where id = v_id); end if;
  update public.app_config set value = value || '{"mode": "on"}' where key = 'notif_v2';
  perform public.notif_hold_kind('broadcast', 'test');
  insert into public.kl_notif_sends (user_id, day, kind, ref, planned_minute, status)
  values (s[7], d, 'broadcast', v_bc::text, m3, 'planned') returning id into v_id;
  r := public.notif_due((d + make_interval(mins => m3 + 1)) at time zone 'Africa/Algiers', '{}');
  if (select status from public.kl_notif_sends where id = v_id) <> 'held' then
    raise exception 'NOTIF V2 ENGINE TEST T13 FAILED (held): %', r; end if;
  perform public.notif_release_kind('broadcast');
  if public._notif_held('broadcast') then raise exception 'NOTIF V2 ENGINE TEST T13 FAILED: release'; end if;
  v_ok := v_ok + 1;

  -- T14: Night Battle: subscribed only; a study push within 20 min of it = nb_gap; start push skipped if the
  -- 10-min push was opened
  insert into public.kl_nb_reminders (user_id, mode) values (s[3], 'every');
  r := public.notif_plan_commit(d, 'rules_v1', jsonb_build_array(
         jsonb_build_object('u', s[3], 'kind', 'nb', 'seq', 1, 'exact_at', (d + make_interval(mins => m3 + 10)) at time zone 'Africa/Algiers'),
         jsonb_build_object('u', s[3], 'kind', 'nb', 'seq', 2, 'exact_at', (d + make_interval(mins => m3 + 20)) at time zone 'Africa/Algiers'),
         jsonb_build_object('u', s[2], 'kind', 'nb', 'seq', 1, 'exact_at', (d + make_interval(mins => m3 + 10)) at time zone 'Africa/Algiers')));
  if (select count(*) from public.kl_notif_sends where user_id = s[3] and kind = 'nb' and status = 'planned') < 1
     or (select reason from public.kl_notif_sends where user_id = s[2] and kind = 'nb') <> 'not_subscribed' then
    raise exception 'NOTIF V2 ENGINE TEST T14 FAILED: %', r; end if;
  update public.kl_notif_sends set status = 'sent', opened_at = now()
   where user_id = s[3] and kind = 'nb' and seq = 1 and status = 'planned';
  if exists (select 1 from public.kl_notif_sends where user_id = s[3] and kind = 'nb' and seq = 2 and status = 'planned') then
    perform public.notif_due((d + make_interval(mins => m3 + 20)) at time zone 'Africa/Algiers', '{}');
    if (select reason from public.kl_notif_sends where user_id = s[3] and kind = 'nb' and seq = 2) <> 'opened_before' then
      raise exception 'NOTIF V2 ENGINE TEST T14 FAILED: start push not skipped'; end if;
  end if;
  v_ok := v_ok + 1;

  -- T15: challenge results: 3 single rows, then ONE grouped row; a duplicate is ignored
  r := public.notif_event_commit((select jsonb_agg(jsonb_build_object('creator', s[2], 'code', 'ZZ15' || i, 'friend', 'test_friend_' || i,
         'their', 8, 'mine', 7, 'n', 10)) from generate_series(1, 5) i));
  r := public.notif_event_commit(jsonb_build_array(jsonb_build_object('creator', s[2], 'code', 'ZZ151', 'friend', 'test_friend_1',
         'their', 8, 'mine', 7, 'n', 10)));
  if (select count(*) from public.kl_notif_sends where user_id = s[2] and kind = 'challenge' and seq <= 3) <> 3
     or (select count(*) from public.kl_notif_sends where user_id = s[2] and kind = 'challenge' and seq = 4) <> 1
     or (select (params ->> 'count')::int from public.kl_notif_sends where user_id = s[2] and kind = 'challenge' and seq = 4) <> 2
     or (r -> 'reasons' ->> 'dup')::int <> 1 then
    raise exception 'NOTIF V2 ENGINE TEST T15 FAILED: %', r; end if;
  r := public.notif_event_commit(jsonb_build_array(jsonb_build_object('creator', s[1], 'code', 'ZZ160', 'friend', 'test_friend_9',
         'their', 1, 'mine', 2, 'n', 10)));
  if (r -> 'reasons' ->> 'legacy_kind')::int <> 1 then raise exception 'NOTIF V2 ENGINE TEST T15 FAILED (legacy): %', r; end if;
  v_ok := v_ok + 1;

  -- T16: close day + back-off: 2 ignored days -> pause 3 days; closing the same day again changes nothing;
  -- retention removes only rows older than 90 days and keeps their counts
  insert into public.kl_notif_sends (user_id, day, kind, form, planned_minute, status, sent_at)
  values (s[9], today - 3, 'study', 'regular', m1, 'sent', now() - interval '3 days'),
         (s[9], today - 2, 'study', 'regular', m1, 'sent', now() - interval '2 days');
  perform public.notif_close_day(today - 3);
  perform public.notif_close_day(today - 2);
  perform public.notif_close_day(today - 2);
  if (select paused_until from public.kl_notif_state where user_id = s[9]) <> today - 2 + 3 then
    raise exception 'NOTIF V2 ENGINE TEST T16 FAILED: %', (select row_to_json(z) from public.kl_notif_state z where user_id = s[9]); end if;
  insert into public.kl_notif_sends (user_id, day, kind, form, planned_minute, status)
  values (s[9], today - 100, 'study', 'zz_old', m1, 'expired'), (s[9], today - 10, 'study', 'zz_new', m1, 'expired');
  r := public.notif_retention(90);
  if exists (select 1 from public.kl_notif_sends where form = 'zz_old')
     or not exists (select 1 from public.kl_notif_sends where form = 'zz_new')
     or (select n from public.kl_notif_daily_stats where form = 'zz_old' and day = today - 100) <> 1 then
    raise exception 'NOTIF V2 ENGINE TEST T16 FAILED (retention): %', r; end if;
  v_ok := v_ok + 1;

  -- T17: students cannot call the Worker functions; the old path (push_batch, register_push_token) untouched
  if has_function_privilege('authenticated', 'public.notif_due(timestamptz, jsonb)', 'execute')
     or has_function_privilege('authenticated', 'public.notif_plan_commit(date, text, jsonb)', 'execute')
     or has_function_privilege('anon', 'public.notif_report(jsonb)', 'execute')
     or has_function_privilege('authenticated', 'public.notif_retention(integer)', 'execute')
     or (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'push_batch') <> '261dba98b9d2e6957ddfa6529c7b649a'
     or (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'register_push_token') <> 'ee2d74da3aa5f254820707b94fe2881e' then
    raise exception 'NOTIF V2 ENGINE TEST T17 FAILED'; end if;
  v_ok := v_ok + 1;

  raise exception 'NOTIF V2 ENGINE TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
