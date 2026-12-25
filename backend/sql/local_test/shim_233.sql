-- LOCAL ONLY: what get_onboarding_options and 233 need, on top of the notif + social chain.
create table if not exists public.specialities (id int primary key, name text, year_system text default 'bac', learn_enabled boolean default true);
insert into public.specialities (id, name) values (74,'SE'),(75,'M'),(76,'MTM'),(77,'GE'),(78,'LP'),(79,'LE') on conflict do nothing;
create table if not exists public.kl_speciality_meta (speciality_id int primary key, name_i18n jsonb, display_name text);
insert into public.kl_speciality_meta select id, jsonb_build_object('fr', name || ' fr', 'en', name || ' en', 'ar', name || ' ar'), name from public.specialities on conflict do nothing;
create table if not exists public.kl_offers (speciality_id int not null, year text not null, enabled boolean not null default true, created_at timestamptz default now(), primary key (speciality_id, year));
insert into public.kl_offers values (74,'3AS',true),(75,'3AS',true),(76,'3AS',true),(77,'3AS',false) on conflict do nothing;
create table if not exists public.kl_study_levels (year_system text, year text, position int, semesters int[], label jsonb);
insert into public.kl_study_levels values ('bac','3AS',3,'{}','{}');
create table if not exists public.universities (id int primary key, name text, city text, wilaya_id int);
create table if not exists public.kl_waitlist (user_id uuid primary key, speciality_id int, speciality_text text, year text, university_id int, created_at timestamptz default now());
insert into public.kl_waitlist (user_id, speciality_id, year) values ('00000000-0000-0000-0000-000000000003', 78, '3AS'), ('00000000-0000-0000-0000-000000000004', 1, 'L1') on conflict do nothing;
create or replace function public._is_offered(p_speciality int, p_year text) returns boolean language sql stable as $$ select exists (select 1 from public.kl_offers where speciality_id = p_speciality and year = p_year and enabled) $$;
create or replace function public._speciality_name(p int) returns text language sql stable as $$ select name from public.specialities where id = p $$;
create or replace function public._levels_for(p_speciality integer) returns setof public.kl_study_levels language sql stable as $$ select l.* from public.kl_study_levels l where l.year_system = 'bac' $$;
