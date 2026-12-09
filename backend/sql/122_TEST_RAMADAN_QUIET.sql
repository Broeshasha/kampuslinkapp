-- 122_TEST_RAMADAN_QUIET.sql - run AFTER 121 (any time of day). Changes nothing: it ends with an error on purpose,
-- so everything it does (a test phone, bells, a test Ramadan setting, test pushes) is rolled back. Nothing is deleted.
-- It uses a chosen clock (_push_batch_at), so it checks Maghrib, Ramadan nights and school hours at any hour.
-- Expected last line: "RAMADAN + CHANNEL TEST: ALL 9 PASSED (rolled back on purpose)".
do $t$
declare
  v_ok int := 0; v_uid uuid; r jsonb; v_n int; m time; v_cfg jsonb; v_from date; v_to date; v_src text;
  v_fp text; d date := '2027-02-15';   -- Monday in Ramadan (test dates below)
  at_ timestamp;
begin
  -- T1: the real setting (as the founder has it now) is readable: its first and last day are Ramadan, the days
  -- around are not
  select value into v_cfg from public.app_config where key = 'ramadan';
  v_from := (v_cfg ->> 'from')::date; v_to := (v_cfg ->> 'to')::date;
  if v_cfg is null or public._ramadan_cfg(v_from - 1) is not null or public._ramadan_cfg(v_to + 1) is not null
     or (coalesce(v_cfg -> 'enabled', 'true'::jsonb) <> 'false'::jsonb
         and (public._ramadan_cfg(v_from) is null or public._ramadan_cfg(v_to) is null)) then
    raise exception 'RAMADAN TEST T1 FAILED: the ramadan setting (%)', v_cfg; end if;
  v_ok := v_ok + 1;

  -- the founder's estimate as a fixed test setting (rolled back): 8 Feb - 9 Mar 2027
  update public.app_config set value = '{"enabled": true, "from": "2027-02-08", "to": "2027-03-09", "estimated": true,
    "nb_start": "21:45", "nb_reminder_minutes_before": 10, "night_quiet_from": "23:30", "maghrib_quiet_before": 30,
    "maghrib_quiet_after": 30, "daily5_slots": {"after_school": "21:15", "after_dinner": "22:15", "late_evening": "22:45"},
    "server_nudge": {"earliest": "22:00", "latest": "23:15"}}'::jsonb where key = 'ramadan';

  -- T2: outside Ramadan the 115 rule is unchanged (Mon 7 Dec 2026 school day, Tue 8, Fri 11, winter break, Maghrib)
  select maghrib into m from public.kl_prayer_times where day = '2026-12-12';
  if public._push_quiet_reason('2026-12-07 06:59') is distinct from 'night'
     or public._push_quiet_reason('2026-12-07 22:00') is distinct from 'night'
     or public._push_quiet_reason('2026-12-07 10:00') is distinct from 'school'
     or public._push_quiet_reason('2026-12-07 16:59') is distinct from 'school'
     or public._push_quiet_reason('2026-12-08 12:00') is not null
     or public._push_quiet_reason('2026-12-11 10:00') is not null
     or public._push_quiet_reason('2026-12-21 10:00') is not null
     or public._push_quiet_reason('2026-12-12'::date + m - interval '31 minutes') is not null
     or public._push_quiet_reason('2026-12-12'::date + m - interval '30 minutes') is distinct from 'maghrib'
     or public._push_quiet_reason('2026-12-12'::date + m + interval '29 minutes') is distinct from 'maghrib'
     or public._push_quiet_reason('2026-12-12'::date + m + interval '30 minutes') is not null
     or public._push_quiet_reason('2027-03-10 22:00') is distinct from 'night'          -- the day after Ramadan
     or public._push_quiet_reason('2027-02-07 22:00') is distinct from 'night' then     -- the day before
    raise exception 'RAMADAN TEST T2 FAILED: normal days changed'; end if;
  v_ok := v_ok + 1;

  -- T3: Ramadan day: night quiet from 23:30, iftar window, school hours unchanged
  select maghrib into m from public.kl_prayer_times where day = d;
  if public._push_quiet_reason(d + time '22:00') is not null
     or public._push_quiet_reason(d + time '23:29') is not null
     or public._push_quiet_reason(d + time '23:30') is distinct from 'night'
     or public._push_quiet_reason(d + time '06:59') is distinct from 'night'
     or public._push_quiet_reason(d + time '10:00') is distinct from 'school'
     or public._push_quiet_reason(d + time '16:59') is distinct from 'school'
     or public._push_quiet_reason('2027-02-16 12:00') is not null                       -- Tuesday afternoon free
     or public._push_quiet_reason(d + m) is distinct from 'maghrib'                     -- iftar
     or public._push_quiet_reason(d + m + interval '29 minutes') is distinct from 'maghrib'
     or public._push_quiet_reason(d + m + interval '30 minutes') is not null
     or public._push_quiet_reason(d + m - interval '30 minutes') is distinct from 'maghrib'
     or public._push_quiet_reason(d + m - interval '31 minutes') is not null then
    raise exception 'RAMADAN TEST T3 FAILED (maghrib %)', m; end if;
  v_ok := v_ok + 1;

  -- T4: server nudge times (own time / slot + 60; Ramadan: slot's Ramadan time + 60, between 22:00 and 23:15)
  if public._push_nudge_minute('2026-12-13', '18:30', '19:00') <> 19 * 60 + 30
     or public._push_nudge_minute('2026-12-13', '21:00', '19:00') <> 21 * 60 + 30
     or public._push_nudge_minute('2026-12-13', null, '19:00') <> 20 * 60
     or public._push_nudge_minute(d, '18:30', '19:00') <> 22 * 60 + 15                   -- after_school 21:15
     or public._push_nudge_minute(d, '20:30', '19:00') <> 23 * 60 + 15                   -- after_dinner 22:15
     or public._push_nudge_minute(d, '21:30', '19:00') <> 23 * 60 + 15                   -- late_evening 22:45
     or public._push_nudge_minute(d, '19:00', '19:00') <> 22 * 60                        -- own time
     or public._push_nudge_minute(d, null, '18:00') <> 22 * 60 then
    raise exception 'RAMADAN TEST T4 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T5: a broken setting never stops the push job: normal rules
  update public.app_config set value = '{"from": "8 Feb", "to": "2027-03-09"}'::jsonb where key = 'ramadan';
  if public._ramadan_cfg(d) is not null or public._push_quiet_reason(d + time '22:00') is distinct from 'night' then
    raise exception 'RAMADAN TEST T5 FAILED: bad dates'; end if;
  update public.app_config set value = '{"from": "2027-02-08", "to": "2027-03-09", "night_quiet_from": "99:99",
    "maghrib_quiet_after": "x", "daily5_slots": 5}'::jsonb where key = 'ramadan';
  if (public._ramadan_cfg(d) ->> 'night_from')::int <> 22 * 60 or (public._ramadan_cfg(d) ->> 'maghrib_after')::int <> 30
     or public._push_nudge_minute(d, '18:30', '19:00') <> 22 * 60 then
    raise exception 'RAMADAN TEST T5 FAILED: bad values'; end if;
  update public.app_config set value = value || '{"enabled": false, "night_quiet_from": "23:30"}'::jsonb where key = 'ramadan';
  if public._ramadan_cfg(d) is not null then raise exception 'RAMADAN TEST T5 FAILED: switch off'; end if;
  update public.app_config set value = '{"enabled": true, "from": "2027-02-08", "to": "2027-03-09",
    "night_quiet_from": "23:30", "maghrib_quiet_before": 30, "maghrib_quiet_after": 30,
    "daily5_slots": {"after_school": "21:15", "after_dinner": "22:15", "late_evening": "22:45"},
    "server_nudge": {"earliest": "22:00", "latest": "23:15"}}'::jsonb where key = 'ramadan';
  v_ok := v_ok + 1;

  -- a test student (not a push tester) with a phone: 4 bells ON (incl. the TM physics channel), 1 OFF
  select p.id into v_uid from public.profiles p
   where not exists (select 1 from public.kl_push_testers k where k.user_id = p.id)
   order by p.id limit 1;
  if v_uid is null then raise exception 'RAMADAN TEST: no profile'; end if;
  insert into public.push_tokens (token, user_id, platform, updated_at)
  values ('zz-test-token-122', v_uid, 'android', now()) on conflict (token) do update set user_id = excluded.user_id;
  insert into public.kl_channel_members (user_id, channel_id, joined, push) values
    (v_uid, 'm-maths', true, true), (v_uid, 'mtm-physics', true, true), (v_uid, 'se-maths', true, true),
    (v_uid, 'se-physics', true, true), (v_uid, 'm-svt', true, false)
  on conflict (user_id, channel_id) do update set joined = excluded.joined, push = excluded.push;
  if exists (select 1 from public.user_reminder_state where user_id = v_uid) then
    update public.user_reminder_state set step = 0, last_active_at = '2027-01-01 12:00+01', last_sent_at = null,
           unsubscribed = false, stopped = false, paused_until = null, study_time = '18:30',
           study_days = '{1,2,3,4,5,6,7}' where user_id = v_uid;
  else
    insert into public.user_reminder_state (user_id, step, last_active_at, unsubscribed, stopped, study_time, study_days)
    values (v_uid, 0, '2027-01-01 12:00+01', false, false, '18:30', '{1,2,3,4,5,6,7}');
  end if;

  -- T6: comeback nudge (the 85 push): normal Monday 18 Jan 2027 at 19:30 (18:30 + 60); in Ramadan not at 22:10,
  -- yes at 22:15 (Ramadan time of the after_school slot 21:15 + 60) - after 22:00, which was "night" before 121.
  -- (p_limit 1: this student has the newest last_active_at, so only this student is looked at)
  r := public._push_batch_at(1, timestamptz '2027-01-18 19:30+01');
  if not exists (select 1 from jsonb_array_elements(r) x where x ->> 'kind' = 'comeback' and x -> 'tokens' ? 'zz-test-token-122') then
    raise exception 'RAMADAN TEST T6 FAILED: no comeback at 19:30 on a normal day (%)', r; end if;
  r := public._push_batch_at(1, timestamptz '2027-02-15 22:10+01');
  if exists (select 1 from jsonb_array_elements(r) x where x -> 'tokens' ? 'zz-test-token-122') then
    raise exception 'RAMADAN TEST T6 FAILED: comeback before 22:15 in Ramadan'; end if;
  r := public._push_batch_at(1, timestamptz '2027-02-15 22:15+01');
  if not exists (select 1 from jsonb_array_elements(r) x where x ->> 'kind' = 'comeback' and x -> 'tokens' ? 'zz-test-token-122') then
    raise exception 'RAMADAN TEST T6 FAILED: no comeback at 22:15 in Ramadan (%)', r; end if;
  r := public._push_batch_at(1, timestamptz '2027-02-17 23:30+01');                     -- 23:30 = night in Ramadan
  if jsonb_array_length(r) > 0 and exists (select 1 from jsonb_array_elements(r) x where coalesce(x ->> 'test', '') <> 'true') then
    raise exception 'RAMADAN TEST T6 FAILED: push at 23:30 in Ramadan'; end if;
  v_ok := v_ok + 1;

  -- T7: channel pushes in Ramadan keep their rules (only the channel part: comeback / daily pushes off here)
  update public.app_config set value = '[]'::jsonb where key = 'push_missed_days';
  update public.app_config set value = 'false'::jsonb where key = 'push_daily5_enabled';
  update public.app_config set value = 'true'::jsonb where key = 'push_channels_enabled';
  select maghrib into m from public.kl_prayer_times where day = '2027-02-18';             -- Thursday in Ramadan
  r := public._push_batch_at(5000, ('2027-02-18'::date + m + interval '10 minutes') at time zone 'Africa/Algiers');
  if exists (select 1 from jsonb_array_elements(r) x where x -> 'tokens' ? 'zz-test-token-122') then
    raise exception 'RAMADAN TEST T7 FAILED: channel push at iftar'; end if;
  r := public._push_batch_at(5000, timestamptz '2027-02-18 16:30+01');                    -- school hours
  if exists (select 1 from jsonb_array_elements(r) x where x -> 'tokens' ? 'zz-test-token-122') then
    raise exception 'RAMADAN TEST T7 FAILED: channel push in school hours'; end if;
  r := public._push_batch_at(5000, timestamptz '2027-02-18 22:30+01');                    -- after 21:59 (Ramadan too)
  if exists (select 1 from jsonb_array_elements(r) x where x -> 'tokens' ? 'zz-test-token-122') then
    raise exception 'RAMADAN TEST T7 FAILED: channel push after 21:59'; end if;
  r := public._push_batch_at(5000, ('2027-02-18'::date + m + interval '45 minutes') at time zone 'Africa/Algiers');
  select count(*) into v_n from jsonb_array_elements(r) x where x ->> 'kind' = 'channel' and x -> 'tokens' ? 'zz-test-token-122';
  if v_n <> 3
     or not exists (select 1 from jsonb_array_elements(r) x where x ->> 'channel' = 'mtm-physics' and x -> 'tokens' ? 'zz-test-token-122')
     or exists (select 1 from jsonb_array_elements(r) x where x ->> 'channel' = 'm-svt' and x -> 'tokens' ? 'zz-test-token-122')
     or not exists (select 1 from jsonb_array_elements(r) x where x -> 'tokens' ? 'zz-test-token-122'
                    and x ->> 'body' = public._channel_push_body((select coalesce(preferred_language, 'fr') from public.profiles where id = v_uid), x ->> 'channel')) then
    raise exception 'RAMADAN TEST T7 FAILED: % channel pushes (want 3, TM physics in, bell-off out)', v_n; end if;
  r := public._push_batch_at(5000, ('2027-02-18'::date + m + interval '60 minutes') at time zone 'Africa/Algiers');
  if exists (select 1 from jsonb_array_elements(r) x where x -> 'tokens' ? 'zz-test-token-122') then
    raise exception 'RAMADAN TEST T7 FAILED: more than 3 a day'; end if;
  update public.app_config set value = 'false'::jsonb where key = 'push_channels_enabled';
  r := public._push_batch_at(5000, ('2027-02-19'::date + time '15:00') at time zone 'Africa/Algiers');   -- switch off
  if exists (select 1 from jsonb_array_elements(r) x where x -> 'tokens' ? 'zz-test-token-122') then
    raise exception 'RAMADAN TEST T7 FAILED: channel push while switched off'; end if;
  v_ok := v_ok + 1;

  -- T8: founder "Test channel push": testers only, one a minute, sent at the next run (also in a quiet time),
  -- to this phone only, with the real channel text
  perform set_config('request.jwt.claims', '', true);
  if public.channel_push_test_me(null, false) ->> 'error' is distinct from 'signed_out' then
    raise exception 'RAMADAN TEST T8 FAILED: signed out'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
  update public.app_config set value = '[]'::jsonb where key = 'push_channel_testers';
  if public.channel_push_test_me('zz-test-token-122', true) ->> 'error' is distinct from 'not_allowed' then
    raise exception 'RAMADAN TEST T8 FAILED: a student could ask'; end if;
  v_fp := 'sha256:' || encode(sha256(convert_to(lower(v_uid::text), 'UTF8')), 'hex');
  update public.app_config set value = jsonb_build_array(v_fp) where key = 'push_channel_testers';
  r := public.channel_push_test_me('zz-test-token-122', false);
  if r ->> 'ok' <> 'true' or r ->> 'queued' <> 'false' or not (r -> 'check' ?& array['switch_on', 'quiet', 'window_open',
       'bell_channels', 'sent_today', 'max_day', 'phones', 'would_send_now']) or (r -> 'check' ->> 'bell_channels')::int <> 4 then
    raise exception 'RAMADAN TEST T8 FAILED: check only (%)', r; end if;
  r := public.channel_push_test_me('zz-test-token-122', true);
  if r ->> 'ok' <> 'true' or r ->> 'queued' <> 'true' or r ->> 'this_phone' <> 'true' or r::text like '%zz-test-token%'
     or r::text like '%' || v_uid::text || '%' then
    raise exception 'RAMADAN TEST T8 FAILED: queue (%)', r; end if;
  if public.channel_push_test_me('zz-test-token-122', true) ->> 'error' is distinct from 'too_soon' then
    raise exception 'RAMADAN TEST T8 FAILED: twice in a minute'; end if;
  r := public._push_batch_at(5000, now());
  if (select count(*) from jsonb_array_elements(r) x where x ->> 'test' = 'true' and x -> 'tokens' = '["zz-test-token-122"]'::jsonb
        and x ->> 'kind' = 'channel' and x ->> 'channel' = 'm-maths' and x ->> 'title' = 'Fhemt'
        and x ->> 'body' = public._channel_push_body((select coalesce(preferred_language, 'fr') from public.profiles where id = v_uid), 'm-maths')) <> 1 then
    raise exception 'RAMADAN TEST T8 FAILED: not sent at the next run (%)', r; end if;
  r := public._push_batch_at(5000, now());
  if exists (select 1 from jsonb_array_elements(r) x where x ->> 'test' = 'true' and x -> 'tokens' ? 'zz-test-token-122') then
    raise exception 'RAMADAN TEST T8 FAILED: test sent twice'; end if;
  select prosrc into v_src from pg_proc where proname = '_push_batch_at';
  if position('kl_channel_push_tests' in v_src) > position('_push_quiet_reason(now_dz) is not null then return out' in v_src) then
    raise exception 'RAMADAN TEST T8 FAILED: the test waits for a quiet time to end'; end if;
  perform set_config('request.jwt.claims', '', true);
  v_ok := v_ok + 1;

  -- T9: the live job is the wrapper; one quiet rule; the Worker's watch knows Ramadan
  select prosrc into v_src from pg_proc where proname = 'push_batch';
  if position('_push_batch_at(p_limit, now())' in v_src) = 0 then raise exception 'RAMADAN TEST T9 FAILED: push_batch'; end if;
  select prosrc into v_src from pg_proc where proname = '_push_batch_at';
  if position('>= 22' in v_src) > 0 or position('now()' in v_src) > 0
     or (length(v_src) - length(replace(v_src, '_push_nudge_minute(today, s.study_time', ''))) / length('_push_nudge_minute(today, s.study_time') <> 2
     or position('^(se|m|mtm)-(maths|physics|svt)$' in v_src) = 0 then
    raise exception 'RAMADAN TEST T9 FAILED: _push_batch_at'; end if;
  if not (public.autopilot_watch_state() ? 'ramadan_today') then raise exception 'RAMADAN TEST T9 FAILED: watch'; end if;
  if has_function_privilege('anon', 'public.channel_push_test_me(text, boolean)', 'execute')
     or has_function_privilege('authenticated', 'public._push_batch_at(integer, timestamp with time zone)', 'execute')
     or not has_function_privilege('authenticated', 'public.channel_push_test_me(text, boolean)', 'execute') then
    raise exception 'RAMADAN TEST T9 FAILED: grants'; end if;
  v_ok := v_ok + 1;

  raise exception 'RAMADAN + CHANNEL TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
