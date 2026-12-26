-- 225_CONTENT_TEXT_FIX.sql  (founder + advisor 25 Dec 2026, reshuffle): a safe way for our script to correct a few live texts.
--
-- Why: about 60 live questions have an explanation or a question text that names an answer by its place ("the second one"). They were
-- reworded, but no function can change a live text, so these questions still have their old order.
-- What it does (no DROP, no row deleted, nothing changes when this file runs):
--   content_fix_texts(payload), service_role only. One module per call, all or nothing:
--     texts:  question / set slide, one language, prompt or explanation. The live text must be EXACTLY the old one we send, else STOP.
--     blocks: takes ONE lesson block out of a lesson. Only type "note", only if the id is found exactly once per language. The block is kept
--             in content_v2_log, so it can be put back. (Used once: the grammar note sec_5_8_003 of M maths, as in SE maths.)
--   Every old text is kept in content_v2_log. A second run changes nothing.
-- Safe to run twice. Test: 226_TEST_CONTENT_TEXT_FIX.sql. Rollback: 225_ROLLBACK_CONTENT_TEXT_FIX.sql.
-- Expected result: rights_ok = true | ready = true
begin;
do $chk$ begin
  if to_regclass('public.content_v2_log') is null or to_regclass('public.learn_option_orders') is null then
    raise exception '225 STOPPED: run 139 and 219 first. Nothing changed.'; end if;
end $chk$;

create or replace function public.content_fix_texts(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare
  v_mod bigint := (p ->> 'module_id')::bigint; v_v2 boolean := coalesce((p ->> 'v2')::boolean, false);
  j jsonb; v_id bigint; v_now text; v_slides jsonb; v_set bigint; v_path text[]; b jsonb; n int; n_done int := 0; n_same int := 0; n_blocks int := 0; r record;
begin
  if v_mod is null or not exists (select 1 from public.study_modules where id = v_mod) then raise exception 'module_not_found'; end if;
  for j in select e.value from jsonb_array_elements(coalesce(p -> 'texts', '[]'::jsonb)) e loop
    if j ->> 'field' not in ('prompt', 'explanation') or j ->> 'lang' not in ('ar', 'fr', 'en') or coalesce(length(j ->> 'after'), 0) < 1 then raise exception 'bad_text %', j; end if;
    if j ? 'set' then
      if v_v2 then select i.body -> 'slides' into strict v_slides from public.content_v2_items i where i.module_id = v_mod and i.kind = 'set' and i.ref = j ->> 'set' for update;
      else select c.id, c.slides into strict v_set, v_slides from public.learn_card_sets c where c.module_id = v_mod and c.ref = j ->> 'set' for update; end if;
      v_path := array[j ->> 'i', j ->> 'field', j ->> 'lang'];
      v_now := v_slides #>> v_path;
    else
      if v_v2 then select q.id into strict v_id from public.learn_questions q join public.learn_lessons l on l.id = q.lesson_id
         where l.module_id = v_mod and l.v2_state is not null and l.chapter_ref = j ->> 'chapter' and q.ref = j ->> 'ref';
      else select q.id into strict v_id from public.learn_questions q join public.learn_lessons l on l.id = q.lesson_id
         where l.module_id = v_mod and l.v2_state is null and q.id = (j ->> 'id')::bigint; end if;
      select case j ->> 'field' when 'prompt' then i.prompt else i.explanation end into strict v_now
        from public.learn_question_i18n i where i.question_id = v_id and i.lang = j ->> 'lang' for update;
    end if;
    if v_now = j ->> 'after' then n_same := n_same + 1; continue; end if;
    if v_now is distinct from j ->> 'before' then raise exception 'text_changed: % is not the text we expect. Nothing changed.', j - 'before' - 'after'; end if;
    if j ? 'set' then
      v_slides := jsonb_set(v_slides, v_path, j -> 'after', false);
      if v_v2 then update public.content_v2_items i set body = jsonb_set(i.body, '{slides}', v_slides) where i.module_id = v_mod and i.kind = 'set' and i.ref = j ->> 'set';
      else update public.learn_card_sets c set slides = v_slides where c.id = v_set; end if;
    elsif j ->> 'field' = 'prompt' then update public.learn_question_i18n i set prompt = j ->> 'after' where i.question_id = v_id and i.lang = j ->> 'lang';
    else update public.learn_question_i18n i set explanation = j ->> 'after' where i.question_id = v_id and i.lang = j ->> 'lang'; end if;
    insert into public.content_v2_log (file, action, detail) values ('225', 'fix_text', j || jsonb_build_object('module_id', v_mod, 'v2', v_v2));
    n_done := n_done + 1;
  end loop;

  for j in select e.value from jsonb_array_elements(coalesce(p -> 'blocks', '[]'::jsonb)) e loop
    for r in select li.lesson_id, li.lang, li.blocks from public.learn_lesson_i18n li join public.learn_lessons l on l.id = li.lesson_id
              where l.module_id = v_mod and (l.v2_state is not null) = v_v2
                and exists (select 1 from jsonb_array_elements(li.blocks) x where x ->> 'id' = j ->> 'block') for update of li loop
      select count(*) into n from jsonb_array_elements(r.blocks) x where x ->> 'id' = j ->> 'block';
      select x into b from jsonb_array_elements(r.blocks) x where x ->> 'id' = j ->> 'block' limit 1;
      if n <> 1 or b ->> 'type' is distinct from 'note' or jsonb_array_length(r.blocks) < 3 then raise exception 'not_a_single_note: %', j; end if;
      update public.learn_lesson_i18n li set blocks = (select jsonb_agg(x.value order by x.ordinality) from jsonb_array_elements(r.blocks) with ordinality x where x.value ->> 'id' <> j ->> 'block')
       where li.lesson_id = r.lesson_id and li.lang = r.lang;
      insert into public.content_v2_log (file, action, detail) values ('225', 'take_out_note', jsonb_build_object('module_id', v_mod, 'v2', v_v2, 'lesson_id', r.lesson_id, 'lang', r.lang,
        'place', (select x.ordinality - 1 from jsonb_array_elements(r.blocks) with ordinality x where x.value ->> 'id' = j ->> 'block'), 'block', b));
      n_blocks := n_blocks + 1;
    end loop;
  end loop;
  if v_v2 and n_done + n_blocks > 0 then update public.content_v2_releases set rev = rev + 1, updated_at = now() where module_id = v_mod; end if;
  return jsonb_build_object('module_id', v_mod, 'v2', v_v2, 'texts', n_done, 'already', n_same, 'notes_out', n_blocks);
end $f$;
revoke all on function public.content_fix_texts(jsonb) from public, anon, authenticated;
grant execute on function public.content_fix_texts(jsonb) to service_role;
commit;
select x.rights_ok, x.rights_ok as ready from (select has_function_privilege('service_role', 'public.content_fix_texts(jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.content_fix_texts(jsonb)', 'execute') and not has_function_privilege('anon', 'public.content_fix_texts(jsonb)', 'execute') as rights_ok) x;
