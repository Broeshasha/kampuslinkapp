# For the advisor: SQL 225-230 + corrections (25 Dec 2026, evening)

Run order for the founder after your OK: **218 (test, still open) -> 225 -> 226 -> 227 -> 228**. **229 + 230 only on the day build 22 is on Play.**
All tested on the local Postgres copy: run twice, test, rollback twice, run again, test again; the older tests 216, 218, 220, 222, 224 still pass.

## 1. The 100 %: my earlier statement was wrong
- YES: with percent = 100, students on builds 18-21 already get all 15 V2 modules (French 3009, TM maths 3015 and philosophy 3020 included)
  from Supabase today. Those builds were made with the V2 switch on, and all 15 modules are "live" on the server.
- I had written "V2 only with +22". That was wrong. 217 said ready = false only because its check expected 0. Nothing is broken. **It stays ON.**
- What +22 changes: the same lessons come from Cloudflare instead of Supabase (less data out).
- 218 puts percent to 0 only inside its own test, which is undone at the end. Safe to run.

## 2. What each file does
| File | In short | When |
|---|---|---|
| 225 / 226 | A function for our script only: corrects a live text when the old text matches exactly; can take out ONE lesson block, only of type "note". Old texts kept in the log | now |
| 227 / 228 | TM students see the four technology subjects until an option is chosen, then only theirs. The catalogue gives names to subjects that have only V2 lessons (today builds 18-21 show the code "FRAN" for French) | now |
| 229 / 230 | Opens GE (kl_offers) and adds GE to the Daily 5 mix | day of build 22 |

## 3. Three things to know
1. **M maths notes: only ONE of the three goes out (sec_5_8_003, a grammar remark).** In M maths, sec_8_1_003 and sec_9_3_005 are not notes: they are
   official definitions (Theorem 1 on prime divisors, and the definition of an arrangement) that happen to have the same ids as the SE notes.
   Taking them out would delete real lesson content. My question to you was misleading; 225 refuses anything that is not a note.
2. **Brain nightly job and the grace period: I recommend NOT skipping.** The job does not read the answers table or option numbers. It reads the phone's own
   events, where the phone has already said right or wrong for the order it showed. So the re-order cannot corrupt it, and skipping 14 days would throw
   away good data. What does use option numbers is the brain's mistake table (ladder.json): it was moved with the same orders and checked
   (6,157 questions, 0 wrong). Tell me if you still want the skip.
3. **GE cannot open before build 22.** Builds 18-21 have three fixed buttons (SE, M, TM). With GE open, it disappears from their "Soon" list and cannot
   be chosen, and students on the waiting list would be told it is open. In +22 GE has its own button, shown only when the server opens it.

## 4. Questions
1. OK for 225-228 now?
2. OK for 229-230 on the day of build 22?
3. Brain: OK not to skip?


## 225_CONTENT_TEXT_FIX.sql

```sql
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
```

## 226_TEST_CONTENT_TEXT_FIX.sql

```sql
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
```

## 225_ROLLBACK_CONTENT_TEXT_FIX.sql

```sql
-- 225_ROLLBACK_CONTENT_TEXT_FIX.sql  (only if the advisor says so). Closes the function. Corrected texts stay; every old text is in content_v2_log.
-- Expected result: script_can_fix = false
begin;
do $r$ begin
  if to_regprocedure('public.content_fix_texts(jsonb)') is not null then revoke execute on function public.content_fix_texts(jsonb) from service_role; end if;
end $r$;
commit;
select coalesce(has_function_privilege('service_role', to_regprocedure('public.content_fix_texts(jsonb)')::oid, 'execute'), false) as script_can_fix;
```

## 227_TECH_FOR_OLD_BUILDS.sql

```sql
-- 227_TECH_FOR_OLD_BUILDS.sql  (founder 25 Dec 2026: TM students on builds 18 to 21 must see technology too)
--
-- The lessons of 3016-3019 are already uploaded; nobody sees them until this file runs.
-- What it does (no DROP, nothing deleted, no lesson touched):
--   1) my_module_ids(): ONE condition changes, only about ids 3016-3019. Before: a TM student saw technology only after choosing the option, and
--      only build 22 asks. Now: until the choice, all four options; after it, only the chosen one. A module shows only when it is live.
--      Every other subject of every student: exactly as today.
--   2) get_my_catalog(): ONE condition added. The catalogue gives the phone the subject NAMES (Arabic, French, English), but only for subjects
--      with old-style lessons. French, TM maths, TM philosophy and technology have new-style lessons only, so phones show their code name today.
--      Now a subject with live V2 lessons gets its name too. Nothing else in the answer changes.
-- STOPS (changes nothing) if one of the two functions is not the text we know. Safe to run twice.
-- Test: 228_TEST_TECH_FOR_OLD_BUILDS.sql. Rollback: 227_ROLLBACK_TECH_FOR_OLD_BUILDS.sql.
-- Expected result: list_updated = true | names_updated = true | tech_open = 4 | ready = true
begin;
set local lock_timeout = '5s';
do $chk$ begin
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') not in ('f47468e5c5c237afbefd40813eb05137', '1c111c9872ea496f2af481f458bb63ea') then
    raise exception '227 STOPPED: my_module_ids is not the known text (%). Nothing changed. Send this line to Claude.', (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids'); end if;
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_my_catalog') not in ('3fa3550dc64626a1686a3729b59485e1', '7da39cad698e5acd76db406b2707b1d8') then
    raise exception '227 STOPPED: get_my_catalog is not the known text (%). Nothing changed. Send this line to Claude.', (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_my_catalog'); end if;
end $chk$;
create or replace function public.my_module_ids()
 returns setof bigint
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select m.id
  from public.profiles p
  join public.specialities s on s.id = p.speciality_id
  join public.study_modules m
    on m.academic_year = p.academic_year
   and (m.speciality_id = p.speciality_id
        or (m.speciality_id is null and m.domain_id = s.domain_id)
        or exists (select 1 from public.kl_module_links ml where ml.module_id = m.id and ml.speciality_id = p.speciality_id))
   and (m.university_id is null or m.university_id = p.university_id)
  where p.id = auth.uid()
    and not exists (select 1 from public.kl_module_hidden h where h.module_id = m.id)
    -- 227: technology 3016-3019 only when open; the chosen option, or all four until the student has chosen (test accounts: all four)
    and (m.id not between 3016 and 3019
         or exists (select 1 from public.content_v2_testers t where t.user_id = p.id)
         or (exists (select 1 from public.content_v2_releases r where r.module_id = m.id and r.state = 'live')
             and not exists (select 1 from public.kl_tech_options o where o.user_id = p.id and o.module_id <> m.id)))
$function$;

CREATE OR REPLACE FUNCTION public.get_my_catalog()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid := auth.uid(); p public.profiles;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  select * into p from public.profiles where id = uid;
  if not found then raise exception 'profile_missing'; end if;
  return jsonb_build_object(
    'schema', 1, 'generated_at', now(),
    -- 111: a bac student gets only their own stream's bac_subjects (readiness bars, coefficients)
    'config', coalesce((select jsonb_object_agg(c.key, case
                          when c.key = 'bac_subjects' and p.track = 'bac'
                            then jsonb_build_object(lower(coalesce(p.bac_stream, '')),
                                                    coalesce(c.value -> lower(coalesce(p.bac_stream, '')), '[]'::jsonb))
                          else c.value end) from public.app_config c), '{}'::jsonb),
    'me', jsonb_build_object('track', p.track, 'bac_stream', p.bac_stream, 'academic_year', p.academic_year, 'current_semester', p.current_semester,
                             'speciality_id', p.speciality_id, 'university_id', p.university_id, 'is_admin', p.is_admin),
    'speciality', (select jsonb_build_object('id', s.id, 'name', public._speciality_name(s.id), 'name_i18n', coalesce(sm.name_i18n, '{}'::jsonb),
                                             'year_system', s.year_system, 'learn_enabled', coalesce(s.learn_enabled, false))
                     from public.specialities s left join public.kl_speciality_meta sm on sm.speciality_id = s.id where s.id = p.speciality_id),
    'levels', coalesce((select jsonb_agg(jsonb_build_object('year', l.year, 'position', l.position,
                               'semesters', to_jsonb(l.semesters), 'label', l.label) order by l.position)
                          from public._levels_for(p.speciality_id) l), '[]'::jsonb),
    'modules', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', m.id, 'name', coalesce(mm.display_name, m.name), 'name_i18n', coalesce(mm.name_i18n, '{}'::jsonb), 'icon', mm.icon, 'color', mm.color,
        'semester', m.semester, 'ue_category', m.ue_category, 'academic_year', m.academic_year, 'version', coalesce(v.version, 0),
        'counts', jsonb_build_object(
          'lessons', (select count(*)::int from public.learn_lessons l where l.module_id = m.id and l.status = 'published'),
          'lessons_done', (select count(*)::int from public.learn_lesson_progress lp join public.learn_lessons l on l.id = lp.lesson_id
                            where lp.user_id = uid and l.module_id = m.id and l.status = 'published'),
          'sets', (select count(*)::int from public.learn_card_sets s where s.module_id = m.id and s.status = 'published' and not s.hidden),
          'practice', (select count(*)::int from public.learn_practice x where x.module_id = m.id and x.status = 'published' and not x.hidden),
          'exams', (select count(*)::int from public.learn_exam_papers x where x.module_id = m.id and x.status = 'published' and not x.hidden),
          'resources', (select count(*)::int from public.study_resources r where r.module_id = m.id and r.status = 'visible'))
      ) order by m.semester nulls first, coalesce(mm.name_i18n ->> 'fr', m.name))
      from public.study_modules m
      left join public.kl_module_meta mm on mm.module_id = m.id
      left join public.module_content_versions v on v.module_id = m.id
      where m.id in (select public.my_module_ids())
        -- BAC-1: a bac subject appears only once it has published content
        and (p.track is distinct from 'bac'
             or exists (select 1 from public.learn_lessons l where l.module_id = m.id and l.status = 'published')
             -- 227: or live V2 lessons (French, TM maths, philosophy, technology): without this the phone shows the code name
             or exists (select 1 from public.content_v2_releases r where r.module_id = m.id and r.state = 'live'))), '[]'::jsonb));
end
$function$;
commit;
select x.*, (x.list_updated and x.names_updated and x.tech_open = 4) as ready from (select
  (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') = '1c111c9872ea496f2af481f458bb63ea' as list_updated,
  (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_my_catalog') = '7da39cad698e5acd76db406b2707b1d8' as names_updated,
  (select count(*) from public.content_v2_releases where module_id between 3016 and 3019 and state = 'live') as tech_open) x;
```

## 228_TEST_TECH_FOR_OLD_BUILDS.sql

```sql
-- 228_TEST_TECH_FOR_OLD_BUILDS.sql - run AFTER 227. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- Expected last line: "TECH OLD BUILDS TEST: ALL 7 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u uuid; a bigint[]; b bigint[]; c jsonb;
begin
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') <> '1c111c9872ea496f2af481f458bb63ea' or (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_my_catalog') <> '7da39cad698e5acd76db406b2707b1d8' then
    raise exception 'TECH OLD BUILDS TEST T1 FAILED: 227 has not run'; end if;
  select id into u from public.profiles p where not exists (select 1 from public.content_v2_testers t where t.user_id = p.id) order by id limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  update public.profiles set speciality_id = 76, academic_year = '3AS', track = 'bac', bac_stream = 'MTM' where id = u;
  delete from public.kl_tech_options where user_id = u;
  insert into public.content_v2_releases (module_id) values (3016), (3017), (3018), (3019) on conflict (module_id) do nothing;
  update public.content_v2_releases set state = 'draft' where module_id between 3016 and 3019;
  a := array(select x from public.my_module_ids() x where x between 3016 and 3019 order by x);
  if a <> '{}' then raise exception 'TECH OLD BUILDS TEST T1 FAILED: closed modules are shown %', a; end if;
  v_ok := v_ok + 1;
  update public.content_v2_releases set state = 'live' where module_id between 3016 and 3019;
  a := array(select x from public.my_module_ids() x where x between 3016 and 3019 order by x);
  if a <> array[3016, 3017, 3018, 3019]::bigint[] then raise exception 'TECH OLD BUILDS TEST T2 FAILED: before the choice %', a; end if;
  v_ok := v_ok + 1;
  c := public.get_my_catalog();
  if (select count(*) from jsonb_array_elements(c -> 'modules') m where (m ->> 'id')::bigint between 3016 and 3019 and m -> 'name_i18n' ->> 'ar' like 'التكنولوجيا%') <> 4 then
    raise exception 'TECH OLD BUILDS TEST T3 FAILED: names %', c -> 'modules'; end if;
  v_ok := v_ok + 1;
  if public.set_my_tech_option('mechanical') ->> 'ok' <> 'true' then raise exception 'TECH OLD BUILDS TEST T4 FAILED'; end if;
  a := array(select x from public.my_module_ids() x where x between 3016 and 3019);
  if a <> array[3018]::bigint[] then raise exception 'TECH OLD BUILDS TEST T4 FAILED: after the choice %', a; end if;
  v_ok := v_ok + 1;
  -- the other TM subjects do not depend on the choice
  a := array(select x from public.my_module_ids() x where x not between 3016 and 3019 order by x);
  delete from public.kl_tech_options where user_id = u;
  b := array(select x from public.my_module_ids() x where x not between 3016 and 3019 order by x);
  if a <> b then raise exception 'TECH OLD BUILDS TEST T5 FAILED'; end if;
  v_ok := v_ok + 1;
  update public.profiles set speciality_id = 74, bac_stream = 'SE' where id = u;
  if exists (select 1 from public.my_module_ids() x where x >= 3015) or not exists (select 1 from public.my_module_ids() x where x = 3004) then raise exception 'TECH OLD BUILDS TEST T6 FAILED: SE list'; end if;
  v_ok := v_ok + 1;
  -- a subject with neither published nor live lessons stays out of the catalogue
  update public.profiles set speciality_id = 76, bac_stream = 'MTM' where id = u;
  update public.content_v2_releases set state = 'draft' where module_id between 3016 and 3019;
  if exists (select 1 from jsonb_array_elements(public.get_my_catalog() -> 'modules') m where (m ->> 'id')::bigint between 3016 and 3019) then raise exception 'TECH OLD BUILDS TEST T7 FAILED: empty subject'; end if;
  v_ok := v_ok + 1;
  raise exception 'TECH OLD BUILDS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

## 227_ROLLBACK_TECH_FOR_OLD_BUILDS.sql

```sql
-- 227_ROLLBACK_TECH_FOR_OLD_BUILDS.sql  (only if the advisor says so). Both functions back to their text before 227. Nothing is deleted.
-- Expected result: list_213 = true | catalog_111 = true
begin;
do $chk$ begin
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') not in ('f47468e5c5c237afbefd40813eb05137', '1c111c9872ea496f2af481f458bb63ea') then
    raise exception '227 ROLLBACK STOPPED: my_module_ids is not the known text (%). Nothing changed. Send this line to Claude.', (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids'); end if;
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_my_catalog') not in ('3fa3550dc64626a1686a3729b59485e1', '7da39cad698e5acd76db406b2707b1d8') then
    raise exception '227 ROLLBACK STOPPED: get_my_catalog is not the known text (%). Nothing changed. Send this line to Claude.', (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_my_catalog'); end if;
end $chk$;
create or replace function public.my_module_ids()
 returns setof bigint
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select m.id
  from public.profiles p
  join public.specialities s on s.id = p.speciality_id
  join public.study_modules m
    on m.academic_year = p.academic_year
   and (m.speciality_id = p.speciality_id
        or (m.speciality_id is null and m.domain_id = s.domain_id)
        or exists (select 1 from public.kl_module_links ml where ml.module_id = m.id and ml.speciality_id = p.speciality_id))
   and (m.university_id is null or m.university_id = p.university_id)
  where p.id = auth.uid()
    and not exists (select 1 from public.kl_module_hidden h where h.module_id = m.id)
    -- 213: technology 3016-3019 = only the option the student chose (test accounts see all four)
    and (m.id not between 3016 and 3019
         or exists (select 1 from public.kl_tech_options o where o.user_id = p.id and o.module_id = m.id)
         or exists (select 1 from public.content_v2_testers t where t.user_id = p.id))
$function$;

CREATE OR REPLACE FUNCTION public.get_my_catalog()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid := auth.uid(); p public.profiles;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  select * into p from public.profiles where id = uid;
  if not found then raise exception 'profile_missing'; end if;
  return jsonb_build_object(
    'schema', 1, 'generated_at', now(),
    -- 111: a bac student gets only their own stream's bac_subjects (readiness bars, coefficients)
    'config', coalesce((select jsonb_object_agg(c.key, case
                          when c.key = 'bac_subjects' and p.track = 'bac'
                            then jsonb_build_object(lower(coalesce(p.bac_stream, '')),
                                                    coalesce(c.value -> lower(coalesce(p.bac_stream, '')), '[]'::jsonb))
                          else c.value end) from public.app_config c), '{}'::jsonb),
    'me', jsonb_build_object('track', p.track, 'bac_stream', p.bac_stream, 'academic_year', p.academic_year, 'current_semester', p.current_semester,
                             'speciality_id', p.speciality_id, 'university_id', p.university_id, 'is_admin', p.is_admin),
    'speciality', (select jsonb_build_object('id', s.id, 'name', public._speciality_name(s.id), 'name_i18n', coalesce(sm.name_i18n, '{}'::jsonb),
                                             'year_system', s.year_system, 'learn_enabled', coalesce(s.learn_enabled, false))
                     from public.specialities s left join public.kl_speciality_meta sm on sm.speciality_id = s.id where s.id = p.speciality_id),
    'levels', coalesce((select jsonb_agg(jsonb_build_object('year', l.year, 'position', l.position,
                               'semesters', to_jsonb(l.semesters), 'label', l.label) order by l.position)
                          from public._levels_for(p.speciality_id) l), '[]'::jsonb),
    'modules', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', m.id, 'name', coalesce(mm.display_name, m.name), 'name_i18n', coalesce(mm.name_i18n, '{}'::jsonb), 'icon', mm.icon, 'color', mm.color,
        'semester', m.semester, 'ue_category', m.ue_category, 'academic_year', m.academic_year, 'version', coalesce(v.version, 0),
        'counts', jsonb_build_object(
          'lessons', (select count(*)::int from public.learn_lessons l where l.module_id = m.id and l.status = 'published'),
          'lessons_done', (select count(*)::int from public.learn_lesson_progress lp join public.learn_lessons l on l.id = lp.lesson_id
                            where lp.user_id = uid and l.module_id = m.id and l.status = 'published'),
          'sets', (select count(*)::int from public.learn_card_sets s where s.module_id = m.id and s.status = 'published' and not s.hidden),
          'practice', (select count(*)::int from public.learn_practice x where x.module_id = m.id and x.status = 'published' and not x.hidden),
          'exams', (select count(*)::int from public.learn_exam_papers x where x.module_id = m.id and x.status = 'published' and not x.hidden),
          'resources', (select count(*)::int from public.study_resources r where r.module_id = m.id and r.status = 'visible'))
      ) order by m.semester nulls first, coalesce(mm.name_i18n ->> 'fr', m.name))
      from public.study_modules m
      left join public.kl_module_meta mm on mm.module_id = m.id
      left join public.module_content_versions v on v.module_id = m.id
      where m.id in (select public.my_module_ids())
        -- BAC-1: a bac subject appears only once it has published content
        and (p.track is distinct from 'bac'
             or exists (select 1 from public.learn_lessons l where l.module_id = m.id and l.status = 'published'))), '[]'::jsonb));
end
$function$;
commit;
select (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') = 'f47468e5c5c237afbefd40813eb05137' as list_213, (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_my_catalog') = '3fa3550dc64626a1686a3729b59485e1' as catalog_111;
```

## 229_GE_OPEN.sql

```sql
-- 229_GE_OPEN.sql  (founder 25 Dec 2026: open GE "Gestion et économie", speciality 77)
-- RUN IT ONLY ON THE DAY BUILD 22 IS ON PLAY. The onboarding of builds 18 to 21 has three fixed buttons (SE, M, TM): with GE open, GE leaves the
-- "Soon" list there and cannot be picked at all, and a student on the GE waiting list would be told "open" without being able to enter.
--
-- What it does (nothing deleted): 1) kl_offers GE, 3AS, enabled. 2) app_config.daily5_only_subjects gets a "ge" entry (the same way as TM in 111:
--   equal mix, coefficients not official): the daily job then also makes the Daily 5 of GE. The other streams' entries are not touched.
-- STOPS (changes nothing) if one of the GE modules 3021-3024 has no published lessons, or a shared subject is not linked. Safe to run twice.
-- Test: 230_TEST_GE_OPEN.sql. Rollback: 229_ROLLBACK_GE_OPEN.sql (closes GE for NEW students; GE accounts keep their lessons).
-- Expected result: ge_open = true | ge_modules_live = 4 | ge_subjects = 9 | daily5 = true | ready = true
begin;
do $chk$ begin
  if (select count(distinct l.module_id) from public.learn_lessons l where l.module_id between 3021 and 3024 and l.status = 'published' and l.v2_state is null) <> 4 then raise exception '229 STOPPED: the 4 GE modules do not all have published lessons. Nothing changed.'; end if;
  if (select count(*) from public.kl_module_links where speciality_id = 77 and module_id in (3005, 3007, 3008, 3009, 3020)) <> 5 then raise exception '229 STOPPED: run 215 first. Nothing changed.'; end if;
end $chk$;
insert into public.kl_offers (speciality_id, year, enabled) select 77, '3AS', true where not exists (select 1 from public.kl_offers where speciality_id = 77 and year = '3AS');
update public.kl_offers set enabled = true where speciality_id = 77 and year = '3AS' and not enabled;
update public.app_config set value = value || '{"ge":[{"key":"accounting","modules":[3021],"coef":1},{"key":"economics","modules":[3022],"coef":1},
  {"key":"math","modules":[3023],"coef":1},{"key":"law","modules":[3024],"coef":1},{"key":"hg","modules":[3005],"coef":1}]}'::jsonb
 where key = 'daily5_only_subjects' and not (value ? 'ge');
commit;
select x.*, (x.ge_open and x.ge_modules_live = 4 and x.ge_subjects = 9 and x.daily5) as ready from (select
  exists (select 1 from public.kl_offers where speciality_id = 77 and year = '3AS' and enabled) as ge_open,
  (select count(distinct l.module_id) from public.learn_lessons l where l.module_id between 3021 and 3024 and l.status = 'published' and l.v2_state is null) as ge_modules_live,
  (select count(*) from public.study_modules m where m.academic_year = '3AS' and (m.speciality_id = 77 or exists (select 1 from public.kl_module_links l where l.module_id = m.id and l.speciality_id = 77))) as ge_subjects,
  coalesce((select value ? 'ge' from public.app_config where key = 'daily5_only_subjects'), false) as daily5) x;
```

## 230_TEST_GE_OPEN.sql

```sql
-- 230_TEST_GE_OPEN.sql - run AFTER 229. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- Expected last line: "GE OPEN TEST: ALL 4 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u uuid; a bigint[];
begin
  if not exists (select 1 from public.kl_offers where speciality_id = 77 and year = '3AS' and enabled) then raise exception 'GE OPEN TEST T1 FAILED: GE is closed'; end if;
  v_ok := v_ok + 1;
  select id into u from public.profiles order by id limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  update public.profiles set speciality_id = 77, academic_year = '3AS' where id = u;
  a := array(select x from public.my_module_ids() x order by x);
  if a <> array[3005, 3007, 3008, 3009, 3020, 3021, 3022, 3023, 3024]::bigint[] then raise exception 'GE OPEN TEST T2 FAILED: subjects %', a; end if;
  v_ok := v_ok + 1;
  if (select count(*) from public.kl_offers where enabled and speciality_id in (74, 75, 76)) < 3 then raise exception 'GE OPEN TEST T3 FAILED: another stream is closed'; end if;
  v_ok := v_ok + 1;
  if (select value ->> 'mtm' from public.app_config where key = 'daily5_only_subjects') is null or (select jsonb_array_length(value -> 'ge') from public.app_config where key = 'daily5_only_subjects') <> 5 then raise exception 'GE OPEN TEST T4 FAILED: Daily 5'; end if;
  v_ok := v_ok + 1;
  raise exception 'GE OPEN TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

## 229_ROLLBACK_GE_OPEN.sql

```sql
-- 229_ROLLBACK_GE_OPEN.sql  (only if the advisor says so). GE is "Soon" again for new students. Nothing is deleted.
-- Expected result: ge_open = false
begin;
update public.kl_offers set enabled = false where speciality_id = 77 and enabled;
update public.app_config set value = value - 'ge' where key = 'daily5_only_subjects' and value ? 'ge';
commit;
select exists (select 1 from public.kl_offers where speciality_id = 77 and enabled) as ge_open;
```
