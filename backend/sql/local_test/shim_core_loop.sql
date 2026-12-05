-- LOCAL TEST ONLY (throw-away Postgres). Minimal stand-ins for the production objects that
-- 75/76 touch, with the live function texts of 1 Dec 2026 (founder's export). Never run on Supabase.
create schema if not exists auth;
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role; end if;
end $$;
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claims', true)::json ->> 'sub', '')::uuid $$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;

create table public.profiles (id uuid primary key, study_goal_minutes int default 30);
insert into public.profiles (id) values ('00000000-0000-0000-0000-000000000001'), ('00000000-0000-0000-0000-000000000002');
create table public.app_config (key text primary key, value jsonb not null, updated_at timestamptz not null default now());
create table public.study_stats (user_id uuid primary key references public.profiles(id), xp int not null default 0,
  current_streak int not null default 0, longest_streak int not null default 0, last_active_date date);
create table public.study_daily (user_id uuid not null references public.profiles(id) on delete cascade, day date not null,
  active_seconds int not null default 0, cards_reviewed int not null default 0, xp int not null default 0, primary key (user_id, day));
create table public.user_reminder_state (user_id uuid primary key references public.profiles(id) on delete cascade,
  last_active_at timestamptz not null default now(), step smallint not null default 0);
create table public.kl_user_streak (user_id uuid primary key references public.profiles(id) on delete cascade,
  freezes int not null default 0, last_freeze_on date, last_freeze_days int, last_repair_on date,
  week_freezes int not null default 0, updated_at timestamptz not null default now());
create table public.client_ops (user_id uuid not null references public.profiles(id) on delete cascade, op_id uuid not null,
  kind text not null, status text not null default 'applied' check (status in ('applied', 'rejected')), message text,
  created_at timestamptz not null default now(), primary key (user_id, op_id));
grant usage on schema public to authenticated;
grant select, insert on public.client_ops to authenticated;

create or replace function public.algiers_today() returns date language sql stable as $$
  select (now() at time zone 'Africa/Algiers')::date $$;
create or replace function public._cfg_int(p_key text, p_default integer) returns integer language sql stable security definer
  set search_path to 'public' as $$
  select coalesce((select (c.value #>> '{}')::int from public.app_config c where c.key = p_key), p_default) $$;
create or replace function public._clamp_at(p_at timestamptz) returns timestamptz language sql stable set search_path = public as $$
  select least(now(), greatest(now() - interval '14 days', coalesce(p_at, now()))) $$;
create or replace function public._op_at(pl jsonb) returns timestamptz language sql stable set search_path = public as $$
  select public._clamp_at(case
    when (pl ->> 'at') ~ '^[0-9]{4}-[01][0-9]-[0-3][0-9]T[0-2][0-9]:[0-5][0-9]:[0-5][0-9](\.[0-9]{1,9})?(Z|[+-][0-2][0-9]:?[0-5][0-9])?$'
    then (pl ->> 'at')::timestamptz end) $$;
-- other op kinds only need to exist for the test's own branches
create or replace function public._coins_after_op(p_uid uuid, p_op uuid, p_kind text, pl jsonb) returns integer
  language sql security definer as $$ select 0 $$;
