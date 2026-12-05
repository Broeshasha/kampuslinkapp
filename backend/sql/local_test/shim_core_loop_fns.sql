-- LOCAL TEST ONLY: live texts of _touch_activity and log_study_time (= file 59, confirmed 1 Dec 2026).
CREATE OR REPLACE FUNCTION public._touch_activity(p_user uuid, p_xp integer DEFAULT 0, p_day date DEFAULT NULL::date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  -- B09: the day the work was DONE (offline ops arrive later); never in the future.
  today date := least(coalesce(p_day, public.algiers_today()), public.algiers_today());
  st    public.study_stats;
  streak integer; missed integer; fz integer;
  v_cap  integer := public._cfg_int('xp_daily_cap', 500);
  v_got  integer;
  v_xp   integer := greatest(coalesce(p_xp, 0), 0);
begin
  insert into public.study_stats (user_id) values (p_user) on conflict (user_id) do nothing;
  select * into st from public.study_stats where user_id = p_user for update;

  if v_xp > 0 then
    insert into public.study_daily (user_id, day) values (p_user, today) on conflict (user_id, day) do nothing;
    select coalesce(d.xp, 0) into v_got from public.study_daily d where d.user_id = p_user and d.day = today;
    v_xp := least(v_xp, greatest(v_cap - coalesce(v_got, 0), 0));
    if v_xp > 0 then
      update public.study_daily set xp = xp + v_xp where user_id = p_user and day = today;
    end if;
  end if;

  streak := coalesce(st.current_streak, 0);
  -- B09: work from a day BEFORE the last active day (second phone, late op) adds its XP to that day
  -- but never rewrites the streak.
  if st.last_active_date is not null and today < st.last_active_date then
    update public.study_stats set xp = xp + v_xp where user_id = p_user;
    return;
  end if;
  if st.last_active_date is distinct from today then
    if st.last_active_date = today - 1 then
      streak := streak + 1;
    else
      missed := case when st.last_active_date is null then null else today - st.last_active_date - 1 end;
      select u.freezes into fz from public.kl_user_streak u where u.user_id = p_user for update;
      if missed is not null and streak > 0 and missed between 1 and public._cfg_int('freeze_max_gap_days', 3) and coalesce(fz, 0) >= missed then
        update public.kl_user_streak
           set freezes = freezes - missed, last_freeze_on = today, last_freeze_days = missed, updated_at = now()
         where user_id = p_user;
        streak := streak + 1;
      else
        streak := 1;
      end if;
    end if;
  end if;

  update public.study_stats
     set xp = xp + v_xp,
         current_streak = streak,
         longest_streak = greatest(longest_streak, streak),
         last_active_date = today
   where user_id = p_user;

  insert into public.user_reminder_state (user_id, last_active_at, step)
  values (p_user, now(), 0)
  on conflict (user_id) do update set last_active_at = now(), step = 0;
end
$function$;

CREATE OR REPLACE FUNCTION public.log_study_time(p_seconds integer, p_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid   uuid := auth.uid();
  s     integer := least(greatest(coalesce(p_seconds, 0), 0), 900);
  today date := (public._clamp_at(p_at) at time zone 'Africa/Algiers')::date;
  total integer;
  goal  integer;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  select coalesce(p.study_goal_minutes, 30) * 60 into goal from public.profiles p where p.id = uid;

  if s > 0 then
    insert into public.study_daily (user_id, day, active_seconds)
    values (uid, today, s)
    on conflict (user_id, day) do update
      set active_seconds = public.study_daily.active_seconds + excluded.active_seconds
    returning active_seconds into total;
    if total >= 300 then perform public._touch_activity(uid, 0, today); end if;   -- 5 active minutes = streak day
  else
    select d.active_seconds into total from public.study_daily d where d.user_id = uid and d.day = today;
  end if;
  total := coalesce(total, 0);
  return jsonb_build_object('today_seconds', total, 'goal_seconds', goal, 'goal_reached', total >= goal);
end $function$;
grant execute on function public.log_study_time(integer, timestamptz) to authenticated;
