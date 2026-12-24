-- 195_TEST_STUDY_DEFAULT_1830.sql - READ ONLY. Run after 194. Expected: "195 TEST: ALL 4 PASSED".
do $$
declare d date; w jsonb; v jsonb; n int := 0;
begin
  select value into v from public.app_config where key = 'notif_v2';
  if v -> 'study_default' is distinct from '{"school": "18:30", "free": "18:30"}'::jsonb then
    raise exception 'T1 FAILED: study_default is %', v -> 'study_default'; end if;
  if v ->> 'mode' is null then raise exception 'T2 FAILED: the mode is gone'; end if;
  for d in select x::date from generate_series(date '2027-01-04', date '2027-01-10', interval '1 day') x loop
    w := public.notif_day_windows(d);
    if (w ->> 'ramadan')::boolean is not true then
      n := n + 1;
      if (w ->> 'study_default')::int <> 1110 then raise exception 'T3 FAILED: % gives %', d, w ->> 'study_default'; end if;
      if not exists (select 1 from jsonb_array_elements(w -> 'allowed') a where (a ->> 0)::int <= 1110 and (a ->> 1)::int > 1110) then
        raise exception 'T4 FAILED: 18:30 is a quiet time on %', d; end if;
    end if;
  end loop;
  if n = 0 then raise exception 'T3 FAILED: no normal day checked'; end if;
end $$;
select '195 TEST: ALL 4 PASSED' as result;
