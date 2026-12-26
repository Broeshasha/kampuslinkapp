-- 219_OPTION_ORDER.sql  (founder 25 Dec 2026: the right answer must not always be the first one)
--
-- Why: in many modules the right answer is the first option far too often. We re-order the options of existing questions.
-- The danger: a phone sends the NUMBER of the option it showed. A phone that still has the old file (offline, or not synced)
-- would send an old number, and a right answer would be graded wrong. This file makes the change safe.
-- What it does (no DROP, nothing deleted, NO question is changed by this file):
--   1) New closed table learn_option_orders: for each re-ordered question its old right number, when, and until when both count.
--   2) content_reorder_options(payload): our script's only way to re-order (service_role). One module per call, all or nothing.
--      For every question it checks that the options in the database are exactly the ones we expect (fingerprint before), moves
--      the options of EVERY language and their pictures together, moves the right number with them, and checks the result
--      (fingerprint after). Texts are never written, only moved. A second run changes nothing. Works for V1 and V2 rows and sets.
--   3) submit_answer(): ONE addition. A re-ordered question accepts the old number for answers given before the change, and
--      both numbers for 14 days after it. All other questions: exactly as today.
-- Effect of the 14 days: a student with the new file who taps the option that has the old number gets "right" on the server
-- although the phone shows "wrong". The phone always shows the true result. We prefer this to punishing a right answer.
-- STOPS (changes nothing) if submit_answer is not the text of file 141. Safe to run twice.
-- Test: 220_TEST_OPTION_ORDER.sql. Rollback: 219_ROLLBACK_OPTION_ORDER.sql.
-- Expected result: table_closed = true | rights_ok = true | grading_updated = true | ready = true
begin;
set local lock_timeout = '5s';
do $chk$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'submit_answer';
  if h is distinct from 'f450754724a2743bb502a0c0972576ea' and h is distinct from '6b8bbec6a47836b3babce675887b821f' then
    raise exception '219 STOPPED: submit_answer is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h; end if;
  if to_regclass('public.content_v2_items') is null then raise exception '219 STOPPED: run 139 and 141 first. Nothing changed.'; end if;
end $chk$;

create table if not exists public.learn_option_orders (
  question_id bigint primary key references public.learn_questions(id) on delete cascade,
  old_index   integer not null,
  new_index   integer not null,
  changed_at  timestamptz not null default now(),
  grace_until timestamptz not null default now() + interval '14 days'
);
alter table public.learn_option_orders enable row level security;      -- no policy: functions only
revoke all on public.learn_option_orders from public, anon, authenticated;
grant all on public.learn_option_orders to service_role;

-- options of one question as one fingerprint; options are texts, or {"ar": ..., "en": ...} in card sets (p_lang then picks one)
create or replace function public._opt_md5(p jsonb, p_lang text default null)
returns text language sql immutable set search_path = public as $f$
  select md5(string_agg(case when jsonb_typeof(e.v) = 'object' then coalesce(e.v ->> p_lang, '') else e.v #>> '{}' end, chr(31) order by e.i))
    from jsonb_array_elements(p) with ordinality e(v, i) $f$;
create or replace function public._opt_move(p jsonb, p_perm integer[])
returns jsonb language sql immutable set search_path = public as $f$
  select jsonb_agg(p -> x.o order by x.i) from unnest(p_perm) with ordinality x(o, i) $f$;

-- payload: {"module_id": 3004, "v2": false, "questions": [Q...], "sets": [{"ref": "chapter_01/set_01", "slides": [Q + "i": slide number from 0]}]}
-- Q = {"id": 123} or {"chapter": "chapter_01", "ref": "q_001"} + {"lang": "ar", "perm": [2,0,1] (old numbers in the new order),
--      "before": md5, "after": md5, "old": right number now, "new": right number after}
create or replace function public.content_reorder_options(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare
  v_mod bigint := (p ->> 'module_id')::bigint; v_v2 boolean := coalesce((p ->> 'v2')::boolean, false);
  j jsonb; s jsonb; x jsonb; sl jsonb; v_slides jsonb; v_id bigint; v_n int; v_perm int[]; v_opts jsonb; v_ci int; v_figs jsonb; v_h text;
  v_set bigint; v_changed boolean; n_done int := 0; n_same int := 0; n_slides int := 0; n_bad int;
begin
  if v_mod is null or not exists (select 1 from public.study_modules where id = v_mod) then raise exception 'module_not_found'; end if;
  for j in select e.value from jsonb_array_elements(coalesce(p -> 'questions', '[]'::jsonb)) e loop
    select array(select t.v::int from jsonb_array_elements_text(j -> 'perm') with ordinality t(v, i) order by t.i) into v_perm;
    v_n := cardinality(v_perm);
    if v_n < 2 or array(select t from unnest(v_perm) t order by t) is distinct from array(select generate_series(0, v_n - 1))
       or v_perm[(j ->> 'new')::int + 1] is distinct from (j ->> 'old')::int then raise exception 'bad_perm %', j; end if;
    v_id := null;
    if v_v2 then
      select q.id into strict v_id from public.learn_questions q join public.learn_lessons l on l.id = q.lesson_id
       where l.module_id = v_mod and l.v2_state is not null and l.chapter_ref = j ->> 'chapter' and q.ref = j ->> 'ref';
    else
      select q.id into strict v_id from public.learn_questions q join public.learn_lessons l on l.id = q.lesson_id
       where l.module_id = v_mod and l.v2_state is null and q.id = (j ->> 'id')::bigint;
    end if;
    select q.correct_index, q.option_figures into v_ci, v_figs from public.learn_questions q where q.id = v_id for update;
    select i.options into v_opts from public.learn_question_i18n i where i.question_id = v_id and i.lang = j ->> 'lang';
    v_h := public._opt_md5(v_opts);
    if v_h = j ->> 'after' and v_ci = (j ->> 'new')::int then n_same := n_same + 1; continue; end if;
    if v_h is distinct from j ->> 'before' or v_ci is distinct from (j ->> 'old')::int then
      raise exception 'options_changed: question % is not the version we expect. Nothing changed.', v_id; end if;
    select count(*) into n_bad from public.learn_question_i18n i where i.question_id = v_id and jsonb_array_length(i.options) <> v_n;
    if n_bad > 0 then raise exception 'option_count: question %', v_id; end if;
    if jsonb_typeof(v_figs) = 'array' and jsonb_array_length(v_figs) <> v_n or coalesce(jsonb_typeof(v_figs), 'null') not in ('array', 'null') then
      raise exception 'option_figures: question %', v_id; end if;
    update public.learn_question_i18n i set options = public._opt_move(i.options, v_perm) where i.question_id = v_id;
    update public.learn_questions q set correct_index = (j ->> 'new')::int,
           option_figures = case when jsonb_typeof(q.option_figures) = 'array' then public._opt_move(q.option_figures, v_perm) else q.option_figures end
     where q.id = v_id;
    if public._opt_md5((select i.options from public.learn_question_i18n i where i.question_id = v_id and i.lang = j ->> 'lang')) is distinct from j ->> 'after' then
      raise exception 'after_check: question %. Nothing changed.', v_id; end if;
    insert into public.learn_option_orders as o (question_id, old_index, new_index) values (v_id, (j ->> 'old')::int, (j ->> 'new')::int)
    on conflict (question_id) do update set old_index = excluded.old_index, new_index = excluded.new_index, changed_at = now(), grace_until = now() + interval '14 days';
    n_done := n_done + 1;
  end loop;

  for s in select e.value from jsonb_array_elements(coalesce(p -> 'sets', '[]'::jsonb)) e loop
    if v_v2 then select i.body -> 'slides' into strict v_slides from public.content_v2_items i where i.module_id = v_mod and i.kind = 'set' and i.ref = s ->> 'ref' for update;
    else select c.id, c.slides into strict v_set, v_slides from public.learn_card_sets c where c.module_id = v_mod and c.ref = s ->> 'ref' for update; end if;
    v_changed := false;
    for x in select e.value from jsonb_array_elements(s -> 'slides') e loop
      sl := v_slides -> (x ->> 'i')::int;
      select array(select t.v::int from jsonb_array_elements_text(x -> 'perm') with ordinality t(v, i) order by t.i) into v_perm;
      v_n := cardinality(v_perm);
      if array(select t from unnest(v_perm) t order by t) is distinct from array(select generate_series(0, v_n - 1))
         or v_perm[(x ->> 'new')::int + 1] is distinct from (x ->> 'old')::int then raise exception 'bad_perm set % %', s ->> 'ref', x; end if;
      v_h := public._opt_md5(sl -> 'options', x ->> 'lang');
      if v_h = x ->> 'after' and (sl ->> 'correct_index')::int = (x ->> 'new')::int then n_same := n_same + 1; continue; end if;
      if v_h is distinct from x ->> 'before' or (sl ->> 'correct_index')::int is distinct from (x ->> 'old')::int
         or jsonb_array_length(sl -> 'options') <> v_n then raise exception 'options_changed: set % slide %. Nothing changed.', s ->> 'ref', x ->> 'i'; end if;
      sl := sl || jsonb_build_object('options', public._opt_move(sl -> 'options', v_perm), 'correct_index', (x ->> 'new')::int);
      if jsonb_typeof(sl -> 'option_figures') = 'array' then sl := sl || jsonb_build_object('option_figures', public._opt_move(sl -> 'option_figures', v_perm)); end if;
      if public._opt_md5(sl -> 'options', x ->> 'lang') is distinct from x ->> 'after' then raise exception 'after_check: set % slide %', s ->> 'ref', x ->> 'i'; end if;
      v_slides := jsonb_set(v_slides, array[x ->> 'i'], sl); v_changed := true; n_slides := n_slides + 1;
    end loop;
    if v_changed and v_v2 then update public.content_v2_items i set body = jsonb_set(i.body, '{slides}', v_slides) where i.module_id = v_mod and i.kind = 'set' and i.ref = s ->> 'ref';
    elsif v_changed then update public.learn_card_sets c set slides = v_slides where c.id = v_set; end if;
  end loop;

  if n_done + n_slides > 0 then
    if v_v2 then update public.content_v2_releases set rev = rev + 1, updated_at = now() where module_id = v_mod; end if;
    insert into public.content_v2_log (file, action, detail) values ('219', 'reorder_options',
      jsonb_build_object('module_id', v_mod, 'v2', v_v2, 'questions', n_done, 'slides', n_slides));
  end if;
  return jsonb_build_object('module_id', v_mod, 'v2', v_v2, 'questions', n_done, 'slides', n_slides, 'already', n_same);
end $f$;
revoke all on function public.content_reorder_options(jsonb), public._opt_md5(jsonb, text), public._opt_move(jsonb, integer[]) from public, anon, authenticated;
grant execute on function public.content_reorder_options(jsonb), public._opt_md5(jsonb, text), public._opt_move(jsonb, integer[]) to service_role;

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
  v_old   integer;   -- 219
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
  -- 219: the options of this question were re-ordered. An answer given before the change is graded with the old number;
  -- during the following days a phone may still hold the old file, so both numbers count.
  select o.old_index into v_old from public.learn_option_orders o
   where o.question_id = q.id and now() < o.changed_at + interval '21 days'
     and (v_at < o.changed_at or v_at < o.grace_until);
  if found then
    ok := (p_choice = v_old) or (ok and v_at >= (select o.changed_at from public.learn_option_orders o where o.question_id = q.id));
  end if;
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

commit;

select x.*, (x.table_closed and x.rights_ok and x.grading_updated) as ready from (select
  (not has_table_privilege('authenticated', 'public.learn_option_orders', 'select') and not has_table_privilege('anon', 'public.learn_option_orders', 'select')) as table_closed,
  (not has_function_privilege('authenticated', 'public.content_reorder_options(jsonb)', 'execute') and has_function_privilege('service_role', 'public.content_reorder_options(jsonb)', 'execute')
   and has_function_privilege('authenticated', 'public.submit_answer(bigint, integer, timestamptz)', 'execute')) as rights_ok,
  (select md5(replace(prosrc, chr(13), '')) = '6b8bbec6a47836b3babce675887b821f' from pg_proc where proname = 'submit_answer' and pronamespace = 'public'::regnamespace) as grading_updated) x;
