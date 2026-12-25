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
