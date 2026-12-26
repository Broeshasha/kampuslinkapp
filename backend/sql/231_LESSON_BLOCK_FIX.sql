-- 231_LESSON_BLOCK_FIX.sql  (founder + advisor 25 Dec 2026): a safe way for our script to correct sentences inside live lessons.
--
-- Why: 225 corrects question texts only. The clip factory found mistakes inside lesson blocks; the same ones sit in 2 answer options, 1 card, 2 practice problems.
-- What it does (no DROP, no row deleted, nothing changes when this file runs):
--   content_fix_blocks(payload), service_role only. One module per call, all or nothing:
--     blocks: ONE text (content, description, caption or label) of ONE lesson block, one language.
--     questions: prompt, explanation or ONE answer option (its text only; the order and the right answer never change).
--     cards:  front or back of one card, one language.      items: one text inside a practice problem or an exam paper (V1 table or V2 item).
--   The live text must be EXACTLY the old one we send, else STOP. Every old text is kept in content_v2_log. A second run changes nothing.
--   Phones: V1 = the module's version goes up (by the triggers of the tables; if no trigger did it for a practice problem, this function does it). V2 = rev + 1 once.
-- Safe to run twice. Test: 232_TEST_LESSON_BLOCK_FIX.sql. Rollback: 231_ROLLBACK_LESSON_BLOCK_FIX.sql.
-- Expected result: rights_ok = true | ready = true
begin;
do $chk$ begin
  if to_regprocedure('public.content_fix_texts(jsonb)') is null or to_regclass('public.learn_practice') is null then
    raise exception '231 STOPPED: run 225 first. Nothing changed.'; end if;
end $chk$;

create or replace function public.content_fix_blocks(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare
  v_mod bigint := (p ->> 'module_id')::bigint; v_v2 boolean := coalesce((p ->> 'v2')::boolean, false);
  g record; j jsonb; v_id bigint; v_blocks jsonb; v_body jsonb; v_now text; v_path text[]; i int; n int; n_done int := 0; n_same int := 0; v_items int := 0; v_col text; v_ver int;
begin
  if v_mod is null or not exists (select 1 from public.study_modules where id = v_mod) then raise exception 'module_not_found'; end if;
  select version into v_ver from public.module_content_versions where module_id = v_mod;
  for g in select k.kind, e.value from unnest(array['blocks', 'questions', 'cards', 'items']) with ordinality k(kind, o)
            cross join lateral jsonb_array_elements(coalesce(p -> k.kind, '[]'::jsonb)) with ordinality e(value, o2) order by k.o, e.o2 loop
    j := g.value; v_now := null; v_id := null;
    if coalesce(length(j ->> 'before'), 0) < 1 or coalesce(length(j ->> 'after'), 0) < 1 then raise exception 'bad_text %', j - 'before' - 'after'; end if;
    if g.kind = 'blocks' then
      if j ->> 'field' not in ('content', 'description', 'caption', 'label') or j ->> 'lang' not in ('ar', 'fr', 'en') then raise exception 'bad_field %', j - 'before' - 'after'; end if;
      select li.lesson_id, li.blocks into strict v_id, v_blocks from public.learn_lesson_i18n li join public.learn_lessons l on l.id = li.lesson_id
       where l.module_id = v_mod and l.chapter_ref = j ->> 'chapter' and li.lang = j ->> 'lang' and l.status <> 'archived'
         and (case when v_v2 then l.v2_state is not null else l.v2_state is null and l.status = 'published' end)
         and exists (select 1 from jsonb_array_elements(li.blocks) x where x ->> 'id' = j ->> 'block') for update of li;
      select count(*), min(x.o) - 1 into n, i from jsonb_array_elements(v_blocks) with ordinality x(v, o) where x.v ->> 'id' = j ->> 'block';
      if n <> 1 or jsonb_typeof(v_blocks -> i -> (j ->> 'field')) is distinct from 'string' then raise exception 'not_one_text: %', j - 'before' - 'after'; end if;
      v_now := v_blocks -> i ->> (j ->> 'field');
    elsif g.kind = 'questions' then
      if j ->> 'field' not in ('prompt', 'explanation', 'option') or j ->> 'lang' not in ('ar', 'fr', 'en') then raise exception 'bad_field %', j - 'before' - 'after'; end if;
      select q.id into strict v_id from public.learn_questions q join public.learn_lessons l on l.id = q.lesson_id
       where l.module_id = v_mod and (case when v_v2 then l.v2_state is not null and l.chapter_ref = j ->> 'chapter' and q.ref = j ->> 'ref' else l.v2_state is null and q.id = (j ->> 'id')::bigint end);
      select case j ->> 'field' when 'prompt' then x.prompt when 'explanation' then x.explanation else x.options ->> (j ->> 'i')::int end into strict v_now
        from public.learn_question_i18n x where x.question_id = v_id and x.lang = j ->> 'lang' for update;
      if v_now is null then raise exception 'not_one_text: %', j - 'before' - 'after'; end if;
      if j ->> 'field' = 'option' and exists (select 1 from public.learn_question_i18n x, jsonb_array_elements_text(x.options) with ordinality o(t, k)
         where x.question_id = v_id and x.lang = j ->> 'lang' and o.t = j ->> 'after' and o.k - 1 <> (j ->> 'i')::int) then raise exception 'same_option_twice: %', j - 'before'; end if;
    elsif g.kind = 'cards' then
      if j ->> 'field' not in ('front', 'back') or j ->> 'lang' not in ('ar', 'fr', 'en') then raise exception 'bad_field %', j - 'before' - 'after'; end if;
      select c.id into strict v_id from public.learn_cards c join public.learn_lessons l on l.id = c.lesson_id
       where l.module_id = v_mod and (case when v_v2 then l.v2_state is not null and l.chapter_ref = j ->> 'chapter' and c.ref = j ->> 'ref' else l.v2_state is null and c.id = (j ->> 'id')::bigint end);
      select case j ->> 'field' when 'front' then x.front else x.back end into strict v_now from public.learn_card_i18n x where x.card_id = v_id and x.lang = j ->> 'lang' for update;
    else
      v_path := array(select jsonb_array_elements_text(j -> 'path')); v_col := v_path[1];
      if v_v2 then select x.body into strict v_body from public.content_v2_items x where x.module_id = v_mod and x.kind in ('practice', 'exam') and x.ref = j ->> 'ref' for update;
      else
        if v_col is null or v_col not in ('title', 'statement', 'parts') then raise exception 'bad_field %', j - 'before' - 'after'; end if;
        select x.id, jsonb_build_object('title', x.title, 'statement', x.statement, 'parts', x.parts) into strict v_id, v_body from public.learn_practice x where x.module_id = v_mod and x.ref = j ->> 'ref' for update;
      end if;
      if jsonb_typeof(v_body #> v_path) is distinct from 'string' then raise exception 'not_one_text: %', j - 'before' - 'after'; end if;
      v_now := v_body #>> v_path;
    end if;

    if v_now = j ->> 'after' then n_same := n_same + 1; continue; end if;
    if v_now is distinct from j ->> 'before' then raise exception 'text_changed: % is not the text we expect. Nothing changed.', j - 'before' - 'after'; end if;

    if g.kind = 'blocks' then
      update public.learn_lesson_i18n set blocks = jsonb_set(v_blocks, array[i::text, j ->> 'field'], j -> 'after', false) where lesson_id = v_id and lang = j ->> 'lang';
    elsif g.kind = 'questions' then
      if j ->> 'field' = 'prompt' then update public.learn_question_i18n set prompt = j ->> 'after' where question_id = v_id and lang = j ->> 'lang';
      elsif j ->> 'field' = 'explanation' then update public.learn_question_i18n set explanation = j ->> 'after' where question_id = v_id and lang = j ->> 'lang';
      else update public.learn_question_i18n set options = jsonb_set(options, array[j ->> 'i'], j -> 'after', false) where question_id = v_id and lang = j ->> 'lang'; end if;
    elsif g.kind = 'cards' then
      if j ->> 'field' = 'front' then update public.learn_card_i18n set front = j ->> 'after' where card_id = v_id and lang = j ->> 'lang';
      else update public.learn_card_i18n set back = j ->> 'after' where card_id = v_id and lang = j ->> 'lang'; end if;
    else
      v_body := jsonb_set(v_body, v_path, j -> 'after', false);
      if v_v2 then update public.content_v2_items set body = v_body where module_id = v_mod and kind in ('practice', 'exam') and ref = j ->> 'ref';
      else update public.learn_practice set title = v_body -> 'title', statement = v_body -> 'statement', parts = v_body -> 'parts', updated_at = now() where id = v_id; v_items := v_items + 1; end if;
    end if;
    insert into public.content_v2_log (file, action, detail) values ('231', 'fix_' || g.kind, j || jsonb_build_object('module_id', v_mod, 'v2', v_v2, 'row_id', v_id));
    n_done := n_done + 1;
  end loop;
  if v_v2 and n_done > 0 then update public.content_v2_releases set rev = rev + 1, updated_at = now() where module_id = v_mod; end if;
  -- practice: production has its own trigger (trg_bump_sets_version); only if nothing raised the version, do it here
  if v_items > 0 then update public.module_content_versions set version = version + 1, updated_at = now() where module_id = v_mod and version is not distinct from v_ver; end if;
  return jsonb_build_object('module_id', v_mod, 'v2', v_v2, 'fixed', n_done, 'already', n_same);
end $f$;
revoke all on function public.content_fix_blocks(jsonb) from public, anon, authenticated;
grant execute on function public.content_fix_blocks(jsonb) to service_role;
commit;
select x.rights_ok, x.rights_ok as ready from (select has_function_privilege('service_role', 'public.content_fix_blocks(jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.content_fix_blocks(jsonb)', 'execute') and not has_function_privilege('anon', 'public.content_fix_blocks(jsonb)', 'execute') as rights_ok) x;
