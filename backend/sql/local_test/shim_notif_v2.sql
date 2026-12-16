-- LOCAL TEST ONLY (throw-away Postgres): what 150-158 (Notifications V2) need on top of the push chain
-- (shim_push121 -> 115 -> 119 -> 121 -> 123 -> 125 -> 127 -> 129 -> 131). Never run on Supabase.
-- Production facts copied from the repo: register_push_token / unregister_push_token (03_V1_FUNCTIONS.sql:827-843),
-- push_dead_tokens (64_PUSH.sql), profiles.username (89) + speciality_id (02), kl_bac_streams (50),
-- study_daily active_seconds / cards_reviewed (02), kl_daily5_results done_at / stream (75), study_stats (03).

create or replace function public.register_push_token(p_token text, p_platform text default 'android')
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if p_token is null or char_length(p_token) < 20 then raise exception 'invalid_token'; end if;
  insert into public.push_tokens (token, user_id, platform, updated_at)
  values (p_token, auth.uid(), coalesce(nullif(p_platform, ''), 'android'), now())
  on conflict (token) do update
    set user_id = excluded.user_id, platform = excluded.platform, updated_at = now();
end $$;
revoke all on function public.register_push_token(text, text) from public, anon;
grant execute on function public.register_push_token(text, text) to authenticated;

create or replace function public.push_dead_tokens(p_tokens text[])
returns int
language sql
security definer
set search_path to 'public'
as $function$
  with d as (delete from public.push_tokens where token = any(coalesce(p_tokens, '{}')) returning 1)
  select count(*)::int from d
$function$;
revoke all on function public.push_dead_tokens(text[]) from public, anon, authenticated;
grant execute on function public.push_dead_tokens(text[]) to service_role;

alter table public.profiles add column if not exists username text;
alter table public.profiles add column if not exists speciality_id int;
create table if not exists public.kl_bac_streams (code text primary key, speciality_id integer not null unique,
  position smallint not null);
insert into public.kl_bac_streams values ('SE', 74, 1), ('M', 75, 2), ('MTM', 76, 3), ('GE', 77, 4), ('LP', 78, 5),
  ('LE', 79, 6) on conflict do nothing;
alter table public.study_daily add column if not exists active_seconds integer not null default 0;
alter table public.study_daily add column if not exists cards_reviewed integer not null default 0;
alter table public.kl_daily5_results add column if not exists done_at timestamptz;
alter table public.kl_daily5_results add column if not exists stream text;
create unique index if not exists study_daily_pk on public.study_daily (user_id, day);
create unique index if not exists kl_daily5_results_pk on public.kl_daily5_results (user_id, day);
create table if not exists public.study_stats (user_id uuid primary key);
alter table public.study_stats add column if not exists current_streak int not null default 0;
alter table public.study_stats add column if not exists last_active_date date;

-- 14 students (the push chain made 6); usernames are made-up test handles of this LOCAL database only
insert into public.profiles (id, preferred_language)
select ('00000000-0000-0000-0000-0000000000' || lpad(i::text, 2, '0'))::uuid, (array['ar', 'fr', 'en'])[1 + i % 3]
  from generate_series(7, 14) i
on conflict do nothing;
-- the founder's id as written in 155 (local copy only)
insert into public.profiles (id, preferred_language) values ('83c13571-69e7-4a3c-be8b-c0a2cc005adb', 'fr') on conflict do nothing;
update public.profiles set username = 'local_user_' || right(id::text, 2),
  speciality_id = case when right(id::text, 1)::int % 2 = 0 then 74 else 75 end;
-- a get_notification_templates look-alike (the live text is not in the repo; 150 reads the real one)
create or replace function public.get_notification_templates()
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'lang', lang, 'title', title, 'body', body,
    'weight', weight)), '[]'::jsonb) from public.kl_notification_templates where enabled $$;
insert into public.kl_notification_templates (kind, lang, title, body) values
  ('story_qotd', 'en', '{name}, today''s question is ready', 'One quick question from {module}.'),
  ('story_qotd', 'fr', '{name}, la question du jour est prête', 'Une question rapide en {module}.'),
  ('comeback', 'fr', 'Fhemt', 'Tes cartes t''attendent.');
