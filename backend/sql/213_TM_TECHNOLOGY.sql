-- 213_TM_TECHNOLOGY.sql  (founder 25 Dec 2026; advisor: ask the option once)
--
-- What it does (no DROP, nothing deleted, no lesson touched):
--   1) study_modules 3016 civil, 3017 electrical, 3018 mechanical, 3019 process: owned by TM (speciality 76), same
--      domain / year / semester as TM maths 3015 (file 143 kept these ids free), and their names in kl_module_meta.
--   2) New closed table kl_tech_options: the option each TM student chose (one row per student; deleted with the account).
--   3) get_my_tech_option() / set_my_tech_option(option): the app asks ONCE; the student can change it later in settings.
--   4) my_module_ids(): ONE extra condition. 3016-3019 are in a student's list only when it is the option they chose.
--      Test accounts (content_v2_testers) see all four. Every other module: exactly as today.
-- Students see NOTHING yet: the modules have no published lesson, and V2 lessons are read by test accounts only.
-- STOPS (changes nothing) if 143 has not run, MTM is not 76, an id 3016-3019 is used by something else, or
-- my_module_ids() is not the known text. Safe to run twice.
-- Test: 214_TEST_TM_TECHNOLOGY.sql. Rollback: 213_ROLLBACK_TM_TECHNOLOGY.sql.
-- Expected result: modules = 4 | names = 4 | rights_ok = true | list_updated = true | ready = true
begin;
set local lock_timeout = '5s';

do $chk$
declare h text; v_bad text;
begin
  if to_regclass('public.content_v2_log') is null or to_regclass('public.content_v2_testers') is null
     or not exists (select 1 from public.study_modules where id = 3015 and speciality_id = 76) then
    raise exception '213 STOPPED: run 139 to 143 first. Nothing changed.'; end if;
  if (select speciality_id from public.kl_bac_streams where code = 'MTM') is distinct from 76 then
    raise exception '213 STOPPED: stream MTM is not speciality 76. Nothing changed. Send this line to Claude.'; end if;
  select string_agg(m.id || ' = "' || coalesce(m.name, '') || '"', ', ') into v_bad from public.study_modules m
   where m.id between 3016 and 3019 and not (m.speciality_id = 76 and m.university_id is null and m.name like 'TECH%');
  if v_bad is not null then raise exception '213 STOPPED: id already used in production (%). Nothing changed. Send this line to Claude.', v_bad; end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids';
  if h is distinct from 'fa6b73dde95ffdf8495d22c8daf17beb' and h is distinct from 'f47468e5c5c237afbefd40813eb05137' then
    raise exception '213 STOPPED: my_module_ids is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h; end if;
end $chk$;

create table if not exists public.kl_tech_options (
  user_id    uuid primary key references public.profiles(id) on delete cascade,
  option     text not null check (option in ('civil', 'electrical', 'mechanical', 'process')),
  module_id  bigint not null references public.study_modules(id),
  chosen_at  timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.kl_tech_options enable row level security;      -- no policy: functions only
revoke all on public.kl_tech_options from public, anon, authenticated;
grant all on public.kl_tech_options to service_role;

do $m$
declare r record; n int;
begin
  for r in select * from (values
      (3016::bigint, 'TECH_CIVIL',      '{"ar":"التكنولوجيا: هندسة مدنية","fr":"Technologie : génie civil","en":"Technology: civil engineering"}'::jsonb),
      (3017::bigint, 'TECH_ELECTRICAL', '{"ar":"التكنولوجيا: هندسة كهربائية","fr":"Technologie : génie électrique","en":"Technology: electrical engineering"}'::jsonb),
      (3018::bigint, 'TECH_MECHANICAL', '{"ar":"التكنولوجيا: هندسة ميكانيكية","fr":"Technologie : génie mécanique","en":"Technology: mechanical engineering"}'::jsonb),
      (3019::bigint, 'TECH_PROCESS',    '{"ar":"التكنولوجيا: هندسة الطرائق","fr":"Technologie : génie des procédés","en":"Technology: process engineering"}'::jsonb)) as t(id, code, names) loop
    insert into public.study_modules (id, domain_id, speciality_id, university_id, academic_year, semester, ue_category, name)
    select r.id, s.domain_id, 76, null, s.academic_year, s.semester, s.ue_category, r.code from public.study_modules s where s.id = 3015
    on conflict (id) do nothing;
    get diagnostics n = row_count;
    if n > 0 then insert into public.content_v2_log (file, action, detail) values ('213', 'study_module', jsonb_build_object('module_id', r.id)); end if;
    insert into public.kl_module_meta (module_id, name_i18n, display_name, icon, color)
    values (r.id, r.names, r.names ->> 'fr', null, '#5F7A1A') on conflict (module_id) do nothing;
    get diagnostics n = row_count;
    if n > 0 then insert into public.content_v2_log (file, action, detail) values ('213', 'module_meta', jsonb_build_object('module_id', r.id)); end if;
  end loop;
end $m$;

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

create or replace function public.get_my_tech_option()
returns jsonb language plpgsql stable security definer set search_path = public as $f$
declare uid uuid := auth.uid(); v_tm boolean; v_opt text;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  v_tm := exists (select 1 from public.profiles p where p.id = uid and p.speciality_id = 76 and p.academic_year = '3AS');
  if v_tm then select o.option into v_opt from public.kl_tech_options o where o.user_id = uid; end if;
  -- asked only when at least one technology module is really open for students
  return jsonb_build_object('tm', v_tm, 'option', v_opt, 'options', jsonb_build_array('civil', 'electrical', 'mechanical', 'process'),
    'needed', v_tm and v_opt is null and (
       exists (select 1 from public.content_v2_releases r where r.module_id between 3016 and 3019 and r.state = 'live')
       or exists (select 1 from public.content_v2_testers t where t.user_id = uid)));
end $f$;

create or replace function public.set_my_tech_option(p_option text)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare uid uuid := auth.uid(); v_mod bigint;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  v_mod := case p_option when 'civil' then 3016 when 'electrical' then 3017 when 'mechanical' then 3018 when 'process' then 3019 end;
  if v_mod is null then return jsonb_build_object('ok', false, 'error', 'bad_option'); end if;
  if not exists (select 1 from public.profiles p where p.id = uid and p.speciality_id = 76 and p.academic_year = '3AS') then
    return jsonb_build_object('ok', false, 'error', 'not_tm'); end if;
  insert into public.kl_tech_options (user_id, option, module_id) values (uid, p_option, v_mod)
  on conflict (user_id) do update set option = excluded.option, module_id = excluded.module_id, updated_at = now();
  return jsonb_build_object('ok', true, 'option', p_option);
end $f$;
revoke all on function public.get_my_tech_option(), public.set_my_tech_option(text) from public, anon;
grant execute on function public.get_my_tech_option(), public.set_my_tech_option(text) to authenticated;

commit;

select x.*, (x.modules = 4 and x.names = 4 and x.rights_ok and x.list_updated) as ready from (select
  (select count(*) from public.study_modules where id between 3016 and 3019 and speciality_id = 76) as modules,
  (select count(*) from public.kl_module_meta where module_id between 3016 and 3019) as names,
  (not has_table_privilege('authenticated', 'public.kl_tech_options', 'select')
   and has_function_privilege('authenticated', 'public.set_my_tech_option(text)', 'execute')
   and not has_function_privilege('anon', 'public.set_my_tech_option(text)', 'execute')) as rights_ok,
  (select md5(replace(prosrc, chr(13), '')) = 'f47468e5c5c237afbefd40813eb05137' from pg_proc where proname = 'my_module_ids' and pronamespace = 'public'::regnamespace) as list_updated) x;
