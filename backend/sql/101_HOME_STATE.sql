-- 101_HOME_STATE.sql  (launch job 4: the home.json Worker's ONE call per student)
--
-- get_home_state(): what the kl-home Worker needs to build a student's Home (spotlight + shelves), in ONE light
-- read. The Worker calls it with the student's own login token (so it only ever sees that student), at most
-- about once per 15 minutes per student (it caches the result). Read only: nothing is written.
-- Returns: stream (se / m / null), new_student, first_match_done, daily5_today, streak {current, today_done},
-- bac {date, confirmed, days_left}, lang. No name, no school, no wilaya.
--
-- New function only (no existing function changed). Safe to run twice. No DROP, no delete.
-- Test: 102_TEST_HOME_STATE.sql (changes nothing).
-- Expected result (last select): ready = true.

begin;

create or replace function public.get_home_state()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  today date := public.algiers_today();
  p public.profiles; st public.study_stats;
  v_bac timestamptz; v_fm boolean; v_d5 boolean; v_any boolean;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  select * into p from public.profiles x where x.id = uid;
  select * into st from public.study_stats s where s.user_id = uid;
  v_fm := exists (select 1 from public.kl_first_match f where f.user_id = uid);
  v_d5 := exists (select 1 from public.kl_daily5_results r where r.user_id = uid and r.day = today);
  v_any := v_fm or exists (select 1 from public.kl_daily5_results r where r.user_id = uid)
           or coalesce(st.current_streak, 0) > 0 or st.last_active_date is not null;
  begin
    v_bac := (select c.value #>> '{}' from public.app_config c where c.key = 'bac_date')::timestamptz;
  exception when others then v_bac := null;
  end;
  return jsonb_build_object(
    'stream', case when p.track = 'bac' and lower(p.bac_stream) in ('se', 'm') then lower(p.bac_stream) end,
    'new_student', not v_any,
    'first_match_done', v_fm,
    'daily5_today', v_d5,
    'streak', jsonb_build_object(
      'current', case when st.last_active_date >= today - 1 then coalesce(st.current_streak, 0) else 0 end,
      'today_done', coalesce(st.last_active_date = today, false)),
    'bac', jsonb_build_object(
      'date', v_bac,
      'confirmed', coalesce((select (c.value #>> '{}')::boolean from public.app_config c
                              where c.key = 'bac_date_confirmed'), false),
      'days_left', case when v_bac is null then null
                        else greatest((v_bac at time zone 'Africa/Algiers')::date - today, 0) end),
    'lang', coalesce(p.preferred_language, 'ar'));
end $$;

revoke all on function public.get_home_state() from public, anon;
grant execute on function public.get_home_state() to authenticated;

commit;

-- Check (read only)
select to_regprocedure('public.get_home_state()') is not null as ready;
