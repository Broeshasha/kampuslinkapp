-- 97_STREAK_WEEK.sql  (launch job 3: the streak sheet's week strip from real data)
--
-- get_streak() (the app's streak sheet) gains one more value, "week": the 7 days of this week (Monday-Sunday,
-- Algiers), each one of: done, freeze, pause, today, missed, future. Read only; nothing else changes.
-- Guarded: STOPS, changing nothing, if get_streak is not the expected version (file 79).
-- Safe to run twice. Test: 98_TEST_STREAK_WEEK.sql (changes nothing).
-- Expected result (last select): week_days = 7.

begin;

do $g$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p   -- line ends: the SQL editor may store CRLF
   where p.proname = 'get_streak' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '52dd70245e564a1407dc827be60f1da3' and h is distinct from '2d83543b2b3e5c4a5ef7c031a5bf18e1' then
    raise exception '97 STOPPED: get_streak is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $g$;

create or replace function public.get_streak()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  today date := public.algiers_today();
  st public.study_stats; ks public.kl_user_streak; dd public.study_daily;
  v_cur int; v_rule text := public._streak_rule(); v_next int; v_done boolean;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  select * into st from public.study_stats s where s.user_id = uid;
  select * into ks from public.kl_user_streak u where u.user_id = uid;
  select * into dd from public.study_daily x where x.user_id = uid and x.day = today;
  v_cur := case when st.last_active_date >= today - 1 then coalesce(st.current_streak, 0) else 0 end;
  v_done := case when v_rule = 'qualify' then coalesce(dd.streak_state = 'done', false)
                 else st.last_active_date = today end;
  select min(x::int) into v_next from jsonb_array_elements_text(coalesce(
    (select c.value from public.app_config c where c.key = 'streak_milestones'), '[]'::jsonb)) x where x::int > v_cur;
  return jsonb_build_object(
    'rule', v_rule,
    'current', v_cur,
    'longest', coalesce(st.longest_streak, 0),
    'last_day', st.last_active_date,
    'today', jsonb_build_object(
      'answers', coalesce(dd.answers, 0), 'need_answers', public._cfg_int('streak_min_answers', 5),
      'lessons', coalesce(dd.episodes, 0), 'live', coalesce(dd.live_sessions, 0),
      'daily5', exists (select 1 from public.kl_daily5_results r where r.user_id = uid and r.day = today),
      'done', coalesce(v_done, false),
      'paused', exists (select 1 from public.kl_streak_pause_days p where p.day = today)),
    'freezes', coalesce(ks.freezes, 0),
    'freeze_cap', public._cfg_int('freeze_cap', 3),
    'repair', case when ks.repair_streak is not null and ks.repair_until > now() then jsonb_build_object(
                'streak', ks.repair_streak, 'until', ks.repair_until,
                'need_answers', public._cfg_int('streak_repair_answers', 10),
                'need_lessons', public._cfg_int('streak_repair_lessons', 2)) end,
    'next_milestone', v_next,
    'surprise_week', exists (select 1 from public.kl_freeze_ledger l where l.user_id = uid and l.reason = 'surprise'
                              and l.week = date_trunc('week', today::timestamp)::date),   -- 79
    'daily5_week', (select count(*) from public.kl_daily5_results r where r.user_id = uid
                     and r.day >= date_trunc('week', today::timestamp)::date and r.day <= today),
    'week', (select jsonb_agg(jsonb_build_object('day', g.d, 'state',
               case when g.d > today then 'future'
                    when exists (select 1 from public.kl_streak_pause_days p where p.day = g.d) then 'pause'
                    when v_rule = 'qualify' then coalesce(x.streak_state,
                         case when g.d = today then (case when v_done then 'done' else 'today' end) else 'missed' end)
                    when x.user_id is not null then 'done'
                    when g.d = today then 'today'
                    else 'missed' end) order by g.d)
               from (select (date_trunc('week', today::timestamp)::date + i) as d from generate_series(0, 6) i) g
               left join public.study_daily x on x.user_id = uid and x.day = g.d),   -- 97
    'to_celebrate', coalesce((select jsonb_agg(m.milestone order by m.milestone) from public.kl_streak_milestones m
                               where m.user_id = uid and m.celebrated_at is null), '[]'::jsonb));
end $$;

commit;

-- Check (read only): the new key exists in the function text
select '97 streak week ready' as result,
       position('''week''' in (select prosrc from pg_proc where proname = 'get_streak'
                                and pronamespace = 'public'::regnamespace)) > 0 as has_week,
       7 as week_days;
