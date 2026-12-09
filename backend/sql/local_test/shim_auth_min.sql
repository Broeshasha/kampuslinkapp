-- LOCAL TEST ONLY: the smallest Supabase look-alike (roles, auth.uid(), profiles). Never on Supabase.
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
end $$;
create schema if not exists auth;
create or replace function auth.uid() returns uuid language sql stable as
  $$ select nullif(current_setting('request.jwt.claims', true)::json ->> 'sub', '')::uuid $$;
grant usage on schema auth to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;
create table if not exists public.profiles (id uuid primary key);
insert into public.profiles values ('00000000-0000-0000-0000-000000000001'), ('00000000-0000-0000-0000-000000000002') on conflict do nothing;
grant usage on schema public to anon, authenticated;
