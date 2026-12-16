-- 142_TEST_CONTENT_V2_FUNCTIONS.sql - run AFTER 141 (any time). Changes nothing: it ends with an error on purpose, so
-- every test row (V2 test lessons, test progress of one student, a test account) is rolled back. Nothing deleted.
-- Uses one real old module on the CDN and one real student of that module (only inside this rolled-back test).
-- Expected last line: "CONTENT V2 FUNCTIONS TEST: ALL 8 PASSED (rolled back on purpose)".
do $t$
declare
  v_ok int := 0; m bigint; u uuid; l1 bigint; c1 bigint; q1 bigint; v0 int; e0 text; r jsonb; v_err text;
  la bigint; lb bigint; ca bigint; qa bigint; nxt_old bigint;
  pl jsonb;
begin
  -- T1: 141 ran (the 5 functions are the 141 versions) and the grants are right
  if (select count(*) from pg_proc p join (values
        ('review_card', 'a31c77dfab5a07f85c941630e41c5827'), ('submit_answer', 'f450754724a2743bb502a0c0972576ea'),
        ('complete_lesson', '71f4b27d6c656be2a43463fee3a9989e'), ('save_reading_position', '5aa639d56e858fc86e1ad0e87bfe7b7c'),
        ('sync_progress', '68d2ff090bb093fedc2111d464bdaa38')) as t(fn, h) on t.fn = p.proname
       where p.pronamespace = 'public'::regnamespace and md5(replace(p.prosrc, chr(13), '')) = t.h) <> 5 then
    raise exception 'CONTENT V2 FUNCTIONS TEST T1 FAILED: 141 has not run (or was rolled back)'; end if;
  if not coalesce(has_function_privilege('authenticated', 'public.get_my_content_v2(bigint,text)', 'execute'), false)
     or has_function_privilege('authenticated', 'public.content_v2_import(jsonb)', 'execute')
     or has_function_privilege('anon', 'public.get_my_content_v2(bigint,text)', 'execute')
     or has_function_privilege('authenticated', 'public.content_v2_set_state(bigint,text)', 'execute') then
    raise exception 'CONTENT V2 FUNCTIONS TEST T1 FAILED: grants'; end if;
  v_ok := v_ok + 1;

  -- an old module on the CDN with a published lesson that has a card and a question, and one of its students
  select v.module_id into m from public.module_content_versions v
   where v.cdn_path is not null and v.cdn_version = v.version
     and exists (select 1 from public.learn_lessons l where l.module_id = v.module_id and l.status = 'published'
                    and l.v2_state is null
                    and exists (select 1 from public.learn_cards c where c.lesson_id = l.id)
                    and exists (select 1 from public.learn_questions q where q.lesson_id = l.id))
     and exists (select 1 from public.profiles p join public.study_modules sm on sm.id = v.module_id
                  where p.speciality_id = sm.speciality_id and p.academic_year = sm.academic_year)
   order by v.module_id limit 1;
  if m is null then raise exception 'CONTENT V2 FUNCTIONS TEST: needs a module on the CDN with a student'; end if;
  select p.id into u from public.profiles p join public.study_modules sm on sm.id = m
   where p.speciality_id = sm.speciality_id and p.academic_year = sm.academic_year order by p.id limit 1;
  select l.id into l1 from public.learn_lessons l where l.module_id = m and l.status = 'published' and l.v2_state is null
     and exists (select 1 from public.learn_cards c where c.lesson_id = l.id)
     and exists (select 1 from public.learn_questions q where q.lesson_id = l.id) order by l.position, l.id limit 1;
  select c.id into c1 from public.learn_cards c where c.lesson_id = l1 order by c.id limit 1;
  select q.id into q1 from public.learn_questions q where q.lesson_id = l1 order by q.id limit 1;
  select l.id into nxt_old from public.learn_lessons l
   where l.module_id = m and l.status = 'published' and (l.position, l.id) > (select position, id from public.learn_lessons where id = l1)
   order by l.position, l.id limit 1;
  select version into v0 from public.module_content_versions where module_id = m;
  e0 := md5(public.cdn_module_export(m)::text);

  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u::text, true);

  -- T2: OLD rows: the 5 functions work as before (box, answer, next lesson, reading position, save)
  r := public.review_card(c1, true, now());
  if (r ->> 'box') is null then raise exception 'CONTENT V2 FUNCTIONS TEST T2 FAILED: review_card %', r; end if;
  r := public.submit_answer(q1, 0, now());
  if (r ->> 'correct_index') is null then raise exception 'CONTENT V2 FUNCTIONS TEST T2 FAILED: submit_answer %', r; end if;
  r := public.complete_lesson(l1, 90, now());
  if (r ->> 'next_lesson_id')::bigint is distinct from nxt_old then
    raise exception 'CONTENT V2 FUNCTIONS TEST T2 FAILED: next lesson % (expected %)', r, nxt_old; end if;
  perform public.save_reading_position(l1, 'b1', 0.5, now());
  r := public.sync_progress(jsonb_build_array(jsonb_build_object('op_id', gen_random_uuid(), 'kind', 'save',
                                                                 'payload', jsonb_build_object('card_id', c1, 'on', true))));
  if r -> 0 ->> 'status' <> 'applied' then raise exception 'CONTENT V2 FUNCTIONS TEST T2 FAILED: save %', r; end if;
  v_ok := v_ok + 1;

  -- T3: the importer's way in: insert only, V2 rows only, second run adds nothing, version + 1.4.0 export unchanged
  pl := jsonb_build_object('module_id', m,
    'lessons', jsonb_build_array(
      jsonb_build_object('ref', 'v2/zz_test_142/ep1', 'source_lang', 'ar', 'position', 1999901, 'chapter_ref', 'zz_test_142', 'unit_number', 99,
        'unit_title', '{"en":"zz"}'::jsonb, 'source_lang', 'en', 'v1_id', l1,
        'i18n', '[{"lang":"en","title":"zz 1","summary":"s","blocks":[]}]'::jsonb,
        'cards', jsonb_build_array(jsonb_build_object('ref', 'c_zz1', 'position', 0, 'card_kind', 'definition',
                   'skill_id', 'M-ZZ-01', 'qtype', 'flashcard', 'v1_id', c1,
                   'i18n', '[{"lang":"en","front":"f","back":"b","explanation":"why"}]'::jsonb)),
        'questions', jsonb_build_array(jsonb_build_object('ref', 'q_zz1', 'position', 0, 'kind', 'mcq', 'correct_index', 1,
                   'skill_id', 'M-ZZ-01', 'qtype', 'mcq', 'tgroup', 'tg', 'expected_time_s', 20,
                   'i18n', '[{"lang":"en","prompt":"p","options":["a","b"],"explanation":"e"}]'::jsonb))),
      jsonb_build_object('ref', 'v2/zz_test_142/ep2', 'source_lang', 'ar', 'position', 1999902, 'chapter_ref', 'zz_test_142', 'unit_number', 99,
        'i18n', '[{"lang":"en","title":"zz 2","summary":"s","blocks":[]}]'::jsonb)),
    'items', '[{"kind":"set","ref":"zz_test_142/set_01","chapter_ref":"zz_test_142","position":1,"body":{"slides":[]}}]'::jsonb,
    'skills', '[{"skill_id":"M-ZZ-01","chapter_ref":"zz_test_142","position":1,"name":{"en":"zz"},"streams":["SE"]}]'::jsonb);
  r := public.content_v2_import(pl);
  if (r -> 'new' ->> 'lessons')::int <> 2 or (r -> 'new' ->> 'cards')::int <> 1 or (r -> 'new' ->> 'questions')::int <> 1
     or (r -> 'new' ->> 'items_set')::int <> 1 or (r -> 'new' ->> 'skills')::int <> 1 then
    raise exception 'CONTENT V2 FUNCTIONS TEST T3 FAILED: first run %', r; end if;
  r := public.content_v2_import(pl);
  if (r ->> 'added_rows')::int <> 0 then raise exception 'CONTENT V2 FUNCTIONS TEST T3 FAILED: second run added %', r; end if;
  begin
    perform public.content_v2_import(jsonb_build_object('module_id', m, 'lessons', '[{"ref":"chapter_01/ep1","position":1}]'::jsonb));
    v_err := 'accepted';
  exception when others then v_err := null; end;
  if v_err is not null then raise exception 'CONTENT V2 FUNCTIONS TEST T3 FAILED: a non-v2 ref was accepted'; end if;
  if (select version from public.module_content_versions where module_id = m) is distinct from v0
     or md5(public.cdn_module_export(m)::text) is distinct from e0 then
    raise exception 'CONTENT V2 FUNCTIONS TEST T3 FAILED: the import changed what 1.4.0 downloads'; end if;
  select id into la from public.learn_lessons where module_id = m and ref = 'v2/zz_test_142/ep1';
  select id into lb from public.learn_lessons where module_id = m and ref = 'v2/zz_test_142/ep2';
  select id into ca from public.learn_cards where lesson_id = la and ref = 'c_zz1';
  select id into qa from public.learn_questions where lesson_id = la and ref = 'q_zz1';
  if (select v1_id from public.learn_cards where id = ca) is distinct from c1 then
    raise exception 'CONTENT V2 FUNCTIONS TEST T3 FAILED: v1_id map not kept'; end if;
  v_ok := v_ok + 1;

  -- T4: V2 rows still in draft: refused by the progress functions (not released yet)
  begin
    perform public.review_card(ca, true, now()); v_err := 'accepted';
  exception when others then v_err := null; end;
  if v_err is not null then raise exception 'CONTENT V2 FUNCTIONS TEST T4 FAILED: a draft V2 card was accepted'; end if;
  v_ok := v_ok + 1;

  -- T5: released V2 rows (content_v2_set_state 'v2') are accepted; next lesson after a V2 lesson = the next V2 lesson
  r := public.content_v2_set_state(m, 'v2');
  if (r ->> 'lessons')::int <> 2 or (select state from public.content_v2_releases where module_id = m) <> 'live' then
    raise exception 'CONTENT V2 FUNCTIONS TEST T5 FAILED: set_state %', r; end if;
  r := public.review_card(ca, false, now());
  if (r ->> 'box')::int <> 1 then raise exception 'CONTENT V2 FUNCTIONS TEST T5 FAILED: review V2 %', r; end if;
  r := public.submit_answer(qa, 1, now());
  if not (r ->> 'correct')::boolean then raise exception 'CONTENT V2 FUNCTIONS TEST T5 FAILED: answer V2 %', r; end if;
  r := public.complete_lesson(la, 100, now());
  if (r ->> 'next_lesson_id')::bigint is distinct from lb then
    raise exception 'CONTENT V2 FUNCTIONS TEST T5 FAILED: next after V2 = % (expected %)', r, lb; end if;
  perform public.save_reading_position(la, 'b1', 0.3, now());
  r := public.sync_progress(jsonb_build_array(jsonb_build_object('op_id', gen_random_uuid(), 'kind', 'like',
                                                                 'payload', jsonb_build_object('card_id', ca, 'on', true))));
  if r -> 0 ->> 'status' <> 'applied' then raise exception 'CONTENT V2 FUNCTIONS TEST T5 FAILED: like V2 %', r; end if;
  -- the old lesson's "next" did not change because of V2 lessons
  r := public.complete_lesson(l1, 90, now());
  if (r ->> 'next_lesson_id')::bigint is distinct from nxt_old then
    raise exception 'CONTENT V2 FUNCTIONS TEST T5 FAILED: old next lesson changed %', r; end if;
  v_ok := v_ok + 1;

  -- T6: get_my_content_v2: off for a normal student; a test account sees the module list and the chapter
  if (public.get_my_content_v2() ->> 'enabled')::boolean then
    raise exception 'CONTENT V2 FUNCTIONS TEST T6 FAILED: V2 on for a normal student'; end if;
  insert into public.content_v2_testers (user_id, note) values (u, 'test 142') on conflict do nothing;
  r := public.get_my_content_v2();
  if not (r ->> 'enabled')::boolean or r -> 'modules' -> m::text is null then
    raise exception 'CONTENT V2 FUNCTIONS TEST T6 FAILED: tester list %', left(r::text, 300); end if;
  r := public.get_my_content_v2(m, 'zz_test_142');
  if jsonb_array_length(r -> 'lessons') <> 2 or (r -> 'lessons' -> 0 -> 'cards' -> 0 ->> 'v1_id')::bigint <> c1
     or jsonb_array_length(r -> 'items') <> 1 or jsonb_array_length(r -> 'skills') <> 1 then
    raise exception 'CONTENT V2 FUNCTIONS TEST T6 FAILED: chapter %', left(r::text, 300); end if;
  v_ok := v_ok + 1;

  -- T7: kill switch: 'off' hides the module even for a test account
  perform public.content_v2_set_state(m, 'off');
  if (public.get_my_content_v2() -> 'modules' -> m::text) is not null
     or (public.get_my_content_v2(m, 'zz_test_142') ->> 'error') <> 'not_available' then
    raise exception 'CONTENT V2 FUNCTIONS TEST T7 FAILED: off does not hide'; end if;
  v_ok := v_ok + 1;

  -- T8: after all of this the 1.4.0 view of the module is unchanged (version, export, published lessons)
  if (select version from public.module_content_versions where module_id = m) is distinct from v0
     or md5(public.cdn_module_export(m)::text) is distinct from e0
     or exists (select 1 from public.learn_lessons where v2_state is not null and status = 'published') then
    raise exception 'CONTENT V2 FUNCTIONS TEST T8 FAILED: 1.4.0 view changed'; end if;
  v_ok := v_ok + 1;

  raise exception 'CONTENT V2 FUNCTIONS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
