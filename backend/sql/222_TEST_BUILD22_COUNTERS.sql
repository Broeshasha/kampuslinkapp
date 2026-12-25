-- 222_TEST_BUILD22_COUNTERS.sql - run AFTER 221. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- Expected last line: "BUILD 22 COUNTERS TEST: ALL 6 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u uuid; r jsonb; t public.lesson_clip_totals; blocked int := 0;
begin
  if to_regprocedure('public.lesson_clip_counts(integer, jsonb)') is null then raise exception 'BUILD 22 COUNTERS TEST T1 FAILED: 221 has not run'; end if;
  select id into u from public.profiles order by id limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  update public.app_config set value = 'false'::jsonb where key = 'lesson_clips';
  if public.lesson_clip_counts(22, '[{"clip":"TST-C99","shown":1}]') ->> 'error' <> 'off' then raise exception 'BUILD 22 COUNTERS TEST T1 FAILED: counted while off'; end if;
  v_ok := v_ok + 1;
  update public.app_config set value = 'true'::jsonb where key = 'lesson_clips';
  r := public.lesson_clip_counts(22, '[{"clip":"TST-C99","shown":3,"played":2,"replayed":1,"finished":1,"q_total":4,"q_right":3},{"clip":"bad name","shown":5},{"clip":"TST-C99","shown":1e20,"played":-4,"q_total":2,"q_right":9},7]');
  select * into t from public.lesson_clip_totals where clip = 'TST-C99' and day = public.algiers_today();
  if (r ->> 'rows')::int <> 2 or (t.shown, t.played, t.replayed, t.finished, t.q_total, t.q_right) is distinct from (53, 2, 1, 1, 6, 5) then raise exception 'BUILD 22 COUNTERS TEST T2 FAILED: % %', r, t; end if;
  v_ok := v_ok + 1;
  if public.lesson_clip_counts(21, '[]') ->> 'error' <> 'bad_build' or public.lesson_clip_counts(22, '{}') ->> 'error' <> 'bad_rows'
     or public.lesson_clip_counts(22, null) ->> 'error' <> 'bad_rows' then raise exception 'BUILD 22 COUNTERS TEST T3 FAILED'; end if;
  v_ok := v_ok + 1;
  r := public.app_seen(22, '{"home_first": 2, "other": 5}');
  if r ->> 'ok' <> 'true' or not exists (select 1 from public.kl_app_seen s where s.user_id = u and s.day = public.algiers_today()
       and (s.flags ->> 'home_first')::int >= 2 and not s.flags ? 'other') then raise exception 'BUILD 22 COUNTERS TEST T4 FAILED'; end if;
  v_ok := v_ok + 1;
  perform public.brain_shadow_save('2000-01-01', 'shadow', '{"moved": 3}', 0);
  perform public.brain_shadow_save('2000-01-01', 'shadow', '{"moved": 4}', 1);
  if (select totals ->> 'moved' || '/' || errors from public.brain_shadow_totals where day = '2000-01-01') <> '4/1' then raise exception 'BUILD 22 COUNTERS TEST T5 FAILED'; end if;
  v_ok := v_ok + 1;
  set local role authenticated;
  begin perform 1 from public.lesson_clip_totals; exception when insufficient_privilege then blocked := blocked + 1; end;
  begin perform 1 from public.brain_shadow_totals; exception when insufficient_privilege then blocked := blocked + 1; end;
  begin perform public.brain_shadow_save('2000-01-02', 'shadow', '{}', 0); exception when insufficient_privilege then blocked := blocked + 1; end;
  reset role;
  if blocked <> 3 then raise exception 'BUILD 22 COUNTERS TEST T6 FAILED: % of 3 closed', blocked; end if;
  v_ok := v_ok + 1;
  raise exception 'BUILD 22 COUNTERS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
