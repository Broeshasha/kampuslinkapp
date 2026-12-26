-- LOCAL TEST ONLY (throw-away Postgres): what 200-203 (Study Buddy) need on top of the notif chain (run_notif_v2.sh).
-- Shapes copied from 02 / 68 / 77 / 93. Never run on Supabase.
create or replace function public.algiers_today() returns date language sql stable as $$ select (now() at time zone 'Africa/Algiers')::date $$;
alter table public.study_daily add column if not exists answers int not null default 0;
alter table public.study_daily add column if not exists episodes int not null default 0;
alter table public.study_daily add column if not exists live_sessions int not null default 0;
create table if not exists public.kl_streak_pause_days (day date primary key, reason text not null);
create table if not exists public.kl_live_games (game_id text primary key, n int not null default 0);
create table if not exists public.live_results (
  game_id text not null references public.kl_live_games(game_id), user_id uuid not null references public.profiles(id) on delete cascade,
  score int not null default 0, rank int not null, n int not null, correct_count int not null default 0,
  golden_ok boolean not null default false, xp int not null default 0, created_at timestamptz not null default now(),
  primary key (game_id, user_id));
create table if not exists public.blocked_users (blocker_id uuid not null references public.profiles(id) on delete cascade,
  blocked_id uuid not null references public.profiles(id) on delete cascade, created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id));
create or replace function public._is_guest() returns boolean language sql stable set search_path = public as $$
  select coalesce((nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'is_anonymous')::boolean, false) $$;
alter table public.profiles add column if not exists is_admin boolean not null default false;
-- shim_notif_v2.sql stops at its username update (the founder id ends with a letter): do it here
update public.profiles set username = 'Local_User_' || right(id::text, 2), speciality_id = 74 where username is null;
alter table public.kl_daily5_results add column if not exists score smallint, add column if not exists seconds integer;
-- 204 (Notes): columns of 01/03/77 that the notif chain does not make
alter table public.profiles add column if not exists created_at timestamptz not null default now() - interval '30 days';
create table if not exists public.learn_lesson_progress (user_id uuid not null references public.profiles(id) on delete cascade, lesson_id bigint not null,
  score int, completed_at timestamptz default now(), primary key (user_id, lesson_id));
do $d$ begin if to_regprocedure('public.is_admin()') is null then
  execute $x$create function public.is_admin() returns boolean language sql stable security definer set search_path = public as
    'select coalesce((select p.is_admin from public.profiles p where p.id = auth.uid()), false)'$x$; end if; end $d$;
insert into public.profiles (id, preferred_language, username, speciality_id, is_admin) values ('00000000-0000-0000-0000-0000000000ad', 'fr', 'local_admin', 74, true) on conflict do nothing;
