-- LOCAL TEST ONLY (copy of the 107 test db): what 109/110 need. Never on Supabase.
create table if not exists public.domains (id int primary key, code text unique);
insert into public.domains values (1, 'bac') on conflict do nothing;
update public.study_modules set domain_id = 1 where id between 3001 and 3014;
insert into public.specialities values (76, 1), (78, 1) on conflict do nothing;
insert into public.kl_bac_streams values ('MTM', 76), ('LP', 78) on conflict do nothing;
create table if not exists public.kl_module_meta (module_id bigint primary key, name_i18n jsonb, display_name text,
  updated_at timestamptz default now());
create table if not exists public.learn_lessons (id bigserial primary key, module_id bigint);
alter table public.study_modules add column if not exists semester smallint, add column if not exists ue_category text;
