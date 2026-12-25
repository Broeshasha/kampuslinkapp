-- 213_ROLLBACK_TM_TECHNOLOGY.sql  (only if the advisor says so). Puts back the text of my_module_ids() from before 213 and
-- closes the two option functions. The module rows, names and choices STAY (nothing is deleted); 3016-3019 then show in every TM
-- student's module list, but still without any published lesson. REFUSES while a technology module is open for students.
-- Expected result: list_before_213 = true | students_can_call = false
begin;
do $chk$ declare h text; begin
  if exists (select 1 from public.content_v2_releases where module_id between 3016 and 3019 and state = 'live') then
    raise exception '213 ROLLBACK STOPPED: a technology module is live. Run content_v2_set_state(module, ''off'') first. Nothing changed.'; end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids';
  if h is distinct from 'fa6b73dde95ffdf8495d22c8daf17beb' and h is distinct from 'f47468e5c5c237afbefd40813eb05137' then
    raise exception '213 ROLLBACK STOPPED: my_module_ids is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h; end if;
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
$function$;

do $r$ begin
  if to_regprocedure('public.set_my_tech_option(text)') is not null then
    revoke execute on function public.get_my_tech_option(), public.set_my_tech_option(text) from authenticated; end if;
end $r$;
commit;
select (select md5(replace(prosrc, chr(13), '')) = 'fa6b73dde95ffdf8495d22c8daf17beb' from pg_proc where proname = 'my_module_ids' and pronamespace = 'public'::regnamespace) as list_before_213,
       has_function_privilege('authenticated', 'public.set_my_tech_option(text)', 'execute') as students_can_call;
