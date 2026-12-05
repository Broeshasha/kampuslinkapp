-- Minimal copy of the production objects that file 68 uses. LOCAL TEST DATABASE ONLY.
-- Run order: this file, then the real _touch_activity from 59 (lines 33-95), then 68, then 68_TEST.
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin; end if;
end $$;
create schema if not exists auth;
create or replace function auth.uid() returns uuid language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''),
                  (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'))::uuid
$$;
create table public.profiles (id uuid primary key, username text, preferred_language text,
  track text not null default 'univ', bac_stream text, wilaya_code smallint);
create table public.app_config (key text primary key, value jsonb not null, updated_at timestamptz not null default now());
create table public.kl_shop_items (id text primary key, kind text not null);
create table public.kl_user_inventory (user_id uuid references public.profiles(id), item_id text references public.kl_shop_items(id),
  equipped boolean not null default false, acquired_at timestamptz not null default now(), primary key (user_id, item_id));
create table public.study_stats (user_id uuid primary key references public.profiles(id), xp bigint not null default 0,
  current_streak int not null default 0, longest_streak int not null default 0, last_active_date date);
create table public.study_daily (user_id uuid references public.profiles(id), day date, xp int not null default 0,
  primary key (user_id, day));
create table public.kl_user_streak (user_id uuid primary key, freezes int not null default 0, last_freeze_on date,
  last_freeze_days int, updated_at timestamptz not null default now());
create table public.user_reminder_state (user_id uuid primary key, last_active_at timestamptz not null default now(),
  step smallint not null default 0);
create function public.algiers_today() returns date language sql stable as $$ select (now() at time zone 'Africa/Algiers')::date $$;
create function public._cfg_int(p_key text, p_default int) returns int language sql stable as $f$
  select coalesce((select (c.value #>> '{}')::int from public.app_config c where c.key = p_key), p_default) $f$;
-- Supabase default grants (the file must take them away again)
grant usage on schema public to anon, authenticated, service_role;
grant select, insert, update, delete on all tables in schema public to anon, authenticated;
alter default privileges in schema public grant select, insert, update, delete on tables to anon, authenticated;
alter default privileges in schema public grant execute on functions to anon, authenticated;
insert into public.profiles (id, username, track, bac_stream, wilaya_code) values
  ('00000000-0000-0000-0000-000000000001', 'amine_se', 'bac', 'SE', 16),
  ('00000000-0000-0000-0000-000000000002', null, 'univ', null, null);
insert into public.kl_shop_items values ('frame_gold', 'frame');
insert into public.kl_user_inventory (user_id, item_id, equipped) values ('00000000-0000-0000-0000-000000000001', 'frame_gold', true);
