-- 226_TEST_CONTENT_TEXT_FIX.sql - run AFTER 225. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- Expected last line: "TEXT FIX TEST: ALL 6 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; m bigint; q bigint; t text; r jsonb; L bigint; b0 jsonb; rv int; c text; rf text; m2 bigint; bad boolean;
begin
  if to_regprocedure('public.content_fix_texts(jsonb)') is null then raise exception 'TEXT FIX TEST T1 FAILED: 225 has not run'; end if;
  select l.module_id, qq.id, i.explanation into m, q, t from public.learn_questions qq join public.learn_lessons l on l.id = qq.lesson_id
    join public.learn_question_i18n i on i.question_id = qq.id and i.lang = 'ar' where l.v2_state is null and l.status = 'published' and length(i.explanation) > 5 and l.module_id between 3001 and 3014 order by qq.id limit 1;
  r := public.content_fix_texts(jsonb_build_object('module_id', m, 'texts', jsonb_build_array(jsonb_build_object('id', q, 'lang', 'ar', 'field', 'explanation', 'before', t, 'after', t || ' (test)'))));
  if (r ->> 'texts')::int <> 1 or (select explanation from public.learn_question_i18n where question_id = q and lang = 'ar') <> t || ' (test)' then raise exception 'TEXT FIX TEST T1 FAILED: %', r; end if;
  v_ok := v_ok + 1;
  r := public.content_fix_texts(jsonb_build_object('module_id', m, 'texts', jsonb_build_array(jsonb_build_object('id', q, 'lang', 'ar', 'field', 'explanation', 'before', t, 'after', t || ' (test)'))));
  if (r ->> 'already')::int <> 1 or (r ->> 'texts')::int <> 0 then raise exception 'TEXT FIX TEST T2 FAILED: second run %', r; end if;
  v_ok := v_ok + 1;
  bad := false;
  begin perform public.content_fix_texts(jsonb_build_object('module_id', m, 'texts', jsonb_build_array(jsonb_build_object('id', q, 'lang', 'ar', 'field', 'explanation', 'before', 'something else', 'after', 'x'))));
  exception when others then bad := sqlerrm like 'text_changed%'; end;
  if not bad then raise exception 'TEXT FIX TEST T3 FAILED: a different text was overwritten'; end if;
  v_ok := v_ok + 1;
  -- V2: the revision goes up once, so phones fetch the chapter again
  select l.module_id, l.chapter_ref, qq.ref, i.prompt, rr.rev into m2, c, rf, t, rv from public.learn_questions qq join public.learn_lessons l on l.id = qq.lesson_id
    join public.learn_question_i18n i on i.question_id = qq.id and i.lang = 'ar' join public.content_v2_releases rr on rr.module_id = l.module_id where l.v2_state is not null order by qq.id limit 1;
  if m2 is not null then
    r := public.content_fix_texts(jsonb_build_object('module_id', m2, 'v2', true, 'texts', jsonb_build_array(jsonb_build_object('chapter', c, 'ref', rf, 'lang', 'ar', 'field', 'prompt', 'before', t, 'after', t || '.'))));
    if (r ->> 'texts')::int <> 1 or (select rev from public.content_v2_releases where module_id = m2) <> rv + 1 then raise exception 'TEXT FIX TEST T4 FAILED: %', r; end if;
  end if;
  v_ok := v_ok + 1;
  -- a note can go out and is kept in the log; a definition can never go out
  select l.id, l.module_id into L, m from public.learn_lessons l join public.learn_lesson_i18n li on li.lesson_id = l.id and li.lang = 'ar'
   where l.v2_state is null and l.status = 'published' and jsonb_array_length(li.blocks) >= 2 and l.module_id between 3001 and 3014 order by l.id limit 1;
  select blocks into b0 from public.learn_lesson_i18n where lesson_id = L and lang = 'ar';
  update public.learn_lesson_i18n set blocks = b0 || '[{"id":"test_note_x","type":"note"},{"id":"test_def_x","type":"definition"}]'::jsonb where lesson_id = L and lang = 'ar';
  r := public.content_fix_texts(jsonb_build_object('module_id', m, 'blocks', '[{"block":"test_note_x"}]'::jsonb));
  if (r ->> 'notes_out')::int <> 1 or (select blocks from public.learn_lesson_i18n where lesson_id = L and lang = 'ar') <> b0 || '[{"id":"test_def_x","type":"definition"}]'::jsonb
     or not exists (select 1 from public.content_v2_log where file = '225' and detail -> 'block' ->> 'id' = 'test_note_x') then raise exception 'TEXT FIX TEST T5 FAILED: %', r; end if;
  v_ok := v_ok + 1;
  bad := false;
  begin perform public.content_fix_texts(jsonb_build_object('module_id', m, 'blocks', '[{"block":"test_def_x"}]'::jsonb)); exception when others then bad := sqlerrm like 'not_a_single_note%'; end;
  if not bad then raise exception 'TEXT FIX TEST T6 FAILED: a definition was taken out'; end if;
  v_ok := v_ok + 1;
  raise exception 'TEXT FIX TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
