-- Minimal copy of the production objects that files 66/67 use. LOCAL TEST DATABASE ONLY.
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin; end if;
end $$;
create table public.profiles (id uuid primary key, preferred_language text);
create table public.push_tokens (
  token text primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  platform text not null default 'android',
  updated_at timestamptz not null default now()
);
-- Supabase gives these by default; the files must take them away again.
grant select, insert, update, delete on all tables in schema public to anon, authenticated;
alter default privileges in schema public grant select, insert, update, delete on tables to anon, authenticated;
alter default privileges in schema public grant execute on functions to anon, authenticated;
insert into public.profiles values ('00000000-0000-0000-0000-000000000001', 'fr'), ('00000000-0000-0000-0000-000000000002', 'ar');
