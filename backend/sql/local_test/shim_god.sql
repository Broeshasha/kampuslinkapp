-- LOCAL TEST ONLY (run after shim_content_v2.sql): the extra tables God mode reads + DEMO rows (made-up students
-- 'demo', never real). Shapes copied from the repo files that created them (113, 151, 153, 160, 171, 75, 68, 85, 129).
do $r$ begin
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin; end if;
end $r$;
create or replace function public.algiers_today() returns date language sql stable as $f$ select (now() at time zone 'Africa/Algiers')::date $f$;
alter table public.profiles add column if not exists created_at timestamptz not null default now();
alter table public.profiles add column if not exists is_admin boolean not null default false;
update public.profiles set created_at = now() - interval '200 days';
insert into public.profiles (id, track, is_admin, created_at) values ('00000000-0000-0000-0000-0000000000a1', 'bac', true, now() - interval '300 days');

create table public.brain_settings (key text primary key, value jsonb not null, updated_at timestamptz not null default now());
insert into public.brain_settings (key, value) values ('mode', '"testers"'), ('home_ranker', '"off"'), ('notif_planner', '"shadow"'),
  ('stage4_models', '{"calibration": "shadow", "fsrs": "shadow", "bandit": "shadow", "dropout": "shadow"}');
create table public.content_v2_settings (key text primary key, value jsonb not null, updated_at timestamptz not null default now());
insert into public.content_v2_settings values ('percent', '0');
create table public.content_v2_log (id bigint generated always as identity primary key, file text not null,
  action text not null, detail jsonb not null default '{}'::jsonb, at timestamptz not null default now());
create table public.content_v2_releases (module_id bigint primary key, rev int not null default 0, state text not null default 'draft');
insert into public.content_v2_releases values (3004, 3, 'live'), (3006, 1, 'live'), (3008, 1, 'draft');
insert into public.app_config (key, value) values ('notif_v2', '{"mode": "on"}'), ('nb_server_reminder', '{"enabled": false}'),
  ('notif_v2_held', '["challenge"]');

create table public.kl_autopilot_alerts (key text not null, day date not null default public.algiers_today(), text text not null default '',
  fixed boolean not null default false, created_at timestamptz not null default now(), primary key (key, day));
insert into public.kl_autopilot_alerts (key, day, text, fixed, created_at) values
  ('tg_poll', public.algiers_today() - 1, 'Telegram: today''s 13:00 poll was not posted yet. Nothing to do.', true, now() - interval '1 day'),
  ('horizon_short', public.algiers_today() - 3, 'Content is prepared only until 2027-01-20 (should be 60 days ahead).', false, now() - interval '3 days');
create table public.kl_daily5_results (user_id uuid, day date, stream text, score smallint, seconds int, done_at timestamptz, primary key (user_id, day));
create table public.kl_push_log (user_id uuid, day date, kind text, sent_at timestamptz default now());
create table public.kl_channel_push_log (day date);
insert into public.kl_channel_push_log values (public.algiers_today() - 1);
create table public.kl_notif_sends (id bigint generated always as identity primary key, user_id uuid, day date, kind text, status text);
create table public.kl_notif_daily_stats (day date not null, kind text not null, form text not null default '', variant_id text not null default '',
  status text not null, reason text not null default '', test boolean not null default false, n int not null default 0,
  opened int not null default 0, studied_2h int not null default 0, primary key (day, kind, form, variant_id, status, reason, test));
create table public.kl_live_games (game_id text primary key, n int not null default 0, rows_saved int not null default 0,
  xp_total int not null default 0, finished_at timestamptz not null default now());
create table public.live_results (game_id text not null references public.kl_live_games(game_id), user_id uuid not null,
  score int not null default 0, rank int not null, n int not null, correct_count int not null default 0);
create table public.kl_question_stats (question_id bigint primary key, n int not null, wrong int not null, updated_at timestamptz not null default now());
create table public.reports (id bigint generated always as identity primary key, reporter_id uuid, target_type text, target_id text,
  reason text, details text, created_at timestamptz not null default now());
-- "Report a mistake" (48_B10: _apply_content_report): content kinds only, reason from the app list, note = free text
create table public.content_reports (id bigint generated always as identity primary key, user_id uuid not null, target_type text not null,
  target_id text not null, lesson_id bigint, reason text not null default 'other', note text, status text not null default 'open',
  created_at timestamptz not null default now(), unique (user_id, target_type, target_id),
  -- the live CHECK rules (192 on production, 21 Dec)
  check (reason = any (array['wrong_answer','typo','unclear','translation','other'])),
  check (target_type = any (array['card','question','set','lesson','block','practice','exam'])),
  check (note is null or length(note) <= 300), check (length(target_id) <= 80));
create table public.brain_nightly_runs (id bigint generated always as identity primary key, ran_at timestamptz not null default now(), summary jsonb not null);
insert into public.brain_nightly_runs (ran_at, summary) values (now() - interval '20 hours', '{"v": 1, "students": 4, "gate": {"undo": 0}}');

-- 40 demo students: sign-ups spread over the last 45 days, streams se / m / ge
insert into public.profiles (id, track, bac_stream, created_at)
select md5('demo' || i)::uuid, 'bac', (array['se', 'm', 'ge'])[1 + i % 3], now() - make_interval(days => (i * 45) / 40, hours => i % 7)
  from generate_series(1, 40) i;
-- study days: most demo students learn on most days since they signed up
insert into public.study_daily (user_id, day, active_seconds, cards_reviewed)
select p.id, d::date, 300 + (abs(hashtext(p.id::text || d)) % 1200), abs(hashtext(d::text || p.id)) % 20
  from public.profiles p, generate_series(public.algiers_today() - 45, public.algiers_today(), interval '1 day') d
 where p.id::text <> '00000000-0000-0000-0000-0000000000a1' and p.created_at < d + interval '1 day'
   and p.bac_stream is not null and p.created_at > now() - interval '60 days' and abs(hashtext(p.id::text || d)) % 10 < 6;
insert into public.kl_daily5_results (user_id, day, stream, score, seconds, done_at)
select user_id, day, 'se', 3, 120, now() from public.study_daily where cards_reviewed % 3 = 0;
-- quiz answers on the fixture questions (201-203) by the demo students, last 20 days
create function public._demo_t(d date) returns timestamptz language sql immutable as $f$ select (d::timestamp at time zone 'Africa/Algiers') + interval '15 hours' $f$;
insert into public.learn_quiz_attempts (user_id, lesson_id, question_id, chosen_index, is_correct, created_at)
select s.user_id, q.lesson_id, q.id, 0, abs(hashtext(s.user_id::text || q.id || s.day)) % 10 < (case q.id when 202 then 3 else 7 end),
       public._demo_t(s.day)
  from public.study_daily s cross join public.learn_questions q
 where s.day > public.algiers_today() - 20 and q.id in (201, 202, 203);
drop function public._demo_t(date);
insert into public.kl_question_stats (question_id, n, wrong) values (201, 34, 9), (202, 33, 23), (203, 30, 8);
insert into public.content_reports (user_id, target_type, target_id, reason, note, created_at)
select md5('demo' || i)::uuid, case when i < 12 then 'set' else 'practice' end, case when i < 12 then '501' else '601' end,
       case when i % 2 = 0 then 'wrong_answer' else 'typo' end, case when i = 3 then 'the answer key looks wrong' end,
       now() - make_interval(days => i % 9)
  from generate_series(1, 16) i;
-- reports about people / chat live in public.reports (02_V1: user, module_message, flashcard_comment, resource): never shown
insert into public.reports (reporter_id, target_type, target_id, reason, details, created_at)
select md5('demo' || i)::uuid, 'user', md5('demo1')::text, 'spam', 'free text about someone', now() - interval '1 day'
  from generate_series(2, 20) i;
-- Night Battle: 3 games, 12-14 players each
insert into public.kl_live_games (game_id, n, finished_at)
select 'nb-' || d, 14, (public.algiers_today() - d)::timestamp at time zone 'Africa/Algiers' + interval '21 hours 20 minutes'
  from generate_series(1, 3) d;
insert into public.live_results (game_id, user_id, rank, n)
select 'nb-' || d, md5('demo' || i)::uuid, i, 14 from generate_series(1, 3) d, generate_series(1, 11 + d) i;
-- notifications: 7 days of daily stats (pushes, not students)
insert into public.kl_notif_daily_stats (day, kind, status, n, opened, studied_2h)
select public.algiers_today() - d, k, 'sent', 30 + d, 9 + d % 3, 5 + d % 2 from generate_series(0, 7) d, unnest(array['study', 'nb', 'channels']) k;
insert into public.kl_notif_daily_stats (day, kind, status, n) values (public.algiers_today() - 1, 'study', 'failed', 2);
insert into public.kl_notif_sends (user_id, day, kind, status)
select md5('demo' || i)::uuid, public.algiers_today(), 'study', case when i < 25 then 'sent' else 'planned' end from generate_series(1, 30) i;
