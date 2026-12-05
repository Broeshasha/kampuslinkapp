-- 113_AUTOPILOT.sql  (founder 4 Dec: AUTOPILOT part 1 - alerts to the founder + the numbers the watcher needs)
--
-- What it does (only NEW things; no existing table or function is changed, nothing deleted, no DROP):
--   1) kl_autopilot_alerts: one row per problem per day, so the founder gets each alert ONCE a day (not every 15 min).
--   2) autopilot_alert_once(key, text): true the first time today (= send the Telegram message), false after.
--   3) autopilot_watch_state(): today's numbers for the hourly check (pushes sent today by kind, Daily 5 done today,
--      the push switches). Read only.
--   4) autopilot_weekly_summary(): Sunday 09:00 message numbers (students who studied 3+ days of the last 7, problems
--      this week, problems that fixed themselves). Counts only, no names.
--   5) app_config: push_kind_caps (max pushes of one kind in ONE 15-min run; above = paused + alert) and
--      push_paused_kinds (kinds the circuit breaker paused; the founder or Claude clears it).
-- Only the service key (kl-push Worker) can call the functions. Students cannot see or call any of it.
-- Safe to run twice. Test: 114_TEST_AUTOPILOT.sql (changes nothing).
-- Expected result (last select): alerts_table = true | functions = 4 | caps = true | ready = true

begin;

create table if not exists public.kl_autopilot_alerts (
  key        text not null,
  day        date not null default public.algiers_today(),
  text       text not null default '',
  fixed      boolean not null default false,       -- true = it fixed itself (retry / backup content)
  created_at timestamptz not null default now(),
  primary key (key, day)
);
alter table public.kl_autopilot_alerts enable row level security;   -- no policy: service only
revoke all on public.kl_autopilot_alerts from anon, authenticated;

create or replace function public.autopilot_alert_once(p_key text, p_text text, p_fixed boolean default false)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare n int;
begin
  insert into public.kl_autopilot_alerts (key, text, fixed)
  values (left(coalesce(p_key, 'unknown'), 120), left(coalesce(p_text, ''), 2000), coalesce(p_fixed, false))
  on conflict (key, day) do nothing;
  get diagnostics n = row_count;
  return n = 1;
end $$;

create or replace function public.autopilot_watch_state()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'today', public.algiers_today(),
    'pushes_today', (select count(*) from public.kl_push_log where day = public.algiers_today()),
    'pushes_by_kind', coalesce((select jsonb_object_agg(kind, n) from (
        select kind, count(*) n from public.kl_push_log where day = public.algiers_today() group by kind) k), '{}'::jsonb),
    'pushes_7d_avg', (select round(count(*) / 7.0, 1) from public.kl_push_log
                       where day >= public.algiers_today() - 7 and day < public.algiers_today()),
    'channel_pushes_today', (select count(*) from public.kl_channel_push_log where day = public.algiers_today()),
    'daily5_done_today', (select count(*) from public.kl_daily5_results where day = public.algiers_today()),
    'config', coalesce((select jsonb_object_agg(key, value) from public.app_config
        where key in ('push_daily5_enabled', 'push_channels_enabled', 'push_kind_caps', 'push_paused_kinds')), '{}'::jsonb)
  )
$$;

create or replace function public.autopilot_weekly_summary()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  with d as (
    select user_id, day from public.study_daily
     where day > public.algiers_today() - 7 and active_seconds >= 60
    union
    select user_id, day from public.kl_daily5_results where day > public.algiers_today() - 7
  )
  select jsonb_build_object(
    'students_3plus_days', (select count(*) from (select user_id from d group by user_id having count(distinct day) >= 3) x),
    'students_any_day', (select count(distinct user_id) from d),
    'problems_7d', (select count(*) from public.kl_autopilot_alerts where day > public.algiers_today() - 7 and not fixed
                      and key not like 'summary:%'),
    'fixed_7d', (select count(*) from public.kl_autopilot_alerts where day > public.algiers_today() - 7 and fixed),
    'open_today', coalesce((select jsonb_agg(text order by created_at) from public.kl_autopilot_alerts
                      where day = public.algiers_today() and not fixed and key not like 'summary:%'), '[]'::jsonb)
  )
$$;

-- circuit breaker: pause ONE push kind (the others keep running). Returns the paused list.
create or replace function public.autopilot_pause_push_kind(p_kind text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare cur jsonb;
begin
  select coalesce(value, '[]'::jsonb) into cur from public.app_config where key = 'push_paused_kinds';
  cur := coalesce(cur, '[]'::jsonb);
  if not cur ? p_kind then cur := cur || to_jsonb(p_kind); end if;
  insert into public.app_config (key, value) values ('push_paused_kinds', cur)
  on conflict (key) do update set value = excluded.value;
  return cur;
end $$;
revoke all on function public.autopilot_pause_push_kind(text) from public, anon, authenticated;
grant execute on function public.autopilot_pause_push_kind(text) to service_role;

revoke all on function public.autopilot_alert_once(text, text, boolean) from public, anon, authenticated;
revoke all on function public.autopilot_watch_state() from public, anon, authenticated;
revoke all on function public.autopilot_weekly_summary() from public, anon, authenticated;
grant execute on function public.autopilot_alert_once(text, text, boolean) to service_role;
grant execute on function public.autopilot_watch_state() to service_role;
grant execute on function public.autopilot_weekly_summary() to service_role;

insert into public.app_config (key, value) values
  ('push_kind_caps', '{"daily5": 1500, "streak_save": 1500, "comeback": 800, "channel": 2000, "default": 1000}'::jsonb),
  ('push_paused_kinds', '[]'::jsonb)
on conflict (key) do nothing;

commit;

-- Check (read only)
select
  to_regclass('public.kl_autopilot_alerts') is not null as alerts_table,
  (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in ('autopilot_alert_once', 'autopilot_watch_state', 'autopilot_weekly_summary', 'autopilot_pause_push_kind')) as functions,
  exists (select 1 from public.app_config where key = 'push_kind_caps') as caps,
  to_regclass('public.kl_autopilot_alerts') is not null
    and exists (select 1 from public.app_config where key = 'push_paused_kinds') as ready;
