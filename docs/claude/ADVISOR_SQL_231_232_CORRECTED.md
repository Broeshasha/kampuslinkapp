# SQL 231 + 232 CORRECTED (25 Dec 2026, 21:00) - for the advisor

**Why check 6 failed on production:** the guess was right. `learn_practice` has a trigger there (`trg_bump_sets_version`, also on slides and exam papers),
which our repo files do not contain. The version went up by 2, the test wanted exactly 1. The text itself was corrected properly.
**Fix (function):** it remembers the version at the start and raises it itself only when no trigger did. One practice fix = +1.
**Tested locally:** the old 231 with such a trigger fails exactly like production; the new one passes 8 of 8 with AND without the trigger; twice, rollback twice, again.
Order: 231 again (it replaces the function), then 232.

## RUN 231
```sql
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
```

## TEST 232 (must end: BLOCK FIX TEST: ALL 8 PASSED)
```sql
-- 232_TEST_LESSON_BLOCK_FIX.sql - run AFTER 231. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- Expected last line: "BLOCK FIX TEST: ALL 8 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; m bigint; c text; r jsonb; L bigint; b0 jsonb; v0 int; rv int; t text; cid bigint; rf text; bad boolean; pj jsonb;
begin
  if to_regprocedure('public.content_fix_blocks(jsonb)') is null then raise exception 'BLOCK FIX TEST T1 FAILED: 231 has not run'; end if;
  -- V1 lesson: one sentence changes, nothing else in the lesson, and the version of the module goes up
  select l.id, l.module_id, l.chapter_ref into L, m, c from public.learn_lessons l join public.learn_lesson_i18n li on li.lesson_id = l.id and li.lang = 'ar'
   where l.v2_state is null and l.status = 'published' and jsonb_array_length(li.blocks) >= 2 and l.module_id between 3001 and 3014 order by l.id limit 1;
  update public.learn_lesson_i18n set blocks = blocks || '[{"id":"test_x","type":"note","content":"old text","keep":[1,2]},{"id":"test_y","type":"figure"}]'::jsonb where lesson_id = L and lang = 'ar';
  select blocks into b0 from public.learn_lesson_i18n where lesson_id = L and lang = 'ar';
  select version into v0 from public.module_content_versions where module_id = m;
  pj := jsonb_build_object('module_id', m, 'blocks', jsonb_build_array(jsonb_build_object('chapter', c, 'block', 'test_x', 'lang', 'ar', 'field', 'content', 'before', 'old text', 'after', 'new text')));
  r := public.content_fix_blocks(pj);
  if (r ->> 'fixed')::int <> 1 or (select blocks from public.learn_lesson_i18n where lesson_id = L and lang = 'ar') is distinct from replace(b0::text, '"old text"', '"new text"')::jsonb then raise exception 'BLOCK FIX TEST T1 FAILED: %', r; end if;
  if (select version from public.module_content_versions where module_id = m) <= v0 then raise exception 'BLOCK FIX TEST T1 FAILED: phones are not told'; end if;
  if not exists (select 1 from public.content_v2_log where file = '231' and detail ->> 'before' = 'old text' and detail ->> 'block' = 'test_x') then raise exception 'BLOCK FIX TEST T1 FAILED: old text not kept'; end if;
  v_ok := v_ok + 1;
  r := public.content_fix_blocks(pj);
  if (r ->> 'already')::int <> 1 or (r ->> 'fixed')::int <> 0 then raise exception 'BLOCK FIX TEST T2 FAILED: second run %', r; end if;
  v_ok := v_ok + 1;
  bad := false;
  begin perform public.content_fix_blocks(jsonb_set(jsonb_set(pj, '{blocks,0,before}', '"something else"'), '{blocks,0,after}', '"x"')); exception when others then bad := sqlerrm like 'text_changed%'; end;
  if not bad then raise exception 'BLOCK FIX TEST T3 FAILED: a different text was overwritten'; end if;
  bad := false;
  begin perform public.content_fix_blocks(jsonb_set(pj, '{blocks,0,block}', '"test_y"')); exception when others then bad := sqlerrm like 'not_one_text%'; end;
  if not bad then raise exception 'BLOCK FIX TEST T3 FAILED: wrote into a block without a text'; end if;
  bad := false;
  begin perform public.content_fix_blocks(jsonb_set(pj, '{blocks,0,field}', '"type"')); exception when others then bad := sqlerrm like 'bad_field%'; end;
  if not bad then raise exception 'BLOCK FIX TEST T3 FAILED: a type can be changed'; end if;
  v_ok := v_ok + 1;
  -- one answer option: only this option changes, the right answer stays the same, and two options can never become equal
  select x.question_id, l.module_id, x.options into cid, m, b0 from public.learn_question_i18n x join public.learn_questions k on k.id = x.question_id join public.learn_lessons l on l.id = k.lesson_id
   where x.lang = 'ar' and l.v2_state is null and l.status = 'published' and jsonb_array_length(x.options) >= 3 order by x.question_id limit 1;
  select correct_index into rv from public.learn_questions where id = cid;
  pj := jsonb_build_object('module_id', m, 'questions', jsonb_build_array(jsonb_build_object('id', cid, 'lang', 'ar', 'field', 'option', 'i', 1, 'before', b0 ->> 1, 'after', 'test option')));
  r := public.content_fix_blocks(pj);
  if (r ->> 'fixed')::int <> 1 or (select options from public.learn_question_i18n where question_id = cid and lang = 'ar') is distinct from jsonb_set(b0, '{1}', '"test option"')
     or (select correct_index from public.learn_questions where id = cid) is distinct from rv then raise exception 'BLOCK FIX TEST T4 FAILED: %', r; end if;
  bad := false;
  begin perform public.content_fix_blocks(jsonb_set(jsonb_set(pj, '{questions,0,before}', '"test option"'), '{questions,0,after}', b0 -> 0)); exception when others then bad := sqlerrm like 'same_option_twice%'; end;
  if not bad then raise exception 'BLOCK FIX TEST T4 FAILED: two equal options'; end if;
  v_ok := v_ok + 1;
  -- a card
  select x.card_id, l.module_id, x.front into cid, m, t from public.learn_card_i18n x join public.learn_cards k on k.id = x.card_id join public.learn_lessons l on l.id = k.lesson_id
   where x.lang = 'ar' and l.v2_state is null and length(x.front) > 0 order by x.card_id limit 1;
  if cid is not null then
    r := public.content_fix_blocks(jsonb_build_object('module_id', m, 'cards', jsonb_build_array(jsonb_build_object('id', cid, 'lang', 'ar', 'field', 'front', 'before', t, 'after', t || '.'))));
    if (select front from public.learn_card_i18n where card_id = cid and lang = 'ar') <> t || '.' then raise exception 'BLOCK FIX TEST T5 FAILED: %', r; end if;
  end if;
  v_ok := v_ok + 1;
  -- a V1 practice problem: the version goes up too
  select x.module_id, x.ref, x.statement ->> 'ar' into m, rf, t from public.learn_practice x join public.module_content_versions v on v.module_id = x.module_id where length(x.statement ->> 'ar') > 0 and x.status = 'published' order by x.id limit 1;
  if m is not null then
    select version into v0 from public.module_content_versions where module_id = m;
    r := public.content_fix_blocks(jsonb_build_object('module_id', m, 'items', jsonb_build_array(jsonb_build_object('ref', rf, 'path', '["statement","ar"]'::jsonb, 'before', t, 'after', t || '.'))));
    if (select statement ->> 'ar' from public.learn_practice where module_id = m and ref = rf) <> t || '.' or (select version from public.module_content_versions where module_id = m) is distinct from v0 + 1 then raise exception 'BLOCK FIX TEST T6 FAILED: %', r; end if;
  end if;
  v_ok := v_ok + 1;
  -- V2: a lesson and a practice problem in one call, the revision goes up once
  select l.module_id, l.chapter_ref, l.id, rr.rev into m, c, L, rv from public.learn_lessons l join public.content_v2_releases rr on rr.module_id = l.module_id
    join public.learn_lesson_i18n li on li.lesson_id = l.id and li.lang = 'ar' where l.v2_state = 'v2' and exists (select 1 from public.content_v2_items i where i.module_id = l.module_id and i.kind = 'practice') order by l.id limit 1;
  if m is null then raise exception 'BLOCK FIX TEST T7 FAILED: no V2 lesson'; end if;
  update public.learn_lesson_i18n set blocks = blocks || '[{"id":"test_z","type":"note","content":"old text"}]'::jsonb where lesson_id = L and lang = 'ar';
  select ref into rf from public.content_v2_items where module_id = m and kind = 'practice' order by ref limit 1;
  update public.content_v2_items set body = body || '{"test_k":{"ar":"old text"}}'::jsonb where module_id = m and kind = 'practice' and ref = rf;
  r := public.content_fix_blocks(jsonb_build_object('module_id', m, 'v2', true,
    'blocks', jsonb_build_array(jsonb_build_object('chapter', c, 'block', 'test_z', 'lang', 'ar', 'field', 'content', 'before', 'old text', 'after', 'new text')),
    'items', jsonb_build_array(jsonb_build_object('ref', rf, 'path', '["test_k","ar"]'::jsonb, 'before', 'old text', 'after', 'new text'))));
  if (r ->> 'fixed')::int <> 2 or (select rev from public.content_v2_releases where module_id = m) <> rv + 1 or (select body #>> '{test_k,ar}' from public.content_v2_items where module_id = m and kind = 'practice' and ref = rf) <> 'new text' then raise exception 'BLOCK FIX TEST T7 FAILED: %', r; end if;
  v_ok := v_ok + 1;
  bad := false;
  begin set local role authenticated; perform public.content_fix_blocks('{}'::jsonb); exception when insufficient_privilege then bad := true; end;
  reset role;
  if not bad then raise exception 'BLOCK FIX TEST T8 FAILED: a student can use it'; end if;
  v_ok := v_ok + 1;
  raise exception 'BLOCK FIX TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

## ROLLBACK 231 (only if the advisor says so)
```sql
-- 231_ROLLBACK_LESSON_BLOCK_FIX.sql  (only if the advisor says so). Closes the function. Corrected texts stay; every old text is in content_v2_log.
-- Expected result: script_can_fix = false
begin;
do $r$ begin
  if to_regprocedure('public.content_fix_blocks(jsonb)') is not null then revoke execute on function public.content_fix_blocks(jsonb) from service_role; end if;
end $r$;
commit;
select coalesce(has_function_privilege('service_role', to_regprocedure('public.content_fix_blocks(jsonb)')::oid, 'execute'), false) as script_can_fix;
```

