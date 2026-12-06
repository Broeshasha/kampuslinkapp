-- 126_TEST_PUSH_SPACING.sql - run AFTER 125 (any time of day). Proves the advisor's notes 1, 2 and 4.
-- Changes nothing: it ends with an error on purpose, so everything it does (2 test phones, bells, test settings,
-- test pushes) is rolled back. Nothing is deleted. Chosen clock (_push_batch_at): any hour works.
-- Expected last line: "PUSH SPACING TEST: ALL 8 PASSED (rolled back on purpose)".
do $t$
declare
  v_ok int := 0; v_uid uuid; v_uid2 uuid; r jsonb; px jsonb; v_n int; v_src text; v_fp text; v_lang text;
  at_ timestamptz; v_times text := ''; v_chans text[] := '{}'; v_runs int := 0;
begin
  -- T1 (note 2): a bad study_time never throws and counts as no time (the default); good times unchanged
  if public._push_nudge_minute('2027-01-18', '18h', '19:00') <> 20 * 60
     or public._push_nudge_minute('2027-01-18', '25:00', '19:00') <> 20 * 60
     or public._push_nudge_minute('2027-01-18', '18:61', '19:00') <> 20 * 60
     or public._push_nudge_minute('2027-01-18', 'abc', '18:00') <> 19 * 60
     or public._push_nudge_minute('2027-01-18', ':', '18:00') <> 19 * 60
     or public._push_nudge_minute('2027-01-18', '', '18:00') <> 19 * 60
     or public._push_nudge_minute('2027-01-18', null, '18:00') <> 19 * 60
     or public._push_nudge_minute('2027-01-18', '99999999999:00', '18:00') <> 19 * 60
     or public._push_nudge_minute('2027-01-18', '18:30', '19:00') <> 19 * 60 + 30
     or public._push_nudge_minute('2027-01-18', '18:30:00', '19:00') <> 19 * 60 + 30
     or public._push_nudge_minute('2027-01-18', ' 7:05 ', '19:00') <> 8 * 60 + 5
     or public._push_nudge_minute('2027-01-18', '21:00', '19:00') <> 21 * 60 + 30
     or public._push_nudge_minute('2027-01-18', 'x', 'bad') <> 21 * 60 then              -- bad default = 20:00 + 60
    raise exception 'PUSH SPACING TEST T1 FAILED: bad study_time (normal day)'; end if;
  -- Ramadan (the founder's setting as a fixed test value, rolled back): bad time = default, kept in 22:00-23:15
  update public.app_config set value = '{"enabled": true, "from": "2027-02-08", "to": "2027-03-09", "estimated": true,
    "nb_start": "21:45", "nb_reminder_minutes_before": 10, "night_quiet_from": "23:30", "maghrib_quiet_before": 30,
    "maghrib_quiet_after": 30, "daily5_slots": {"after_school": "21:15", "after_dinner": "22:15", "late_evening": "22:45"},
    "server_nudge": {"earliest": "22:00", "latest": "23:15"}, "channel_window": {"from": "22:00", "to": "23:15"}}'::jsonb
   where key = 'ramadan';
  if public._push_nudge_minute('2027-02-15', '18h', '19:00') <> 22 * 60
     or public._push_nudge_minute('2027-02-15', '25:00', '22:00') <> 23 * 60
     or public._push_nudge_minute('2027-02-15', '18:30', '19:00') <> 22 * 60 + 15 then
    raise exception 'PUSH SPACING TEST T1 FAILED: bad study_time (Ramadan)'; end if;
  v_ok := v_ok + 1;

  -- two test students (not push testers), each with a test phone
  select p.id into v_uid from public.profiles p
   where not exists (select 1 from public.kl_push_testers k where k.user_id = p.id) order by p.id limit 1;
  select p.id into v_uid2 from public.profiles p
   where not exists (select 1 from public.kl_push_testers k where k.user_id = p.id) and p.id > v_uid order by p.id limit 1;
  if v_uid2 is null then raise exception 'PUSH SPACING TEST: needs 2 profiles'; end if;
  select coalesce(preferred_language, 'fr') into v_lang from public.profiles where id = v_uid;
  insert into public.push_tokens (token, user_id, platform, updated_at) values
    ('zz-test-token-126a', v_uid, 'android', now()), ('zz-test-token-126b', v_uid2, 'android', now())
  on conflict (token) do update set user_id = excluded.user_id;
  update public.app_config set value = 'false'::jsonb where key = 'push_channels_enabled';
  update public.app_config set value = 'false'::jsonb where key = 'push_daily5_enabled';

  -- T2 (note 2): bad study_time rows ('25:00', '18h') no longer stop the run: both students get their comeback push
  -- at the default time (18:00 + 60 = 19:00) on a normal Monday, nobody before
  insert into public.user_reminder_state (user_id, step, last_active_at, unsubscribed, stopped, study_time, study_days)
  values (v_uid, 0, '2027-01-01 12:00+01', false, false, '25:00', '{1,2,3,4,5,6,7}'),
         (v_uid2, 0, '2027-01-01 11:00+01', false, false, '18h', '{1,2,3,4,5,6,7}')
  on conflict (user_id) do update set step = 0, last_active_at = excluded.last_active_at, last_sent_at = null,
    unsubscribed = false, stopped = false, paused_until = null, study_time = excluded.study_time,
    study_days = excluded.study_days;
  r := public._push_batch_at(5000, timestamptz '2027-01-18 18:55+01');
  if exists (select 1 from jsonb_array_elements(r) x where x -> 'tokens' ?| array['zz-test-token-126a', 'zz-test-token-126b']) then
    raise exception 'PUSH SPACING TEST T2 FAILED: comeback before the default time'; end if;
  -- (only templates without a name are used; switching the comeback templates off here = the fallback text)
  update public.kl_notification_templates set enabled = false where kind = 'comeback';
  r := public._push_batch_at(5000, timestamptz '2027-01-18 19:00+01');
  if not exists (select 1 from jsonb_array_elements(r) x where x ->> 'kind' = 'comeback' and x -> 'tokens' ? 'zz-test-token-126a')
     or not exists (select 1 from jsonb_array_elements(r) x where x ->> 'kind' = 'comeback' and x -> 'tokens' ? 'zz-test-token-126b') then
    raise exception 'PUSH SPACING TEST T2 FAILED: a bad study_time stopped a comeback push (%)', r; end if;
  v_ok := v_ok + 1;

  -- T3 (note 1): the fallback title is Fhemt (never KampusLink) in every language
  if exists (select 1 from jsonb_array_elements(r) x where x -> 'tokens' ?| array['zz-test-token-126a', 'zz-test-token-126b']
             and x ->> 'title' <> 'Fhemt') then
    raise exception 'PUSH SPACING TEST T3 FAILED: title (%)', r; end if;
  select prosrc into v_src from pg_proc where proname = '_push_batch_at';
  if position('KampusLink' in v_src) > 0 or (length(v_src) - length(replace(v_src, 'title := ''Fhemt''; body := ', '')))
                                              / length('title := ''Fhemt''; body := ') <> 3 then
    raise exception 'PUSH SPACING TEST T3 FAILED: KampusLink still in _push_batch_at'; end if;
  v_ok := v_ok + 1;

  -- channel pushes only from here (comeback / daily pushes off)
  update public.app_config set value = '[]'::jsonb where key = 'push_missed_days';
  update public.app_config set value = 'true'::jsonb where key = 'push_channels_enabled';
  update public.app_config set value = '3'::jsonb where key = 'push_channels_max_day';
  -- student A: 4 bells ON (incl. TM physics) + 1 OFF; student B: 1 bell ON
  insert into public.kl_channel_members (user_id, channel_id, joined, push) values
    (v_uid, 'm-maths', true, true), (v_uid, 'mtm-physics', true, true), (v_uid, 'se-maths', true, true),
    (v_uid, 'se-physics', true, true), (v_uid, 'm-svt', true, false), (v_uid2, 'se-svt', true, true)
  on conflict (user_id, channel_id) do update set joined = excluded.joined, push = excluded.push;

  -- T4 (note 4): a normal Friday, a run every 15 minutes 12:00-23:45: student A gets ONE push per run, 60 minutes
  -- apart (13:15, 14:15, 15:15), 3 different channels, the bell-off channel never, then nothing; student B one push
  for at_ in select generate_series(timestamptz '2027-01-22 12:00+01', timestamptz '2027-01-22 23:45+01', interval '15 minutes') loop
    r := public._push_batch_at(5000, at_);
    select count(*) into v_n from jsonb_array_elements(r) x where x -> 'tokens' ? 'zz-test-token-126a';
    if v_n > 1 then raise exception 'PUSH SPACING TEST T4 FAILED: % pushes in one run at %', v_n, at_; end if;
    for px in select * from jsonb_array_elements(r) e where e -> 'tokens' ? 'zz-test-token-126a' loop
      v_times := v_times || to_char(at_ at time zone 'Africa/Algiers', 'HH24:MI') || ' ';
      v_chans := v_chans || (px ->> 'channel');
      if px ->> 'kind' <> 'channel' or px ->> 'body' <> public._channel_push_body(v_lang, px ->> 'channel') then
        raise exception 'PUSH SPACING TEST T4 FAILED: text (%)', px; end if;
    end loop;
    if exists (select 1 from jsonb_array_elements(r) e where e -> 'tokens' ? 'zz-test-token-126b') then
      v_runs := v_runs + 1; end if;
  end loop;
  if v_times <> '13:15 14:15 15:15 ' or v_chans @> array['m-svt'] or (select count(distinct c) from unnest(v_chans) c) <> 3
     or v_runs <> 1 then
    raise exception 'PUSH SPACING TEST T4 FAILED: A at % (%), B % push(es)', v_times, v_chans, v_runs; end if;
  -- 59 minutes is not enough, 60 is (Saturday 23 Jan: 13:15, not 14:14, yes 14:15)
  r := public._push_batch_at(5000, timestamptz '2027-01-23 13:15+01');
  if not exists (select 1 from jsonb_array_elements(r) e where e -> 'tokens' ? 'zz-test-token-126a') then
    raise exception 'PUSH SPACING TEST T4 FAILED: no push at 13:15 on Saturday'; end if;
  if exists (select 1 from jsonb_array_elements(public._push_batch_at(5000, timestamptz '2027-01-23 14:14+01')) e
             where e -> 'tokens' ? 'zz-test-token-126a') then
    raise exception 'PUSH SPACING TEST T4 FAILED: a second push 59 minutes later'; end if;
  if not exists (select 1 from jsonb_array_elements(public._push_batch_at(5000, timestamptz '2027-01-23 14:15+01')) e
                 where e -> 'tokens' ? 'zz-test-token-126a') then
    raise exception 'PUSH SPACING TEST T4 FAILED: no second push 60 minutes later'; end if;
  v_ok := v_ok + 1;

  -- T5 (note 4, Ramadan): Thursday 18 Feb 2027, a run every 15 minutes 12:00-23:45: student A gets ONE combined push
  -- at 22:00 (no channel id, its 3 first bell channels, logged for all 3), nothing else that day; B the usual text
  v_times := ''; v_runs := 0;
  for at_ in select generate_series(timestamptz '2027-02-18 12:00+01', timestamptz '2027-02-18 23:45+01', interval '15 minutes') loop
    r := public._push_batch_at(5000, at_);
    for px in select * from jsonb_array_elements(r) e where e -> 'tokens' ? 'zz-test-token-126a' loop
      v_times := v_times || to_char(at_ at time zone 'Africa/Algiers', 'HH24:MI') || ' ';
      if px ->> 'kind' <> 'channel' or px ? 'channel' or jsonb_array_length(px -> 'channels') <> 3
         or px -> 'channels' ? 'm-svt' or px ->> 'title' <> 'Fhemt'
         or px ->> 'body' <> (case v_lang when 'ar' then 'أسئلة جديدة في قنواتك: هل تعرف الإجابات؟'
                                         when 'en' then 'New questions in your channels: do you know the answers?'
                                         else 'Nouvelles questions dans tes chaînes : tu connais les réponses ?' end) then
        raise exception 'PUSH SPACING TEST T5 FAILED: combined push (%)', px; end if;
    end loop;
    for px in select * from jsonb_array_elements(r) e where e -> 'tokens' ? 'zz-test-token-126b' loop
      v_runs := v_runs + 1;
      if px ->> 'channel' <> 'se-svt' or px ->> 'body' <> public._channel_push_body(
           (select coalesce(preferred_language, 'fr') from public.profiles where id = v_uid2), 'se-svt') then
        raise exception 'PUSH SPACING TEST T5 FAILED: one-channel push in Ramadan (%)', px; end if;
    end loop;
  end loop;
  if v_times <> '22:00 ' or v_runs <> 1
     or (select count(*) from public.kl_channel_push_log where user_id = v_uid and day = '2027-02-18') <> 3 then
    raise exception 'PUSH SPACING TEST T5 FAILED: A at %, B % push(es)', v_times, v_runs; end if;
  v_ok := v_ok + 1;

  -- T6: switched off = nothing; a student whose 3 pushes are done = nothing; max_day 1 = one push a day
  update public.app_config set value = 'false'::jsonb where key = 'push_channels_enabled';
  if exists (select 1 from jsonb_array_elements(public._push_batch_at(5000, timestamptz '2027-01-29 14:00+01')) e
             where e -> 'tokens' ? 'zz-test-token-126a') then
    raise exception 'PUSH SPACING TEST T6 FAILED: switched off'; end if;
  update public.app_config set value = 'true'::jsonb where key = 'push_channels_enabled';
  update public.app_config set value = '1'::jsonb where key = 'push_channels_max_day';
  v_n := 0;
  for at_ in select generate_series(timestamptz '2027-01-29 13:00+01', timestamptz '2027-01-29 21:45+01', interval '15 minutes') loop
    select v_n + count(*) into v_n from jsonb_array_elements(public._push_batch_at(5000, at_)) e
     where e -> 'tokens' ? 'zz-test-token-126a';
  end loop;
  if v_n <> 1 then raise exception 'PUSH SPACING TEST T6 FAILED: % pushes with max 1 a day', v_n; end if;
  update public.app_config set value = '3'::jsonb where key = 'push_channels_max_day';
  v_ok := v_ok + 1;

  -- T7: founder "Test channel push" check: "spaced" false 10 minutes after a channel push, true 61 minutes after
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
  v_fp := 'sha256:' || encode(sha256(convert_to(lower(v_uid::text), 'UTF8')), 'hex');
  insert into public.app_config (key, value) values ('push_channel_testers', jsonb_build_array(v_fp))
  on conflict (key) do update set value = excluded.value;
  insert into public.kl_channel_push_log (user_id, day, channel_id, tokens, created_at)
  values (v_uid, (now() at time zone 'Africa/Algiers')::date, 'zz-test', 1, now() - interval '10 minutes')
  on conflict (user_id, day, channel_id) do update set created_at = excluded.created_at;
  r := public.channel_push_test_me('zz-test-token-126a', false);
  if r ->> 'ok' <> 'true' or r -> 'check' ->> 'spaced' <> 'false' or r -> 'check' ->> 'would_send_now' <> 'false' then
    raise exception 'PUSH SPACING TEST T7 FAILED: 10 minutes after (%)', r; end if;
  update public.kl_channel_push_log set created_at = now() - interval '61 minutes'
   where user_id = v_uid and channel_id = 'zz-test';
  r := public.channel_push_test_me('zz-test-token-126a', false);
  if r -> 'check' ->> 'spaced' <> 'true' then raise exception 'PUSH SPACING TEST T7 FAILED: 61 minutes after (%)', r; end if;
  perform set_config('request.jwt.claims', '', true);
  v_ok := v_ok + 1;

  -- T8: the live job is the wrapper; no clock but the chosen one; grants unchanged
  select prosrc into v_src from pg_proc where proname = 'push_batch';
  if position('_push_batch_at(p_limit, now())' in v_src) = 0 then raise exception 'PUSH SPACING TEST T8 FAILED: push_batch'; end if;
  select prosrc into v_src from pg_proc where proname = '_push_batch_at';
  if position('>= 22' in v_src) > 0 or position('now()' in v_src) > 0
     or position('l.created_at > p_now - interval ''60 minutes''' in v_src) = 0
     or position('^(se|m|mtm)-(maths|physics|svt)$' in v_src) = 0
     or position('between (v_ram ->> ''channel_from'')::int and (v_ram ->> ''channel_to'')::int' in v_src) = 0 then
    raise exception 'PUSH SPACING TEST T8 FAILED: _push_batch_at'; end if;
  if has_function_privilege('anon', 'public.channel_push_test_me(text, boolean)', 'execute')
     or has_function_privilege('authenticated', 'public._push_batch_at(integer, timestamp with time zone)', 'execute')
     or has_function_privilege('authenticated', 'public._push_nudge_minute(date, text, text)', 'execute')
     or has_function_privilege('anon', 'public._push_nudge_minute(date, text, text)', 'execute')
     or not has_function_privilege('authenticated', 'public.channel_push_test_me(text, boolean)', 'execute') then
    raise exception 'PUSH SPACING TEST T8 FAILED: grants'; end if;
  v_ok := v_ok + 1;

  raise exception 'PUSH SPACING TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
