-- 77_ROLLBACK_STREAK_CORE.sql
-- Switches the new streak rule OFF and puts _touch_activity, submit_answer and complete_lesson back to the live
-- text of 1 Dec 2026. The new tables, columns and their rows stay (no DROP, no delete); the new functions stay
-- but nobody can call them. Safe to run twice.
begin;
update public.app_config set value = '"any"'::jsonb, updated_at = now() where key = 'streak_rule';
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

CREATE OR REPLACE FUNCTION public.submit_answer(p_question bigint, p_choice integer, p_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid uuid := auth.uid();
  q   public.learn_questions;
  les public.learn_lessons;
  ok  boolean;
  v_at    timestamptz := public._clamp_at(p_at);
  v_day   date := (v_at at time zone 'Africa/Algiers')::date;
  v_since timestamptz := (v_day::timestamp at time zone 'Africa/Algiers');
  v_tried boolean;
  v_right boolean;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  select * into q from public.learn_questions where id = p_question;
  if q.id is null then raise exception 'question_not_found'; end if;
  select * into les from public.learn_lessons where id = q.lesson_id and status = 'published';
  if les.id is null or not public.user_in_module(les.module_id) then
    raise exception 'not_available';
  end if;

  select count(*) > 0, coalesce(bool_or(a.is_correct), false) into v_tried, v_right
    from public.learn_quiz_attempts a
   where a.user_id = uid and a.question_id = q.id and a.created_at >= v_since
     and a.created_at < v_since + interval '1 day';

  ok := (p_choice = q.correct_index);
  insert into public.learn_quiz_attempts (user_id, lesson_id, question_id, chosen_index, is_correct, created_at)
  values (uid, les.id, q.id, p_choice, ok, v_at);

  if not ok then
    -- founder decision B10/3: only cards without progress go to box 1; existing boxes are kept.
    insert into public.learn_card_progress (user_id, card_id, box, due_at)
    select uid, c.id, 1, v_at from public.learn_cards c where c.lesson_id = les.id
    on conflict (user_id, card_id) do nothing;
  end if;

  perform public._touch_activity(uid, case when ok and not v_right then 3
                                           when not ok and not v_tried then 1
                                           else 0 end, v_day);
  return jsonb_build_object('correct', ok, 'correct_index', q.correct_index);
end $function$;

CREATE OR REPLACE FUNCTION public.complete_lesson(p_lesson bigint, p_score integer DEFAULT NULL::integer, p_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid  uuid := auth.uid();
  les  public.learn_lessons;
  first_time boolean;
  nxt  bigint;
  v_at timestamptz := public._clamp_at(p_at);
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  select * into les from public.learn_lessons where id = p_lesson and status = 'published';
  if les.id is null or not public.user_in_module(les.module_id) then
    raise exception 'not_available';
  end if;

  first_time := not exists (select 1 from public.learn_lesson_progress
                             where user_id = uid and lesson_id = p_lesson);
  insert into public.learn_lesson_progress (user_id, lesson_id, score, completed_at)
  values (uid, p_lesson, p_score, v_at)
  on conflict (user_id, lesson_id) do update
    set score = greatest(coalesce(public.learn_lesson_progress.score, 0), coalesce(excluded.score, 0));

  perform public._touch_activity(uid, case when first_time then 10 else 1 end, (v_at at time zone 'Africa/Algiers')::date);

  select l.id into nxt from public.learn_lessons l
   where l.module_id = les.module_id and l.status = 'published'
     and (l.position, l.id) > (les.position, les.id)
   order by l.position, l.id limit 1;
  return jsonb_build_object('first_time', first_time, 'next_lesson_id', nxt);
end $function$;

do $r$
declare f text;
begin
  foreach f in array array['public._touch_streak_v2(uuid, integer, date)', 'public.streak_close_day(date)',
                           'public.get_streak()', 'public.celebrate_milestone(integer)'] loop
    if to_regprocedure(f) is not null then
      execute 'revoke all on function ' || f || ' from public, anon, authenticated, service_role';
    end if;
  end loop;
end $r$;
commit;

select bool_and(case p.proname
         when '_touch_activity' then md5(p.prosrc) = 'c6e7a7232aa1118e5892a7a0cab4afa8'
         when 'submit_answer'   then md5(p.prosrc) = '685156ff1e79813f352616292188929f'
         when 'complete_lesson' then md5(p.prosrc) = 'b4e35f48177d8a3e6237f4489d8a4921' end) as three_functions_back_to_1_dec,
       count(*) as functions_3
  from pg_proc p
 where p.pronamespace = 'public'::regnamespace and p.proname in ('_touch_activity', 'submit_answer', 'complete_lesson');
