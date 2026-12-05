-- 79_ROLLBACK_SURPRISE_FREEZE.sql - ONLY if 79 causes a problem. Puts the 3 functions back as 75 / 77 left
-- them. The index and any freezes already given stay (no DROP, no delete). Safe to run twice.
begin;
create or replace function public._apply_daily5_done(p_uid uuid, pl jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_at  timestamptz := public._op_at(pl);                       -- clamped: not future, max 14 days old
  v_day date := (v_at at time zone 'Africa/Algiers')::date;      -- the day it was DONE (offline ok)
  v_stream text := lower(coalesce(pl ->> 'stream', ''));
  v_score  int := least(greatest(coalesce(nullif(pl ->> 'score', '')::int, 0), 0), 5);
  v_secs   int := least(greatest(coalesce(nullif(pl ->> 'seconds', '')::int, 0), 0), 3600);
begin
  if v_stream not in ('se', 'm') then v_stream := 'other'; end if;
  insert into public.kl_daily5_results (user_id, day, stream, score, seconds, done_at)
  values (p_uid, v_day, v_stream, v_score, v_secs, v_at)
  on conflict (user_id, day) do nothing;
  if found then
    perform public._touch_activity(p_uid, 50, v_day);           -- XP (capped) + streak day
  end if;
end $$;

create or replace function public._earn_freeze(p_user uuid, p_reason text, p_day date)
returns boolean language plpgsql security definer set search_path = public as $$
declare
  v_week date := date_trunc('week', p_day::timestamp)::date;
  fz int;
begin
  if p_reason = 'answers10' and exists (select 1 from public.kl_freeze_ledger l
       where l.user_id = p_user and l.reason = 'answers10' and l.week = v_week) then
    return false;
  end if;
  insert into public.kl_user_streak (user_id) values (p_user) on conflict (user_id) do nothing;
  select u.freezes into fz from public.kl_user_streak u where u.user_id = p_user for update;
  if coalesce(fz, 0) >= public._cfg_int('freeze_cap', 3) then return false; end if;
  update public.kl_user_streak set freezes = freezes + 1, updated_at = now() where user_id = p_user;
  insert into public.kl_freeze_ledger (user_id, delta, reason, week) values (p_user, 1, p_reason, v_week);
  return true;
end $$;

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
    'to_celebrate', coalesce((select jsonb_agg(m.milestone order by m.milestone) from public.kl_streak_milestones m
                               where m.user_id = uid and m.celebrated_at is null), '[]'::jsonb));
end $$;

commit;

select bool_and(case p.proname
         when '_apply_daily5_done' then md5(replace(p.prosrc, chr(13), '')) = '2cc82c4bcab43bce7bce8c16b7700498'
         when '_earn_freeze'       then md5(replace(p.prosrc, chr(13), '')) = '6264d13bb1ba0bab9d1371a25cecb675'
         when 'get_streak'         then md5(replace(p.prosrc, chr(13), '')) = '36369a18112cbb440212af295e8b4d56' end) as three_functions_back_to_77
  from pg_proc p
 where p.pronamespace = 'public'::regnamespace and p.proname in ('_apply_daily5_done', '_earn_freeze', 'get_streak');
