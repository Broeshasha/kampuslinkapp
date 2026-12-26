-- 274_ISLAMIC_OPEN.sql  (Islamic sciences 3028 for every stream)
-- DO NOT RUN. ONLY WHEN THE FOUNDER SAYS SO IN WRITING, after a teacher has read the chapters (founder, 26 Dec 2026).
-- BEFORE (the lock of 270 still hides it from every student): content_v2_set_state(3028, 'v2'), v2_export.py, v2_cdn_publish.py --founder-opens 3028
--   --upload (LP_IMPORT_STEPS.md, part 6). This file checks that this is done, then opens.
--
-- What it does (nothing deleted, no lesson touched):
--   1) Links 3028 to SE, M, TM (MTM), GE and LE, each only if that stream exists. LP owns the module and needs no link.
--   2) Brain: Islamic sciences, coefficient 2, for each stream that has a coefficient list (se, m, mtm, ge, lp). Daily 5 is NOT changed (separate step).
--   3) my_module_ids(): the lock goes away, the text is again exactly the text of file 227.
-- EFFECT: every student of every OPEN stream has a new subject at the next refresh: lessons in build 22 or later; builds 18 to 21 do not read them.
-- STOPS (changes nothing) if 3028 is not live, its files are not online for the current version, V2 is not at 100 %, or my_module_ids is not the known text.
-- Safe to run twice. Afterwards do not run 270 again; tests 271 and 273 fail then (expected).
-- Test: 275_TEST_ISLAMIC_OPEN.sql. Rollback: 274_ROLLBACK_ISLAMIC_OPEN.sql (hides it again for everybody).
-- Expected result: islamic_live = true | lock_removed = true | streams_without_it = 0 | brain_missing = 0 | ready = true (streams_open = information)
begin;
set local lock_timeout = '5s';
do $chk$ begin
  if (select speciality_id from public.study_modules where id = 3028) is distinct from 78 then raise exception '274 STOPPED: run 270 first. Nothing changed.'; end if;
  if not exists (select 1 from public.content_v2_releases r where r.module_id = 3028 and r.state = 'live' and r.cdn_path is not null and r.cdn_rev = r.rev
                   and exists (select 1 from public.learn_lessons l where l.module_id = 3028 and l.v2_state = 'v2')) then
    raise exception '274 STOPPED: 3028 is not live with its newest files on the CDN. Nothing changed.'; end if;
  if (select value from public.content_v2_settings where key = 'cdn_percent') is distinct from '100'::jsonb then raise exception '274 STOPPED: V2 is not open for 100 %% of the students. Nothing changed.'; end if;
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') not in ('1c111c9872ea496f2af481f458bb63ea', '144a70125123064555198b1c301e5da9') then
    raise exception '274 STOPPED: my_module_ids is not the known text (%). Nothing changed. Send this line to Claude.', (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids'); end if;
end $chk$;
with ins as (
  insert into public.kl_module_links (module_id, speciality_id)
  select 3028, b.speciality_id from public.kl_bac_streams b where b.code in ('SE', 'M', 'MTM', 'GE', 'LE')
     and not exists (select 1 from public.kl_module_links l where l.module_id = 3028 and l.speciality_id = b.speciality_id)
  returning module_id, speciality_id)
insert into public.content_v2_log (file, action, detail) select '274', 'module_link', jsonb_build_object('module_id', module_id, 'speciality_id', speciality_id) from ins;
update public.brain_settings b set updated_at = now(), value = (
    select jsonb_object_agg(e.key, case when jsonb_typeof(e.value) = 'array' and not (e.value @> '[{"key":"islamic"}]'::jsonb) then e.value || '[{"key":"islamic","modules":[3028],"coef":2}]'::jsonb else e.value end) from jsonb_each(b.value) e)
 where b.key = 'bac_subjects';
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
commit;
select x.*, (x.islamic_live and x.lock_removed and x.streams_without_it = 0 and x.brain_missing = 0) as ready from (select
  exists (select 1 from public.content_v2_releases where module_id = 3028 and state = 'live' and cdn_path is not null and cdn_rev = rev) as islamic_live,
  (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') = '1c111c9872ea496f2af481f458bb63ea' as lock_removed,
  (select count(*) from public.kl_bac_streams b where b.code in ('SE', 'M', 'MTM', 'GE', 'LE') and not exists (select 1 from public.kl_module_links l where l.module_id = 3028 and l.speciality_id = b.speciality_id)) as streams_without_it,
  (select count(*) from public.brain_settings b, jsonb_each(b.value) e where b.key = 'bac_subjects' and jsonb_typeof(e.value) = 'array' and not (e.value @> '[{"key":"islamic"}]'::jsonb)) as brain_missing,
  (select string_agg(b.code, ', ' order by b.position) from public.kl_bac_streams b where exists (select 1 from public.kl_offers o where o.speciality_id = b.speciality_id and o.enabled)) as streams_open) x;
