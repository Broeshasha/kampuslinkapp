-- 140_TEST_CONTENT_V2_SCHEMA.sql - run AFTER 139 (any time). Changes nothing: it ends with an error on purpose, so
-- every test row (one V2 test lesson, one no-op update of an old row) is rolled back. Nothing deleted.
-- Uses one real old (V1) module that is on the CDN. Proves: old rows still bump the version exactly as before;
-- V2 rows never bump it and never change the 1.4.0 export (cdn_module_export) of the module.
-- Expected last line: "CONTENT V2 SCHEMA TEST: ALL 6 PASSED (rolled back on purpose)".
do $t$
declare
  v_ok int := 0; m bigint; l1 bigint; c1 bigint; v0 int; v1 int; e0 text; e1 text; lid bigint; cid bigint; qid bigint;
  v_err text;
begin
  -- T1: 139 ran: columns, tables, the widened trigger, V2 switched off
  if (select count(*) from information_schema.columns where table_schema = 'public' and (table_name, column_name) in
       (('learn_lessons','ref'),('learn_lessons','v2_state'),('learn_lessons','v1_id'),('learn_cards','ref'),
        ('learn_cards','skill_id'),('learn_cards','qtype'),('learn_cards','v2_state'),('learn_cards','v1_id'),
        ('learn_card_i18n','explanation'),('learn_questions','ref'),('learn_questions','skill_id'),('learn_questions','qtype'),
        ('learn_questions','tgroup'),('learn_questions','expected_time_s'),('learn_questions','v2_state'))) <> 15
     or to_regclass('public.content_v2_releases') is null or to_regclass('public.content_v2_items') is null
     or to_regclass('public.learn_skills') is null or to_regclass('public.content_v2_testers') is null then
    raise exception 'CONTENT V2 SCHEMA TEST T1 FAILED: 139 has not run'; end if;
  if (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'trg_bump_module_version'
        and pronamespace = 'public'::regnamespace) <> '7c47be1ffbe4a6614b41c555194f96e5' then
    raise exception 'CONTENT V2 SCHEMA TEST T1 FAILED: the version trigger is not the 139 version (rolled back?)'; end if;
  v_ok := v_ok + 1;

  -- T2: students cannot read or write the new tables (functions only)
  if has_table_privilege('authenticated', 'public.content_v2_items', 'select')
     or has_table_privilege('anon', 'public.learn_skills', 'select')
     or has_table_privilege('authenticated', 'public.content_v2_testers', 'insert')
     or has_table_privilege('authenticated', 'public.content_v2_settings', 'select') then
    raise exception 'CONTENT V2 SCHEMA TEST T2 FAILED: grants too wide'; end if;
  v_ok := v_ok + 1;

  -- a real old module on the CDN + one of its published lessons and cards
  select v.module_id into m from public.module_content_versions v
   where v.cdn_path is not null and v.cdn_version = v.version
     and exists (select 1 from public.learn_lessons l join public.learn_cards c on c.lesson_id = l.id
                  where l.module_id = v.module_id and l.status = 'published' and l.v2_state is null)
   order by v.module_id limit 1;
  if m is null then raise exception 'CONTENT V2 SCHEMA TEST: needs one module on the CDN with a published lesson'; end if;
  select l.id, c.id into l1, c1 from public.learn_lessons l join public.learn_cards c on c.lesson_id = l.id
   where l.module_id = m and l.status = 'published' and l.v2_state is null order by l.id, c.id limit 1;

  -- T3: an OLD row still bumps the version exactly as before (lesson row, card row, card text row: +1 each)
  select version into v0 from public.module_content_versions where module_id = m;
  update public.learn_lessons set estimated_minutes = estimated_minutes where id = l1;
  update public.learn_cards set position = position where id = c1;
  update public.learn_card_i18n set front = front where card_id = c1;
  select version into v1 from public.module_content_versions where module_id = m;
  if v1 is distinct from v0 + 2 + (select count(*)::int from public.learn_card_i18n where card_id = c1) then
    raise exception 'CONTENT V2 SCHEMA TEST T3 FAILED: old rows bump % -> % (expected +2 + one per language)', v0, v1; end if;
  v_ok := v_ok + 1;

  -- T4: V2 rows (lesson, text, card, card text, question, question text) never bump the version
  --     and never change what 1.4.0 downloads (cdn_module_export of the module, published counts)
  select version into v0 from public.module_content_versions where module_id = m;
  e0 := md5(public.cdn_module_export(m)::text);
  insert into public.learn_lessons (module_id, position, status, source_lang, rights_status, chapter_ref, unit_number,
                                    unit_title, ref, v2_state)
  values (m, 1999901, 'draft', 'ar', 'own_work', 'chapter_99', 99, '{"en":"zz test 140"}', 'v2/zz_test_140/ep1', 'v2_draft')
  returning id into lid;
  insert into public.learn_lesson_i18n (lesson_id, lang, title, summary, blocks) values (lid, 'en', 'zz test', 'zz', '[]');
  insert into public.learn_cards (lesson_id, position, card_kind, ref, skill_id, qtype, v2_state)
  values (lid, 0, 'definition', 'c_zz1', 'M-ZZ-01', 'flashcard', 'v2_draft') returning id into cid;
  insert into public.learn_card_i18n (card_id, lang, front, back, explanation) values (cid, 'en', 'f', 'b', 'why');
  insert into public.learn_questions (lesson_id, kind, correct_index, position, ref, skill_id, qtype, tgroup, expected_time_s, v2_state)
  values (lid, 'mcq', 0, 0, 'q_zz1', 'M-ZZ-01', 'mcq', 'tg1', 20, 'v2_draft') returning id into qid;
  insert into public.learn_question_i18n (question_id, lang, prompt, options, explanation) values (qid, 'en', 'p', '["a","b"]', 'e');
  update public.learn_lessons set v2_state = 'v2' where id = lid;
  update public.learn_card_i18n set explanation = 'why 2' where card_id = cid;
  select version into v1 from public.module_content_versions where module_id = m;
  e1 := md5(public.cdn_module_export(m)::text);
  if v1 is distinct from v0 then raise exception 'CONTENT V2 SCHEMA TEST T4 FAILED: V2 rows bumped the version % -> %', v0, v1; end if;
  if e1 is distinct from e0 then raise exception 'CONTENT V2 SCHEMA TEST T4 FAILED: the 1.4.0 export changed'; end if;
  v_ok := v_ok + 1;

  -- T5: v2_state and qtype only take the planned values; one V2 row per file id
  begin
    insert into public.learn_lessons (module_id, position, status, source_lang, ref, v2_state)
      values (m, 1999902, 'draft', 'ar', 'v2/zz_bad', 'published');
    v_err := 'accepted';
  exception when check_violation then v_err := null; end;
  if v_err is not null then raise exception 'CONTENT V2 SCHEMA TEST T5 FAILED: bad v2_state accepted'; end if;
  begin
    insert into public.learn_cards (lesson_id, position, card_kind, ref, qtype, v2_state)
      values (lid, 1, 'definition', 'c_zz1', 'flashcard', 'v2_draft');
    v_err := 'accepted';
  exception when unique_violation then v_err := null; end;
  if v_err is not null then raise exception 'CONTENT V2 SCHEMA TEST T5 FAILED: duplicate file id accepted'; end if;
  v_ok := v_ok + 1;

  -- T6: V2 is off for everybody (percent 0); the 1.4.0 content functions are untouched (md5 of 138)
  if (select value from public.content_v2_settings where key = 'percent') <> '0'::jsonb then
    raise exception 'CONTENT V2 SCHEMA TEST T6 FAILED: percent is not 0'; end if;
  if (select string_agg(p.proname || '=' || md5(replace(p.prosrc, chr(13), '')), ',' order by p.proname) from pg_proc p
       where p.pronamespace = 'public'::regnamespace and p.proname in ('cdn_module_export','cdn_set_path','get_my_cdn_paths','_lesson_json'))
     <> '_lesson_json=b63e063b62a095d7e4f75979d3754d6f,cdn_module_export=aa3053e19d924c003261464b4a1077ac,'
        'cdn_set_path=197d28892ea2ea4bf0d2fb02dc818f8a,get_my_cdn_paths=e08ab00b549090a33c02e92dc391d6ef' then
    raise exception 'CONTENT V2 SCHEMA TEST T6 FAILED: a 1.4.0 content function changed'; end if;
  v_ok := v_ok + 1;

  raise exception 'CONTENT V2 SCHEMA TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
