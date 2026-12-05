-- 97_ROLLBACK_STREAK_WEEK.sql - ONLY if the engineer asks. Never part of a normal hand-off.
-- get_streak back to the file-79 text (no "week"). No DROP, nothing deleted.
begin;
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
    'to_celebrate', coalesce((select jsonb_agg(m.milestone order by m.milestone) from public.kl_streak_milestones m
                               where m.user_id = uid and m.celebrated_at is null), '[]'::jsonb));
end $$;
commit;
select 'get_streak back to 79' as result;
