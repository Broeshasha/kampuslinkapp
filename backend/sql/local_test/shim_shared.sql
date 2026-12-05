-- LOCAL TEST ONLY (copy of the 91 test db): what 99/100 need. Never on Supabase.
create table if not exists public.specialities (id int primary key, domain_id int);
insert into public.specialities values (74, 1), (75, 1) on conflict do nothing;
create table if not exists public.kl_module_links (module_id bigint not null, speciality_id int not null, primary key (module_id, speciality_id));
create table if not exists public.kl_module_hidden (module_id bigint primary key);
alter table public.study_modules add column if not exists academic_year text default '3AS',
  add column if not exists domain_id int, add column if not exists university_id int;
insert into public.study_modules (id, speciality_id, name) values (3005, 74, 'HG'), (3006, 74, 'PHILO'), (3007, 74, 'ENG');
insert into public.module_content_versions select id, 2, 'v1/modules/' || id || '/manifest.v2.json', 2 from public.study_modules where id in (3005, 3006, 3007);

-- live text of my_module_ids (CONTENT_FUNCTIONS_2026-11-15)
CREATE OR REPLACE FUNCTION public.my_module_ids()
 RETURNS SETOF bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
grant execute on function public.my_module_ids() to authenticated;
