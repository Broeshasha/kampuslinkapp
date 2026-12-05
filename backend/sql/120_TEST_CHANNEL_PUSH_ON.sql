-- 120_TEST_CHANNEL_PUSH_ON.sql - run AFTER 119 (any time of day). Changes nothing (ends with an error on purpose,
-- so the test student, phone and bells it makes are rolled back). Nothing is deleted.
-- Expected last line: "CHANNEL PUSH ON TEST: ALL 6 PASSED (...) (rolled back on purpose)".
-- With 121 run, every check uses a chosen clock (full check at any hour). Before 121: the "now" check is full only
-- between 17:00 and 21:59 outside the Maghrib window (it says so).
do $t$
declare
  v_uid uuid; r jsonb; v_ok int := 0; v_n int; v_open boolean; v_has121 boolean; m time; v_at timestamptz;
  now_dz timestamp := now() at time zone 'Africa/Algiers';
  today date := (now() at time zone 'Africa/Algiers')::date;
  v_src text;
  v_mode text;
begin
  -- T1: the switch is ON, max 3 a day
  if (select value from public.app_config where key = 'push_channels_enabled') is distinct from 'true'::jsonb
     or public._cfg_int('push_channels_max_day', 3) <> 3 then
    raise exception 'CHANNEL PUSH ON TEST T1 FAILED: switch or max'; end if;
  v_ok := v_ok + 1;

  -- T2: the push run stops in a quiet time BEFORE the channel part (Maghrib / night / school) and the channel part
  -- keeps its rules (bell, 13:05-21:59, max a day, school hours)
  v_has121 := to_regprocedure('public._push_batch_at(integer, timestamp with time zone)') is not null;
  select prosrc into v_src from pg_proc where proname = case when v_has121 then '_push_batch_at' else 'push_batch' end;
  if position('_push_quiet_reason(now_dz) is not null then return out' in v_src) = 0
     or position('_push_quiet_reason(now_dz) is not null then return out' in v_src) > position('kl_channel_members' in v_src)
     or position('where m.joined and m.push' in v_src) = 0
     or position('between 13 * 60 + 5 and 21 * 60 + 59' in v_src) = 0
     or position('push_channels_max_day' in v_src) = 0
     or position('when 2 then 12 * 60 when 5 then 0 when 6 then 0 else 17 * 60 end' in v_src) = 0 then
    raise exception 'CHANNEL PUSH ON TEST T2 FAILED: a channel rule is missing'; end if;
  select maghrib into m from public.kl_prayer_times where day = today;
  if m is null or public._push_quiet_reason(today + m + interval '5 minutes') is distinct from 'maghrib' then
    raise exception 'CHANNEL PUSH ON TEST T2 FAILED: today''s Maghrib window (%)', m; end if;
  v_ok := v_ok + 1;

  -- a student with a phone, 4 bells ON and 1 bell OFF (all rolled back at the end)
  select p.id into v_uid from public.profiles p
   where not exists (select 1 from public.kl_channel_push_log l where l.user_id = p.id and l.day >= today)
   order by p.id limit 1;
  if v_uid is null then raise exception 'CHANNEL PUSH ON TEST: no profile'; end if;
  insert into public.push_tokens (token, user_id, platform, updated_at)
  values ('zz-test-token-120', v_uid, 'android', now()) on conflict (token) do update set user_id = excluded.user_id;
  insert into public.kl_channel_members (user_id, channel_id, joined, push) values
    (v_uid, 'se-maths', true, true), (v_uid, 'se-physics', true, true), (v_uid, 'se-svt', true, true),
    (v_uid, 'm-maths', true, true), (v_uid, 'm-svt', true, false)
  on conflict (user_id, channel_id) do update set joined = excluded.joined, push = excluded.push;
  update public.user_reminder_state set unsubscribed = false, stopped = false, paused_until = null where user_id = v_uid;

  if v_has121 then
    -- T3: 5 min after today's Maghrib -> nothing
    execute 'select public._push_batch_at(300, $1)' into r using (today + m + interval '5 minutes') at time zone 'Africa/Algiers';
    if exists (select 1 from jsonb_array_elements(r) x where x ->> 'kind' = 'channel' and x -> 'tokens' ? 'zz-test-token-120') then
      raise exception 'CHANNEL PUSH ON TEST T3 FAILED: channel push in the Maghrib window'; end if;
    v_ok := v_ok + 1;
    -- T4: 45 min after Maghrib (evening, window open) -> exactly 3, never the bell-off channel
    v_at := (today + m + interval '45 minutes') at time zone 'Africa/Algiers';
    execute 'select public._push_batch_at(300, $1)' into r using v_at;
    select count(*) into v_n from jsonb_array_elements(r) x where x ->> 'kind' = 'channel' and x -> 'tokens' ? 'zz-test-token-120';
    if v_n <> 3 or exists (select 1 from jsonb_array_elements(r) x where x ->> 'channel' = 'm-svt'
                                                                    and x -> 'tokens' ? 'zz-test-token-120') then
      raise exception 'CHANNEL PUSH ON TEST T4 FAILED: % pushes', v_n; end if;
    v_ok := v_ok + 1;
    -- T5: a second run the same evening sends nothing more
    execute 'select public._push_batch_at(300, $1)' into r using v_at + interval '15 minutes';
    if exists (select 1 from jsonb_array_elements(r) x where x ->> 'kind' = 'channel' and x -> 'tokens' ? 'zz-test-token-120') then
      raise exception 'CHANNEL PUSH ON TEST T5 FAILED: pushed twice'; end if;
    v_ok := v_ok + 1;
    -- T6: tomorrow (nothing sent yet that day) at 22:30 (night) and 12:30 (before 13:05) -> nothing
    execute 'select public._push_batch_at(300, $1)' into r using (today + 1 + time '22:30') at time zone 'Africa/Algiers';
    if exists (select 1 from jsonb_array_elements(r) x where x ->> 'kind' = 'channel' and x -> 'tokens' ? 'zz-test-token-120') then
      raise exception 'CHANNEL PUSH ON TEST T6 FAILED: night'; end if;
    execute 'select public._push_batch_at(300, $1)' into r using (today + 1 + time '12:30') at time zone 'Africa/Algiers';
    if exists (select 1 from jsonb_array_elements(r) x where x ->> 'kind' = 'channel' and x -> 'tokens' ? 'zz-test-token-120') then
      raise exception 'CHANNEL PUSH ON TEST T6 FAILED: before 13:05'; end if;
    v_ok := v_ok + 1;
    v_mode := 'full check, chosen clock';
  else
    -- before 121: the real clock (as 106)
    v_open := public._push_quiet_reason(now_dz) is null
              and extract(hour from now_dz) * 60 + extract(minute from now_dz) between 13 * 60 + 5 and 21 * 60 + 59
              and extract(hour from now_dz) * 60 + extract(minute from now_dz) >=
                  (case extract(isodow from now_dz)::int when 2 then 12 * 60 when 5 then 0 when 6 then 0 else 17 * 60 end);
    r := public.push_batch(300);
    select count(*) into v_n from jsonb_array_elements(r) x where x ->> 'kind' = 'channel' and x -> 'tokens' ? 'zz-test-token-120';
    if (v_open and v_n <> 3) or (not v_open and v_n <> 0) then
      raise exception 'CHANNEL PUSH ON TEST T3 FAILED: % pushes (open now: %)', v_n, v_open; end if;
    v_ok := v_ok + 1;
    if exists (select 1 from jsonb_array_elements(r) x where x ->> 'channel' = 'm-svt' and x -> 'tokens' ? 'zz-test-token-120') then
      raise exception 'CHANNEL PUSH ON TEST T4 FAILED: bell-off channel pushed'; end if;
    v_ok := v_ok + 1;
    r := public.push_batch(300);
    if exists (select 1 from jsonb_array_elements(r) x where x ->> 'kind' = 'channel' and x -> 'tokens' ? 'zz-test-token-120') then
      raise exception 'CHANNEL PUSH ON TEST T5 FAILED: pushed twice'; end if;
    v_ok := v_ok + 2;
    v_mode := case when v_open then 'full check now' else 'quiet or closed now - partial check; after 121 it is always full' end;
  end if;

  raise exception 'CHANNEL PUSH ON TEST: ALL % PASSED (%) (rolled back on purpose)', v_ok, v_mode;
end $t$;
