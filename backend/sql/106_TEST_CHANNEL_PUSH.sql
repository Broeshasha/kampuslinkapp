-- 106_TEST_CHANNEL_PUSH.sql - run AFTER 105, best between 17:00 and 21:59 (Algiers), when channel pushes may go out.
-- Changes nothing (ends with an error on purpose, so every change made by the test - including switching channel
-- pushes on for a moment - is rolled back). Nothing is deleted. Expected last line:
-- "CHANNEL PUSH TEST: ALL 5 PASSED (full check) (rolled back on purpose)". Outside 17:00-21:59 it says
-- "(time window closed - partial check, run again between 17:00 and 21:59)".
do $t$
declare
  v_uid uuid; r jsonb; v_ok int := 0; v_n int; v_open boolean;
  now_dz timestamp := now() at time zone 'Africa/Algiers';
  m int := extract(hour from (now() at time zone 'Africa/Algiers')) * 60
           + extract(minute from (now() at time zone 'Africa/Algiers'));
begin
  v_open := m between 13 * 60 + 5 and 21 * 60 + 59
            and m >= (case extract(isodow from now_dz)::int when 2 then 12 * 60 when 5 then 0 when 6 then 0 else 17 * 60 end);
  select p.id into v_uid from public.profiles p order by p.id limit 1;
  if v_uid is null then raise exception 'CHANNEL PUSH TEST: no profile'; end if;

  -- a student with a phone token, 4 subject channels with the bell ON and 1 with the bell OFF
  insert into public.push_tokens (token, user_id, platform, updated_at)
  values ('zz-test-token-106', v_uid, 'android', now()) on conflict (token) do update set user_id = excluded.user_id;
  insert into public.kl_channel_members (user_id, channel_id, joined, push) values
    (v_uid, 'se-maths', true, true), (v_uid, 'se-physics', true, true), (v_uid, 'se-svt', true, true),
    (v_uid, 'm-maths', true, true), (v_uid, 'm-svt', true, false)
  on conflict (user_id, channel_id) do update set joined = excluded.joined, push = excluded.push;
  update public.user_reminder_state set unsubscribed = false, stopped = false, paused_until = null where user_id = v_uid;

  -- T1: switch OFF (as after 105): no channel push at all
  r := public.push_batch(300);
  if exists (select 1 from jsonb_array_elements(r) x where x ->> 'kind' = 'channel') then
    raise exception 'CHANNEL PUSH TEST T1 FAILED: sent while switched off'; end if;
  v_ok := v_ok + 1;

  -- T2: switch ON: window open -> max 3 channel pushes for this student, bell-off channel never; closed -> none
  update public.app_config set value = 'true'::jsonb where key = 'push_channels_enabled';
  r := public.push_batch(300);
  select count(*) into v_n from jsonb_array_elements(r) x
   where x ->> 'kind' = 'channel' and x -> 'tokens' ? 'zz-test-token-106';
  if (v_open and v_n <> 3) or (not v_open and v_n <> 0) then
    raise exception 'CHANNEL PUSH TEST T2 FAILED: % pushes (window open: %)', v_n, v_open; end if;
  if exists (select 1 from jsonb_array_elements(r) x where x ->> 'channel' = 'm-svt') then
    raise exception 'CHANNEL PUSH TEST T2 FAILED: bell-off channel pushed'; end if;
  v_ok := v_ok + 1;

  -- T3: a second run the same day sends nothing more to this student
  r := public.push_batch(300);
  if exists (select 1 from jsonb_array_elements(r) x where x ->> 'kind' = 'channel' and x -> 'tokens' ? 'zz-test-token-106') then
    raise exception 'CHANNEL PUSH TEST T3 FAILED: pushed twice'; end if;
  v_ok := v_ok + 1;

  -- T4: the 1-a-day log of the daily / comeback pushes is not used by channel pushes
  if v_open and exists (select 1 from public.kl_push_log l where l.user_id = v_uid and l.day = now_dz::date
                                                          and l.kind = 'channel') then
    raise exception 'CHANNEL PUSH TEST T4 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T5: each push carries its channel (the app opens that channel)
  if v_open and (select count(*) from public.kl_channel_push_log where user_id = v_uid and day = now_dz::date) <> 3 then
    raise exception 'CHANNEL PUSH TEST T5 FAILED'; end if;
  v_ok := v_ok + 1;

  raise exception 'CHANNEL PUSH TEST: ALL % PASSED (%) (rolled back on purpose)', v_ok,
    case when v_open then 'full check' else 'time window closed - partial check, run again between 17:00 and 21:59' end;
end $t$;
