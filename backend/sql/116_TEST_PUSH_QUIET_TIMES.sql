-- 116_TEST_PUSH_QUIET_TIMES.sql - run AFTER 115 (any time). Changes nothing (ends with an error on purpose).
-- Expected last line: "QUIET TIMES TEST: ALL 4 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; m time; r text;
begin
  -- T1: night + school days (Mon 7 Dec 2026 = school day, Tue 8 Dec, Fri 11 Dec, Sat 12 Dec)
  if public._push_quiet_reason('2026-12-07 06:59') is distinct from 'night'
     or public._push_quiet_reason('2026-12-07 22:00') is distinct from 'night'
     or public._push_quiet_reason('2026-12-07 10:00') is distinct from 'school'
     or public._push_quiet_reason('2026-12-07 16:59') is distinct from 'school'
     or public._push_quiet_reason('2026-12-08 12:00') is not null           -- Tuesday afternoon is free
     or public._push_quiet_reason('2026-12-11 10:00') is not null           -- Friday
     or public._push_quiet_reason('2026-12-12 10:00') is not null then      -- Saturday
    raise exception 'QUIET TIMES TEST T1 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T2: holidays have no school rule (winter break Mon 21 Dec 2026, Yennayer Tue 12 Jan 2027)
  if public._push_quiet_reason('2026-12-21 10:00') is not null
     or public._push_quiet_reason('2027-01-12 09:00') is not null then
    raise exception 'QUIET TIMES TEST T2 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T3: Maghrib +-30 min (Sat 12 Dec 2026 from the table)
  select maghrib into m from public.kl_prayer_times where day = '2026-12-12';
  if m is null
     or public._push_quiet_reason('2026-12-12'::date + m - interval '31 minutes') is not null
     or public._push_quiet_reason('2026-12-12'::date + m - interval '30 minutes') is distinct from 'maghrib'
     or public._push_quiet_reason('2026-12-12'::date + m + interval '29 minutes') is distinct from 'maghrib'
     or public._push_quiet_reason('2026-12-12'::date + m + interval '30 minutes') is not null then
    raise exception 'QUIET TIMES TEST T3 FAILED (maghrib %)', m; end if;
  v_ok := v_ok + 1;

  -- T4: push_batch uses the rule; right now it gives nothing during a quiet time
  -- (after 121 the rule lives in _push_batch_at, which push_batch calls)
  if position('_push_quiet_reason(now_dz)' in (select string_agg(prosrc, ' ') from pg_proc
                                               where proname in ('push_batch', '_push_batch_at'))) = 0 then
    raise exception 'QUIET TIMES TEST T4 FAILED: push_batch does not use the rule'; end if;
  r := public._push_quiet_reason((now() at time zone 'Africa/Algiers')::timestamp);
  if r is not null and jsonb_array_length(coalesce(to_jsonb(public.push_batch(50)), '[]'::jsonb)) > 0 then
    raise exception 'QUIET TIMES TEST T4 FAILED: pushes during %', r; end if;
  v_ok := v_ok + 1;

  raise exception 'QUIET TIMES TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
