-- LOCAL TEST ONLY (throw-away Postgres, copy of the 89 test db): what 91/92 need. Never on Supabase.
-- Live stream codes are upper case (file 50: 'SE', 'M'); the 89 shim used 'se' by mistake.
update public.kl_bac_streams set code = 'SE' where code = 'se'; -- (older copies of the 89 db)
insert into public.kl_bac_streams values ('M', 75);
create table public.kl_offers (speciality_id int not null, year text not null, enabled boolean not null default true);
insert into public.kl_offers values (74, '3AS', true);
create or replace function public._is_offered(p_spec int, p_year text) returns boolean language sql stable as $$
  select exists (select 1 from public.kl_offers where speciality_id = p_spec and year = p_year and enabled) $$;
create table public.study_modules (id int primary key, speciality_id int, name text);
insert into public.study_modules values (3001, 74, 'SVT'), (3002, 74, 'PHY'), (3003, 74, 'CHEM'), (3004, 74, 'MATH'),
  (3011, 75, 'M SVT'), (3012, 75, 'M PHY'), (3013, 75, 'M CHEM'), (3014, 75, 'M MATH');
create table public.module_content_versions (module_id int not null, version int, cdn_path text, cdn_version int);
insert into public.module_content_versions
  select id, 2, 'v1/modules/' || id || '/manifest.v2.json', 2 from public.study_modules;
insert into public.app_config (key, value) values ('bac_subjects', '{"se":[{"key":"svt","modules":[3001],"coef":6},
  {"key":"math","modules":[3004],"coef":5},{"key":"phys","modules":[3002,3003],"coef":5}]}');
-- get_onboarding_options: only the bac part (file 50 shape)
create or replace function public.get_onboarding_options() returns jsonb language sql stable security definer
set search_path = public as $$
  select jsonb_build_object('bac', jsonb_build_object('streams', coalesce((select jsonb_agg(jsonb_build_object(
    'code', b.code, 'id', b.speciality_id, 'active', public._is_offered(b.speciality_id, '3AS')))
    from public.kl_bac_streams b), '[]'::jsonb))) $$;
grant execute on function public.get_onboarding_options() to authenticated;
grant select on all tables in schema public to authenticated;
