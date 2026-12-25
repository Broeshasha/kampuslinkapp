-- 217_V2_CDN_ROLLOUT.sql  (founder + advisor 25 Dec 2026: Content V2 from the CDN, then 5 % -> 25 % -> 100 %)
--
-- Why: today V2 chapters are read from Supabase (0.1 to 1.4 MB each). For many students they must come from Cloudflare.
-- What it does (no DROP, nothing deleted, no lesson touched, NOTHING opens: the percent stays 0):
--   1) Two settings: cdn_percent = 0, cdn_min_build = 22 (only build 22+ can read V2 files from the CDN).
--   2) For our publish script only (service_role):
--        content_v2_export(module)            = list of chapters;  content_v2_export(module, chapter) = one chapter, the same
--                                               JSON as get_my_content_v2 gives a phone
--        content_v2_cdn_set(module, rev, path) = "the files of this version are online and checked"; 'null' path = off
--        content_v2_rollout(percent)           = 0, 5, 25 or 100 only; written in content_v2_log
--   3) For the app (build 22+): content_v2_index(build) = the modules this student may read, each with its CDN path.
--      A student gets a module only if: percent reached (same student always in the same group: 5 % stay inside 25 %),
--      build >= cdn_min_build, module state 'live', and its files are online. Test accounts always get everything.
-- get_my_content_v2 (builds 18 to 21) is NOT changed and its own percent stays 0: those builds keep V1 for students.
-- STOPS (changes nothing) if 139 / 141 have not run or get_my_content_v2 is not the known text. Safe to run twice (a percent
-- that was already raised is kept). Test: 218_TEST_V2_CDN_ROLLOUT.sql. Rollback: 217_ROLLBACK_V2_CDN_ROLLOUT.sql.
-- Expected result: functions = 5 | rights_ok = true | cdn_percent = 0 | cdn_min_build = 22 | old_percent = 0 | ready = true
begin;
set local lock_timeout = '5s';
do $chk$
declare h text;
begin
  if to_regclass('public.content_v2_releases') is null then raise exception '217 STOPPED: run 139 and 141 first. Nothing changed.'; end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_my_content_v2';
  if h is distinct from 'd8c697d4f0fa9af50a6660b5f520e593' then
    raise exception '217 STOPPED: get_my_content_v2 is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h; end if;
end $chk$;

insert into public.content_v2_settings (key, value) values ('cdn_percent', '0'::jsonb), ('cdn_min_build', '22'::jsonb) on conflict (key) do nothing;

-- one chapter, the same JSON as get_my_content_v2(module, chapter): text copied from file 141
create or replace function public._content_v2_chapter(p_module bigint, p_chapter text, p_rev integer, p_states text[])
returns jsonb language plpgsql stable security definer set search_path = public as $f$
begin
  return jsonb_build_object(
    'enabled', true, 'module_id', p_module, 'rev', p_rev, 'chapter', p_chapter,
    'lessons', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', l.id, 'ref', l.ref, 'v1_id', l.v1_id, 'position', l.position, 'state', l.v2_state,
        'unit', jsonb_build_object('ref', l.chapter_ref, 'number', l.unit_number, 'title', l.unit_title),
        'estimated_minutes', l.estimated_minutes,
        'i18n', coalesce((select jsonb_object_agg(li.lang, jsonb_build_object('title', li.title, 'summary', li.summary,
                                                                               'blocks', li.blocks))
                            from public.learn_lesson_i18n li where li.lesson_id = l.id), '{}'::jsonb),
        'cards', coalesce((
          select jsonb_agg(jsonb_build_object(
            'id', c.id, 'ref', c.ref, 'v1_id', c.v1_id, 'position', c.position, 'concept', c.concept,
            'difficulty', c.difficulty, 'card_kind', c.card_kind, 'skill_id', c.skill_id, 'qtype', c.qtype, 'figure', c.figure,
            'i18n', coalesce((select jsonb_object_agg(ci.lang, jsonb_build_object('front', ci.front, 'back', ci.back,
                                                                                   'explanation', ci.explanation))
                                from public.learn_card_i18n ci where ci.card_id = c.id), '{}'::jsonb))
            || jsonb_strip_nulls(jsonb_build_object('source', c.source, 'based_on', c.based_on))
            order by c.position, c.id)
          from public.learn_cards c where c.lesson_id = l.id and not c.hidden and c.v2_state <> 'v2_removed'), '[]'::jsonb),
        'questions', coalesce((
          select jsonb_agg(jsonb_build_object(
            'id', q.id, 'ref', q.ref, 'v1_id', q.v1_id, 'kind', q.kind, 'correct_index', q.correct_index,
            'position', q.position, 'concept', q.concept, 'difficulty', q.difficulty, 'skill_id', q.skill_id,
            'qtype', q.qtype, 'tgroup', q.tgroup, 'expected_time_s', q.expected_time_s,
            'figure', q.figure, 'option_figures', q.option_figures,
            'i18n', coalesce((select jsonb_object_agg(qi.lang, jsonb_build_object('prompt', qi.prompt, 'options', qi.options,
                                                                                   'explanation', qi.explanation))
                                from public.learn_question_i18n qi where qi.question_id = q.id), '{}'::jsonb))
            || jsonb_strip_nulls(jsonb_build_object('source', q.source, 'based_on', q.based_on))
            order by q.position, q.id)
          from public.learn_questions q where q.lesson_id = l.id and not q.hidden and q.v2_state <> 'v2_removed'), '[]'::jsonb)
      ) order by l.position, l.id)
      from public.learn_lessons l
      where l.module_id = p_module and l.chapter_ref = p_chapter and l.v2_state = any(p_states)), '[]'::jsonb),
    'items', coalesce((
      select jsonb_agg(jsonb_build_object('kind', i.kind, 'ref', i.ref, 'v1_id', i.v1_id, 'position', i.position,
                                          'skill_id', i.skill_id, 'body', i.body) order by i.kind, i.position, i.ref)
      from public.content_v2_items i
      where i.module_id = p_module and i.chapter_ref = p_chapter and i.v2_state = any(p_states)), '[]'::jsonb),
    'skills', coalesce((
      select jsonb_agg(jsonb_build_object('skill_id', s.skill_id, 'position', s.position, 'name', s.name,
                                          'short_title', s.short_title, 'description', s.description,
                                          'prerequisites', to_jsonb(s.prerequisites), 'streams', to_jsonb(s.streams),
                                          'bac_priority', s.bac_priority) order by s.position, s.skill_id)
      from public.learn_skills s where s.module_id = p_module and s.chapter_ref = p_chapter), '[]'::jsonb));
end $f$;

create or replace function public.content_v2_export(p_module bigint, p_chapter text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
declare r public.content_v2_releases; v_states text[] := array['v2'];
begin
  select * into r from public.content_v2_releases x where x.module_id = p_module;
  if r.module_id is null then raise exception 'no_v2_release %', p_module; end if;
  if r.state = 'draft' then v_states := array['v2_draft', 'v2']; end if;
  if p_chapter is not null then return public._content_v2_chapter(p_module, p_chapter, r.rev, v_states); end if;
  return jsonb_build_object('module_id', p_module, 'rev', r.rev, 'state', r.state, 'counts', r.counts, 'chapters', coalesce((
    select jsonb_agg(c.ref order by c.ref) from (
      select l.chapter_ref as ref from public.learn_lessons l where l.module_id = p_module and l.v2_state = any(v_states)
      union select i.chapter_ref from public.content_v2_items i where i.module_id = p_module and i.v2_state = any(v_states)) c
     where c.ref is not null), '[]'::jsonb));
end $f$;

create or replace function public.content_v2_cdn_set(p_module bigint, p_rev integer, p_path text)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare r public.content_v2_releases;
begin
  select * into r from public.content_v2_releases x where x.module_id = p_module for update;
  if r.module_id is null then raise exception 'no_v2_release %', p_module; end if;
  if p_path is not null and p_rev is distinct from r.rev then raise exception 'rev_changed: files %, database %', p_rev, r.rev; end if;
  if p_path is not null and p_path not like 'v2/m/' || p_module || '/' || p_rev || '-%' then raise exception 'bad_path %', p_path; end if;
  update public.content_v2_releases set cdn_path = p_path, cdn_rev = case when p_path is null then null else p_rev end, updated_at = now() where module_id = p_module;
  insert into public.content_v2_log (file, action, detail) values ('217', 'cdn_set', jsonb_build_object('module_id', p_module, 'rev', p_rev, 'path', p_path, 'before', r.cdn_path));
  return jsonb_build_object('ok', true, 'module_id', p_module, 'path', p_path, 'before', r.cdn_path);
end $f$;

create or replace function public.content_v2_rollout(p_percent integer)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare v_old jsonb;
begin
  if p_percent is null or p_percent not in (0, 5, 25, 100) then raise exception 'percent must be 0, 5, 25 or 100'; end if;
  select value into v_old from public.content_v2_settings where key = 'cdn_percent' for update;
  update public.content_v2_settings set value = to_jsonb(p_percent), updated_at = now() where key = 'cdn_percent';
  insert into public.content_v2_log (file, action, detail) values ('217', 'rollout', jsonb_build_object('from', v_old, 'to', p_percent));
  return jsonb_build_object('ok', true, 'from', v_old, 'to', p_percent, 'modules_ready',
    (select count(*) from public.content_v2_releases where state = 'live' and cdn_path is not null));
end $f$;

create or replace function public.content_v2_index(p_build integer)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
declare
  uid uuid := auth.uid(); v_tester boolean; v_pct int; v_min int; v_states text[]; v_mods bigint[];
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  v_tester := exists (select 1 from public.content_v2_testers t where t.user_id = uid);
  v_pct := coalesce((select (s.value #>> '{}')::int from public.content_v2_settings s where s.key = 'cdn_percent'), 0);
  v_min := coalesce((select (s.value #>> '{}')::int from public.content_v2_settings s where s.key = 'cdn_min_build'), 22);
  if not v_tester and (v_pct <= 0 or coalesce(p_build, 0) < v_min
       or ((hashtext(uid::text)::bigint % 100) + 100) % 100 >= v_pct) then
    return jsonb_build_object('enabled', false);
  end if;
  v_states := case when v_tester then array['v2_draft', 'v2'] else array['v2'] end;
  v_mods := array(select public.my_module_ids());
  return jsonb_build_object('enabled', true, 'tester', v_tester, 'art_manifest', 'v2/art/manifest.json',
    'modules', coalesce((
      select jsonb_object_agg(r.module_id::text, jsonb_build_object(
        -- a student reads the version that is online; a test account also gets a newer one that is not online yet (cdn_path null)
        'rev', case when v_tester then r.rev else r.cdn_rev end, 'state', r.state,
        'cdn_path', case when not v_tester or r.cdn_rev = r.rev then r.cdn_path end, 'counts', r.counts,
        'exams', exists (select 1 from public.content_v2_items i where i.module_id = r.module_id and i.kind = 'exam' and i.v2_state = any(v_states)),
        'chapters', coalesce((
          select jsonb_agg(jsonb_build_object('ref', z.chapter_ref, 'number', z.unit_number, 'title', z.unit_title, 'lessons', z.n)
                           order by z.unit_number, z.chapter_ref)
            from (select l.chapter_ref, min(l.unit_number) as unit_number, (array_agg(l.unit_title order by l.position))[1] as unit_title, count(*)::int as n
                    from public.learn_lessons l where l.module_id = r.module_id and l.v2_state = any(v_states) group by l.chapter_ref) z), '[]'::jsonb)))
        from public.content_v2_releases r
       where r.module_id = any(v_mods)
         and ((r.state = 'live' and r.cdn_path is not null) or (v_tester and r.state in ('draft', 'live')))), '{}'::jsonb));
end $f$;

revoke all on function public._content_v2_chapter(bigint, text, integer, text[]), public.content_v2_export(bigint, text),
  public.content_v2_cdn_set(bigint, integer, text), public.content_v2_rollout(integer), public.content_v2_index(integer) from public, anon, authenticated;
grant execute on function public.content_v2_export(bigint, text), public.content_v2_cdn_set(bigint, integer, text), public.content_v2_rollout(integer) to service_role;
grant execute on function public.content_v2_index(integer) to authenticated;
commit;

select x.*, (x.functions = 5 and x.rights_ok and x.old_percent = '0'::jsonb) as ready from (select
  (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('_content_v2_chapter', 'content_v2_export', 'content_v2_cdn_set', 'content_v2_rollout', 'content_v2_index')) as functions,
  (has_function_privilege('authenticated', 'public.content_v2_index(integer)', 'execute') and not has_function_privilege('anon', 'public.content_v2_index(integer)', 'execute')
   and not has_function_privilege('authenticated', 'public.content_v2_rollout(integer)', 'execute') and not has_function_privilege('authenticated', 'public.content_v2_export(bigint, text)', 'execute')
   and not has_function_privilege('authenticated', 'public.content_v2_cdn_set(bigint, integer, text)', 'execute')) as rights_ok,
  (select value from public.content_v2_settings where key = 'cdn_percent') as cdn_percent,
  (select value from public.content_v2_settings where key = 'cdn_min_build') as cdn_min_build,
  (select value from public.content_v2_settings where key = 'percent') as old_percent) x;
