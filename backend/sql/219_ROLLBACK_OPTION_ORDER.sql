-- 219_ROLLBACK_OPTION_ORDER.sql  (only if the advisor says so). Puts back the submit_answer() text of file 141 and closes the
-- re-order function. Questions already re-ordered STAY re-ordered (they are correct); the table stays. REFUSES during the 14 days
-- after a re-order, because phones with an old file would then be graded wrong.
-- Expected result: grading_of_141 = true | script_can_reorder = false
begin;
do $chk$ declare h text; begin
  if exists (select 1 from public.learn_option_orders where grace_until > now()) then
    raise exception '219 ROLLBACK STOPPED: questions were re-ordered less than 14 days ago. Nothing changed.'; end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'submit_answer';
  if h is distinct from 'f450754724a2743bb502a0c0972576ea' and h is distinct from '6b8bbec6a47836b3babce675887b821f' then
    raise exception '219 ROLLBACK STOPPED: submit_answer is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h; end if;
end $chk$;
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
  select * into les from public.learn_lessons where id = q.lesson_id and (status = 'published' or v2_state = 'v2');   -- 141: V2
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

  if not v_tried then   -- 77: distinct questions answered that day (streak rule: 5 answers)
    insert into public.study_daily (user_id, day, answers) values (uid, v_day, 1)
    on conflict (user_id, day) do update set answers = public.study_daily.answers + 1;
  end if;

  perform public._touch_activity(uid, case when ok and not v_right then 3
                                           when not ok and not v_tried then 1
                                           else 0 end, v_day);
  return jsonb_build_object('correct', ok, 'correct_index', q.correct_index);
end $function$;

do $r$ begin
  if to_regprocedure('public.content_reorder_options(jsonb)') is not null then revoke execute on function public.content_reorder_options(jsonb) from service_role; end if;
end $r$;
commit;
select (select md5(replace(prosrc, chr(13), '')) = 'f450754724a2743bb502a0c0972576ea' from pg_proc where proname = 'submit_answer' and pronamespace = 'public'::regnamespace) as grading_of_141,
       has_function_privilege('service_role', 'public.content_reorder_options(jsonb)', 'execute') as script_can_reorder;
