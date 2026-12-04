-- 115_PUSH_QUIET_TIMES.sql  (founder 4 Dec, AUTOPILOT part 1: one quiet-time rule for EVERY push)
--
-- No push of any kind (comeback, Daily 5 reminder, streak save, channel) goes out:
--   - at night (before 07:00, from 22:00 Algiers),
--   - in school hours on school days (Sun/Mon/Wed/Thu 08:00-17:00, Tue 08:00-12:00; Fri + Sat free;
--     holidays and public holidays of the 2026-27 calendar are free),
--   - from 30 minutes before to 30 minutes after Maghrib (Algiers, official Ministry table, checked).
-- New tables kl_prayer_times (365 days, Sep 2026 - Aug 2027) and kl_calendar_days (49 holiday days), new function
-- _push_quiet_reason(). push_batch gets ONE extra line (it sends nothing during a quiet time). Nothing deleted.
-- STOPS (changes nothing) if the live push_batch is not the 105 version. Safe to run twice.
-- Test: 116_TEST_PUSH_QUIET_TIMES.sql (changes nothing).
-- Expected result (last select): prayer_days = 365 | holiday_days = 49 | push_batch_115 = true | ready = true

begin;

do $chk$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'push_batch';
  if h is distinct from 'e38718b970ce7366ec7931aed96e5f03' and h is distinct from '1bc312ab1f1af029ffdcce998228e1d3' then
    raise exception '115 STOPPED: the live push_batch is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $chk$;

create table if not exists public.kl_prayer_times (
  day     date primary key,
  maghrib time not null
);
alter table public.kl_prayer_times enable row level security;   -- no policy: functions only
revoke all on public.kl_prayer_times from anon, authenticated;

create table if not exists public.kl_calendar_days (
  day   date primary key,
  kind  text not null check (kind in ('holiday', 'public_holiday')),
  label text not null default ''
);
alter table public.kl_calendar_days enable row level security;
revoke all on public.kl_calendar_days from anon, authenticated;

insert into public.kl_prayer_times (day, maghrib) values
  ('2026-09-01', '19:20'),
  ('2026-09-02', '19:18'),
  ('2026-09-03', '19:17'),
  ('2026-09-04', '19:15'),
  ('2026-09-05', '19:14'),
  ('2026-09-06', '19:12'),
  ('2026-09-07', '19:11'),
  ('2026-09-08', '19:09'),
  ('2026-09-09', '19:08'),
  ('2026-09-10', '19:07'),
  ('2026-09-11', '19:05'),
  ('2026-09-12', '19:04'),
  ('2026-09-13', '19:02'),
  ('2026-09-14', '19:01'),
  ('2026-09-15', '18:59'),
  ('2026-09-16', '18:57'),
  ('2026-09-17', '18:56'),
  ('2026-09-18', '18:54'),
  ('2026-09-19', '18:53'),
  ('2026-09-20', '18:51'),
  ('2026-09-21', '18:50'),
  ('2026-09-22', '18:48'),
  ('2026-09-23', '18:47'),
  ('2026-09-24', '18:45'),
  ('2026-09-25', '18:44'),
  ('2026-09-26', '18:42'),
  ('2026-09-27', '18:41'),
  ('2026-09-28', '18:39'),
  ('2026-09-29', '18:38'),
  ('2026-09-30', '18:36'),
  ('2026-10-01', '18:35'),
  ('2026-10-02', '18:33'),
  ('2026-10-03', '18:32'),
  ('2026-10-04', '18:30'),
  ('2026-10-05', '18:29'),
  ('2026-10-06', '18:28'),
  ('2026-10-07', '18:26'),
  ('2026-10-08', '18:25'),
  ('2026-10-09', '18:23'),
  ('2026-10-10', '18:22'),
  ('2026-10-11', '18:20'),
  ('2026-10-12', '18:19'),
  ('2026-10-13', '18:18'),
  ('2026-10-14', '18:16'),
  ('2026-10-15', '18:15'),
  ('2026-10-16', '18:14'),
  ('2026-10-17', '18:12'),
  ('2026-10-18', '18:11'),
  ('2026-10-19', '18:10'),
  ('2026-10-20', '18:08'),
  ('2026-10-21', '18:07'),
  ('2026-10-22', '18:06'),
  ('2026-10-23', '18:05'),
  ('2026-10-24', '18:03'),
  ('2026-10-25', '18:02'),
  ('2026-10-26', '18:01'),
  ('2026-10-27', '18:00'),
  ('2026-10-28', '17:59'),
  ('2026-10-29', '17:58'),
  ('2026-10-30', '17:56'),
  ('2026-10-31', '17:55'),
  ('2026-11-01', '17:54'),
  ('2026-11-02', '17:53'),
  ('2026-11-03', '17:52'),
  ('2026-11-04', '17:51'),
  ('2026-11-05', '17:50'),
  ('2026-11-06', '17:49'),
  ('2026-11-07', '17:48'),
  ('2026-11-08', '17:48'),
  ('2026-11-09', '17:47'),
  ('2026-11-10', '17:46'),
  ('2026-11-11', '17:45'),
  ('2026-11-12', '17:44'),
  ('2026-11-13', '17:44'),
  ('2026-11-14', '17:43'),
  ('2026-11-15', '17:42'),
  ('2026-11-16', '17:41'),
  ('2026-11-17', '17:41'),
  ('2026-11-18', '17:40'),
  ('2026-11-19', '17:40'),
  ('2026-11-20', '17:39'),
  ('2026-11-21', '17:39'),
  ('2026-11-22', '17:38'),
  ('2026-11-23', '17:38'),
  ('2026-11-24', '17:37'),
  ('2026-11-25', '17:37'),
  ('2026-11-26', '17:37'),
  ('2026-11-27', '17:36'),
  ('2026-11-28', '17:36'),
  ('2026-11-29', '17:36'),
  ('2026-11-30', '17:35'),
  ('2026-12-01', '17:35'),
  ('2026-12-02', '17:35'),
  ('2026-12-03', '17:35'),
  ('2026-12-04', '17:35'),
  ('2026-12-05', '17:35'),
  ('2026-12-06', '17:35'),
  ('2026-12-07', '17:35'),
  ('2026-12-08', '17:35'),
  ('2026-12-09', '17:35'),
  ('2026-12-10', '17:35'),
  ('2026-12-11', '17:35'),
  ('2026-12-12', '17:35'),
  ('2026-12-13', '17:36'),
  ('2026-12-14', '17:36'),
  ('2026-12-15', '17:36'),
  ('2026-12-16', '17:37'),
  ('2026-12-17', '17:37'),
  ('2026-12-18', '17:37'),
  ('2026-12-19', '17:38'),
  ('2026-12-20', '17:38'),
  ('2026-12-21', '17:39'),
  ('2026-12-22', '17:39'),
  ('2026-12-23', '17:40'),
  ('2026-12-24', '17:40'),
  ('2026-12-25', '17:41'),
  ('2026-12-26', '17:41'),
  ('2026-12-27', '17:42'),
  ('2026-12-28', '17:43'),
  ('2026-12-29', '17:43'),
  ('2026-12-30', '17:44'),
  ('2026-12-31', '17:45'),
  ('2027-01-01', '17:46'),
  ('2027-01-02', '17:46'),
  ('2027-01-03', '17:47'),
  ('2027-01-04', '17:48'),
  ('2027-01-05', '17:49'),
  ('2027-01-06', '17:50'),
  ('2027-01-07', '17:51'),
  ('2027-01-08', '17:52'),
  ('2027-01-09', '17:53'),
  ('2027-01-10', '17:54'),
  ('2027-01-11', '17:54'),
  ('2027-01-12', '17:55'),
  ('2027-01-13', '17:56'),
  ('2027-01-14', '17:57'),
  ('2027-01-15', '17:58'),
  ('2027-01-16', '17:59'),
  ('2027-01-17', '18:00'),
  ('2027-01-18', '18:01'),
  ('2027-01-19', '18:02'),
  ('2027-01-20', '18:04'),
  ('2027-01-21', '18:05'),
  ('2027-01-22', '18:06'),
  ('2027-01-23', '18:07'),
  ('2027-01-24', '18:08'),
  ('2027-01-25', '18:09'),
  ('2027-01-26', '18:10'),
  ('2027-01-27', '18:11'),
  ('2027-01-28', '18:12'),
  ('2027-01-29', '18:13'),
  ('2027-01-30', '18:14'),
  ('2027-01-31', '18:15'),
  ('2027-02-01', '18:16'),
  ('2027-02-02', '18:18'),
  ('2027-02-03', '18:19'),
  ('2027-02-04', '18:20'),
  ('2027-02-05', '18:21'),
  ('2027-02-06', '18:22'),
  ('2027-02-07', '18:23'),
  ('2027-02-08', '18:24'),
  ('2027-02-09', '18:25'),
  ('2027-02-10', '18:26'),
  ('2027-02-11', '18:27'),
  ('2027-02-12', '18:28'),
  ('2027-02-13', '18:29'),
  ('2027-02-14', '18:30'),
  ('2027-02-15', '18:31'),
  ('2027-02-16', '18:32'),
  ('2027-02-17', '18:33'),
  ('2027-02-18', '18:34'),
  ('2027-02-19', '18:35'),
  ('2027-02-20', '18:36'),
  ('2027-02-21', '18:37'),
  ('2027-02-22', '18:38'),
  ('2027-02-23', '18:39'),
  ('2027-02-24', '18:40'),
  ('2027-02-25', '18:41'),
  ('2027-02-26', '18:42'),
  ('2027-02-27', '18:43'),
  ('2027-02-28', '18:44'),
  ('2027-03-01', '18:45'),
  ('2027-03-02', '18:46'),
  ('2027-03-03', '18:47'),
  ('2027-03-04', '18:48'),
  ('2027-03-05', '18:49'),
  ('2027-03-06', '18:50'),
  ('2027-03-07', '18:51'),
  ('2027-03-08', '18:52'),
  ('2027-03-09', '18:53'),
  ('2027-03-10', '18:54'),
  ('2027-03-11', '18:55'),
  ('2027-03-12', '18:56'),
  ('2027-03-13', '18:56'),
  ('2027-03-14', '18:57'),
  ('2027-03-15', '18:58'),
  ('2027-03-16', '18:59'),
  ('2027-03-17', '19:00'),
  ('2027-03-18', '19:01'),
  ('2027-03-19', '19:02'),
  ('2027-03-20', '19:03'),
  ('2027-03-21', '19:04'),
  ('2027-03-22', '19:05'),
  ('2027-03-23', '19:05'),
  ('2027-03-24', '19:06'),
  ('2027-03-25', '19:07'),
  ('2027-03-26', '19:08'),
  ('2027-03-27', '19:09'),
  ('2027-03-28', '19:10'),
  ('2027-03-29', '19:11'),
  ('2027-03-30', '19:12'),
  ('2027-03-31', '19:12'),
  ('2027-04-01', '19:13'),
  ('2027-04-02', '19:14'),
  ('2027-04-03', '19:15'),
  ('2027-04-04', '19:16'),
  ('2027-04-05', '19:17'),
  ('2027-04-06', '19:18'),
  ('2027-04-07', '19:18'),
  ('2027-04-08', '19:19'),
  ('2027-04-09', '19:20'),
  ('2027-04-10', '19:21'),
  ('2027-04-11', '19:22'),
  ('2027-04-12', '19:23'),
  ('2027-04-13', '19:24'),
  ('2027-04-14', '19:25'),
  ('2027-04-15', '19:25'),
  ('2027-04-16', '19:26'),
  ('2027-04-17', '19:27'),
  ('2027-04-18', '19:28'),
  ('2027-04-19', '19:29'),
  ('2027-04-20', '19:30'),
  ('2027-04-21', '19:31'),
  ('2027-04-22', '19:32'),
  ('2027-04-23', '19:32'),
  ('2027-04-24', '19:33'),
  ('2027-04-25', '19:34'),
  ('2027-04-26', '19:35'),
  ('2027-04-27', '19:36'),
  ('2027-04-28', '19:37'),
  ('2027-04-29', '19:38'),
  ('2027-04-30', '19:39'),
  ('2027-05-01', '19:40'),
  ('2027-05-02', '19:40'),
  ('2027-05-03', '19:41'),
  ('2027-05-04', '19:42'),
  ('2027-05-05', '19:43'),
  ('2027-05-06', '19:44'),
  ('2027-05-07', '19:45'),
  ('2027-05-08', '19:46'),
  ('2027-05-09', '19:47'),
  ('2027-05-10', '19:47'),
  ('2027-05-11', '19:48'),
  ('2027-05-12', '19:49'),
  ('2027-05-13', '19:50'),
  ('2027-05-14', '19:51'),
  ('2027-05-15', '19:52'),
  ('2027-05-16', '19:52'),
  ('2027-05-17', '19:53'),
  ('2027-05-18', '19:54'),
  ('2027-05-19', '19:55'),
  ('2027-05-20', '19:56'),
  ('2027-05-21', '19:57'),
  ('2027-05-22', '19:57'),
  ('2027-05-23', '19:58'),
  ('2027-05-24', '19:59'),
  ('2027-05-25', '20:00'),
  ('2027-05-26', '20:00'),
  ('2027-05-27', '20:01'),
  ('2027-05-28', '20:02'),
  ('2027-05-29', '20:02'),
  ('2027-05-30', '20:03'),
  ('2027-05-31', '20:04'),
  ('2027-06-01', '20:04'),
  ('2027-06-02', '20:05'),
  ('2027-06-03', '20:06'),
  ('2027-06-04', '20:06'),
  ('2027-06-05', '20:07'),
  ('2027-06-06', '20:08'),
  ('2027-06-07', '20:08'),
  ('2027-06-08', '20:09'),
  ('2027-06-09', '20:09'),
  ('2027-06-10', '20:10'),
  ('2027-06-11', '20:10'),
  ('2027-06-12', '20:11'),
  ('2027-06-13', '20:11'),
  ('2027-06-14', '20:11'),
  ('2027-06-15', '20:12'),
  ('2027-06-16', '20:12'),
  ('2027-06-17', '20:12'),
  ('2027-06-18', '20:13'),
  ('2027-06-19', '20:13'),
  ('2027-06-20', '20:13'),
  ('2027-06-21', '20:13'),
  ('2027-06-22', '20:14'),
  ('2027-06-23', '20:14'),
  ('2027-06-24', '20:14'),
  ('2027-06-25', '20:14'),
  ('2027-06-26', '20:14'),
  ('2027-06-27', '20:14'),
  ('2027-06-28', '20:14'),
  ('2027-06-29', '20:14'),
  ('2027-06-30', '20:14'),
  ('2027-07-01', '20:14'),
  ('2027-07-02', '20:14'),
  ('2027-07-03', '20:14'),
  ('2027-07-04', '20:14'),
  ('2027-07-05', '20:14'),
  ('2027-07-06', '20:13'),
  ('2027-07-07', '20:13'),
  ('2027-07-08', '20:13'),
  ('2027-07-09', '20:13'),
  ('2027-07-10', '20:12'),
  ('2027-07-11', '20:12'),
  ('2027-07-12', '20:12'),
  ('2027-07-13', '20:11'),
  ('2027-07-14', '20:11'),
  ('2027-07-15', '20:10'),
  ('2027-07-16', '20:10'),
  ('2027-07-17', '20:09'),
  ('2027-07-18', '20:09'),
  ('2027-07-19', '20:08'),
  ('2027-07-20', '20:07'),
  ('2027-07-21', '20:07'),
  ('2027-07-22', '20:06'),
  ('2027-07-23', '20:05'),
  ('2027-07-24', '20:05'),
  ('2027-07-25', '20:04'),
  ('2027-07-26', '20:03'),
  ('2027-07-27', '20:02'),
  ('2027-07-28', '20:02'),
  ('2027-07-29', '20:01'),
  ('2027-07-30', '20:00'),
  ('2027-07-31', '19:59'),
  ('2027-08-01', '19:58'),
  ('2027-08-02', '19:57'),
  ('2027-08-03', '19:56'),
  ('2027-08-04', '19:55'),
  ('2027-08-05', '19:54'),
  ('2027-08-06', '19:53'),
  ('2027-08-07', '19:52'),
  ('2027-08-08', '19:51'),
  ('2027-08-09', '19:50'),
  ('2027-08-10', '19:49'),
  ('2027-08-11', '19:48'),
  ('2027-08-12', '19:46'),
  ('2027-08-13', '19:45'),
  ('2027-08-14', '19:44'),
  ('2027-08-15', '19:43'),
  ('2027-08-16', '19:42'),
  ('2027-08-17', '19:40'),
  ('2027-08-18', '19:39'),
  ('2027-08-19', '19:38'),
  ('2027-08-20', '19:37'),
  ('2027-08-21', '19:35'),
  ('2027-08-22', '19:34'),
  ('2027-08-23', '19:33'),
  ('2027-08-24', '19:31'),
  ('2027-08-25', '19:30'),
  ('2027-08-26', '19:29'),
  ('2027-08-27', '19:27'),
  ('2027-08-28', '19:26'),
  ('2027-08-29', '19:24'),
  ('2027-08-30', '19:23'),
  ('2027-08-31', '19:22')
on conflict (day) do update set maghrib = excluded.maghrib;

insert into public.kl_calendar_days (day, kind, label) values
  ('2026-10-28', 'holiday', 'autumn_break'),
  ('2026-10-29', 'holiday', 'autumn_break'),
  ('2026-10-30', 'holiday', 'autumn_break'),
  ('2026-10-31', 'holiday', 'autumn_break'),
  ('2026-11-01', 'holiday', 'autumn_break'),
  ('2026-12-18', 'holiday', 'winter_break'),
  ('2026-12-19', 'holiday', 'winter_break'),
  ('2026-12-20', 'holiday', 'winter_break'),
  ('2026-12-21', 'holiday', 'winter_break'),
  ('2026-12-22', 'holiday', 'winter_break'),
  ('2026-12-23', 'holiday', 'winter_break'),
  ('2026-12-24', 'holiday', 'winter_break'),
  ('2026-12-25', 'holiday', 'winter_break'),
  ('2026-12-26', 'holiday', 'winter_break'),
  ('2026-12-27', 'holiday', 'winter_break'),
  ('2026-12-28', 'holiday', 'winter_break'),
  ('2026-12-29', 'holiday', 'winter_break'),
  ('2026-12-30', 'holiday', 'winter_break'),
  ('2026-12-31', 'holiday', 'winter_break'),
  ('2027-01-01', 'holiday', 'winter_break'),
  ('2027-01-02', 'holiday', 'winter_break'),
  ('2027-01-12', 'public_holiday', 'yennayer'),
  ('2027-03-10', 'public_holiday', 'eid_al_fitr_1'),
  ('2027-03-11', 'public_holiday', 'eid_al_fitr_2'),
  ('2027-03-12', 'public_holiday', 'eid_al_fitr_3'),
  ('2027-03-19', 'holiday', 'spring_break'),
  ('2027-03-20', 'holiday', 'spring_break'),
  ('2027-03-21', 'holiday', 'spring_break'),
  ('2027-03-22', 'holiday', 'spring_break'),
  ('2027-03-23', 'holiday', 'spring_break'),
  ('2027-03-24', 'holiday', 'spring_break'),
  ('2027-03-25', 'holiday', 'spring_break'),
  ('2027-03-26', 'holiday', 'spring_break'),
  ('2027-03-27', 'holiday', 'spring_break'),
  ('2027-03-28', 'holiday', 'spring_break'),
  ('2027-03-29', 'holiday', 'spring_break'),
  ('2027-03-30', 'holiday', 'spring_break'),
  ('2027-03-31', 'holiday', 'spring_break'),
  ('2027-04-01', 'holiday', 'spring_break'),
  ('2027-04-02', 'holiday', 'spring_break'),
  ('2027-04-03', 'holiday', 'spring_break'),
  ('2027-05-01', 'public_holiday', 'labour_day'),
  ('2027-05-17', 'public_holiday', 'eid_al_adha_1'),
  ('2027-05-18', 'public_holiday', 'eid_al_adha_2'),
  ('2027-05-19', 'public_holiday', 'eid_al_adha_3'),
  ('2027-06-06', 'public_holiday', 'islamic_new_year_1449'),
  ('2027-06-15', 'public_holiday', 'ashura_1449'),
  ('2027-07-05', 'public_holiday', 'independence_day'),
  ('2027-08-15', 'public_holiday', 'mawlid_1449')
on conflict (day) do update set kind = excluded.kind, label = excluded.label;

create or replace function public._push_quiet_reason(p_at timestamp)
returns text
language sql
stable
security definer
set search_path = public
as $q$
  -- p_at = Algiers local time. Same rule as tools/autopilot/day_sim.py (cross-checked).
  select case
    when extract(hour from p_at) < 7 or extract(hour from p_at) >= 22 then 'night'
    when extract(isodow from p_at)::int in (7, 1, 2, 3, 4)
         and not exists (select 1 from public.kl_calendar_days c where c.day = p_at::date)
         and extract(hour from p_at) * 60 + extract(minute from p_at) >= 8 * 60
         and extract(hour from p_at) * 60 + extract(minute from p_at)
             < case extract(isodow from p_at)::int when 2 then 12 * 60 else 17 * 60 end then 'school'
    when exists (select 1 from public.kl_prayer_times t where t.day = p_at::date
                  and p_at >= p_at::date + t.maghrib - interval '30 minutes'
                  and p_at <  p_at::date + t.maghrib + interval '30 minutes') then 'maghrib'
  end
$q$;
revoke all on function public._push_quiet_reason(timestamp) from public, anon, authenticated;
grant execute on function public._push_quiet_reason(timestamp) to service_role;

CREATE OR REPLACE FUNCTION public.push_batch(p_limit integer DEFAULT 300)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  now_dz timestamp := now() at time zone 'Africa/Algiers';
  today  date := (now() at time zone 'Africa/Algiers')::date;
  steps  jsonb := coalesce((select value from public.app_config where key = 'push_missed_days'), '[1,3,6,13]');
  out    jsonb := '[]'::jsonb;
  r      record;
  tpl    record;
  title  text; body text;
  v_kind text;   -- 83
  v_q bigint; v_n int;   -- 85
  v_subj text;   -- 105
begin
  if coalesce((select value from public.app_config where key = 'push_enabled'), 'true'::jsonb) <> 'true'::jsonb then
    return out;
  end if;
  if extract(hour from now_dz) < 7 or extract(hour from now_dz) >= 22 then return out; end if;
  if public._push_quiet_reason(now_dz) is not null then return out; end if;   -- 115: night / school / Maghrib
  -- 85: question stats for the comeback text, refreshed at most once every 20 hours (one batch, not per push)
  if coalesce((select max(q.updated_at) from public.kl_question_stats q), '-infinity'::timestamptz) < now() - interval '20 hours' then
    perform public._refresh_question_stats();
  end if;

  for r in
    select s.user_id, s.step, coalesce(p.preferred_language, 'fr') as lang,
           array_agg(t.token) as tokens
      from public.user_reminder_state s
      join public.profiles p on p.id = s.user_id
      join public.push_tokens t on t.user_id = s.user_id
     where not coalesce(s.unsubscribed, false)
       and not coalesce(s.stopped, false)
       and (s.paused_until is null or s.paused_until < now())
       and s.step < jsonb_array_length(steps)   -- 85: one step per entry of push_missed_days
       and extract(isodow from now_dz)::smallint = any(coalesce(s.study_days, '{1,2,3,4,5,6,7}'::smallint[]))
       and extract(hour from now_dz) * 60 + extract(minute from now_dz) >=
           least(split_part(coalesce(nullif(s.study_time, ''), '18:00'), ':', 1)::int * 60
                 + split_part(coalesce(nullif(s.study_time, ''), '18:00'), ':', 2)::int + 60, 21 * 60 + 30)
       and today - (s.last_active_at at time zone 'Africa/Algiers')::date - 1 >= (steps ->> s.step::int)::int
       and (s.last_sent_at is null or s.last_sent_at < now() - interval '20 hours')
       and not exists (select 1 from public.kl_push_log l where l.user_id = s.user_id and l.day = today)
     group by s.user_id, s.step, p.preferred_language
     order by s.last_active_at desc
     limit greatest(p_limit, 0)
  loop
    select t.title, t.body into tpl
      from public.kl_notification_templates t
     where t.enabled and t.kind = 'comeback' and t.lang = r.lang and t.weight > 0
       and position('{name}' in t.title || t.body) = 0
     order by random() * t.weight desc limit 1;
    if tpl.body is not null then
      title := tpl.title; body := tpl.body;
    elsif r.lang = 'ar' then
      title := 'KampusLink'; body := 'بطاقاتك في انتظارك. 10 دقائق تكفي اليوم.';
    elsif r.lang = 'en' then
      title := 'KampusLink'; body := 'Your cards are waiting. 10 minutes is enough today.';
    else
      title := 'KampusLink'; body := 'Tes cartes t''attendent. 10 minutes suffisent aujourd''hui.';
    end if;
    -- 85: students on the new app (they did «تحدي اليوم») get a real bac question to come back to:
    -- "N of 10 students got this wrong. Do you know the answer?" - N from real first answers, only when at least
    -- push_pct_min_answers (30) students answered it; else "A bac question for you. 30 seconds?".
    -- The question is from a subject they studied and one they never answered. The app opens it (question_id).
    v_q := null; v_n := null;
    if exists (select 1 from public.kl_daily5_results d where d.user_id = r.user_id) then
      select qs.question_id, round(10.0 * qs.wrong / qs.n)::int into v_q, v_n
        from public.kl_question_stats qs
        join public.learn_questions q on q.id = qs.question_id
        join public.learn_lessons l on l.id = q.lesson_id and l.status = 'published'
       where qs.n >= public._cfg_int('push_pct_min_answers', 30)
         and round(10.0 * qs.wrong / qs.n) between 3 and 9
         and l.module_id in (select l2.module_id from public.learn_quiz_attempts a2
                               join public.learn_lessons l2 on l2.id = a2.lesson_id where a2.user_id = r.user_id)
         and not exists (select 1 from public.learn_quiz_attempts a3
                          where a3.user_id = r.user_id and a3.question_id = qs.question_id)
       order by md5(qs.question_id::text || today::text || r.user_id::text)
       limit 1;
      title := 'Fhemt';
      if v_q is not null then
        body := case r.lang when 'ar' then v_n || ' من 10 تلاميذ أخطأوا في هذا السؤال. هل تعرف الإجابة؟'
                            when 'en' then v_n || ' of 10 students got this wrong. Do you know the answer?'
                            else v_n || ' élèves sur 10 se sont trompés. Tu connais la réponse ?' end;
      else
        body := case r.lang when 'ar' then 'سؤال من البكالوريا ينتظرك. 30 ثانية؟'
                            when 'en' then 'A bac question for you. 30 seconds?'
                            else 'Une question du bac pour toi. 30 secondes ?' end;
      end if;
    end if;
    -- mark first (at most once), the Worker sends right after
    update public.user_reminder_state set step = r.step + 1, last_sent_at = now() where user_id = r.user_id;
    insert into public.kl_push_log (user_id, day, step, tokens) values (r.user_id, today, r.step + 1, cardinality(r.tokens))
      on conflict (user_id, day) do nothing;
    out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', title, 'body', body,
                                     'kind', 'comeback', 'step', r.step + 1, 'question_id', v_q);   -- 85
  end loop;
  -- 83: the daily push «تحدي اليوم». Only students on the new app (they finished a challenge before), who studied
  -- yesterday or today (step 0: the comeback push above is for the others), have not done today's challenge
  -- and whose day does not count yet. Still max 1 server push a day (kl_push_log user+day) and the phone's own
  -- reminder first (their time + 60 min, latest 21:30; no time = 20:00). Never in school hours (Sun-Thu before
  -- 17:00, Tuesday before 12:00). Streak of 2+ = "your streak" text, else "today's challenge" text.
  if coalesce((select value from public.app_config where key = 'push_daily5_enabled'), 'true'::jsonb) = 'true'::jsonb then
    for r in
      select s.user_id, coalesce(p.preferred_language, 'fr') as lang, array_agg(t.token) as tokens,
             case when st.last_active_date >= today - 1 then coalesce(st.current_streak, 0) else 0 end as streak
        from public.user_reminder_state s
        join public.profiles p on p.id = s.user_id
        join public.push_tokens t on t.user_id = s.user_id
        left join public.study_stats st on st.user_id = s.user_id
       where not coalesce(s.unsubscribed, false)
         and not coalesce(s.stopped, false)
         and (s.paused_until is null or s.paused_until < now())
         and s.step = 0
         and extract(isodow from now_dz)::smallint = any(coalesce(s.study_days, '{1,2,3,4,5,6,7}'::smallint[]))
         and extract(hour from now_dz) * 60 + extract(minute from now_dz) >=
             greatest(least(split_part(coalesce(nullif(s.study_time, ''), '19:00'), ':', 1)::int * 60
                            + split_part(coalesce(nullif(s.study_time, ''), '19:00'), ':', 2)::int + 60, 21 * 60 + 30),
                      case extract(isodow from now_dz)::int when 2 then 12 * 60 when 5 then 0 when 6 then 0 else 17 * 60 end)
         and exists (select 1 from public.kl_daily5_results d where d.user_id = s.user_id)
         and not exists (select 1 from public.kl_daily5_results d where d.user_id = s.user_id and d.day = today)
         and not exists (select 1 from public.study_daily x where x.user_id = s.user_id and x.day = today
                                                              and x.streak_state = 'done')
         and (s.last_sent_at is null or s.last_sent_at < now() - interval '20 hours')
         and not exists (select 1 from public.kl_push_log l where l.user_id = s.user_id and l.day = today)
       group by s.user_id, p.preferred_language, st.last_active_date, st.current_streak
       order by s.user_id
       limit greatest(p_limit - jsonb_array_length(out), 0)
    loop
      v_kind := case when r.streak >= 2 then 'streak_save' else 'daily5' end;

      select t.title, t.body into tpl
        from public.kl_notification_templates t
       where t.enabled and t.kind = v_kind and t.lang = r.lang and t.weight > 0
         and position('{name}' in t.title || t.body) = 0
       order by random() * t.weight desc limit 1;
      if tpl.body is not null then
        title := tpl.title; body := tpl.body;
      elsif v_kind = 'streak_save' then
        title := 'Fhemt 🔥 ' || r.streak;
        body := case r.lang when 'ar' then 'تحدي اليوم يكمّل سلسلتك: 5 أسئلة فقط.'
                            when 'en' then 'Today''s challenge keeps your streak going: just 5 questions.'
                            else 'Le défi du jour prolonge ta série : juste 5 questions.' end;
      else
        title := 'Fhemt';
        body := case r.lang when 'ar' then 'تحدي اليوم جاهز: 5 أسئلة بمستوى البكالوريا.'
                            when 'en' then 'Today''s challenge is ready: 5 bac-level questions.'
                            else 'Le défi du jour est prêt : 5 questions niveau bac.' end;
      end if;
      title := replace(title, '{streak}', r.streak::text);
      body := replace(body, '{streak}', r.streak::text);
      update public.user_reminder_state set last_sent_at = now() where user_id = r.user_id;
      insert into public.kl_push_log (user_id, day, step, tokens, kind)
      values (r.user_id, today, 0, cardinality(r.tokens), v_kind)
      on conflict (user_id, day) do nothing;
      out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', title, 'body', body,
                                       'kind', v_kind, 'step', 0);
    end loop;
  end if;
  -- 105: channel pushes. Each joined subject channel with the bell ON: «سؤال اليوم» of that channel, once a day per
  -- channel, max push_channels_max_day (3) a day per student, own log (the 1-a-day rule above is untouched), never in
  -- school hours (same rule as the daily push), only 13:05-21:59 (the poll is at 13:00, nothing after 22:00).
  if coalesce((select value from public.app_config where key = 'push_channels_enabled'), 'false'::jsonb) = 'true'::jsonb
     and extract(hour from now_dz) * 60 + extract(minute from now_dz) between 13 * 60 + 5 and 21 * 60 + 59
     and extract(hour from now_dz) * 60 + extract(minute from now_dz) >=
         (case extract(isodow from now_dz)::int when 2 then 12 * 60 when 5 then 0 when 6 then 0 else 17 * 60 end) then
    for r in
      select m.user_id, m.channel_id, coalesce(p.preferred_language, 'fr') as lang, array_agg(t.token) as tokens
        from public.kl_channel_members m
        join public.profiles p on p.id = m.user_id
        join public.push_tokens t on t.user_id = m.user_id
        left join public.user_reminder_state s on s.user_id = m.user_id
       where m.joined and m.push
         and m.channel_id ~ '^(se|m)-(maths|physics|svt)$'
         and not coalesce(s.unsubscribed, false)
         and not coalesce(s.stopped, false)
         and (s.paused_until is null or s.paused_until < now())
         and not exists (select 1 from public.kl_channel_push_log l
                          where l.user_id = m.user_id and l.day = today and l.channel_id = m.channel_id)
       group by m.user_id, m.channel_id, p.preferred_language
       order by m.user_id, m.channel_id
       limit greatest(p_limit - jsonb_array_length(out), 0)
    loop
      -- max a day per student, counted again here (several channels of one student in this same run)
      continue when (select count(*) from public.kl_channel_push_log l where l.user_id = r.user_id and l.day = today)
                    >= public._cfg_int('push_channels_max_day', 3);
      insert into public.kl_channel_push_log (user_id, day, channel_id, tokens)
      values (r.user_id, today, r.channel_id, cardinality(r.tokens))
      on conflict (user_id, day, channel_id) do nothing;
      continue when not found;
      v_subj := split_part(r.channel_id, '-', 2);
      title := 'Fhemt';
      body := case r.lang
        when 'ar' then 'سؤال اليوم في قناة ' || case v_subj when 'maths' then 'الرياضيات'
                         when 'physics' then 'العلوم الفيزيائية' else 'علوم الطبيعة والحياة' end || ': هل تعرف الإجابة؟'
        when 'en' then 'Today''s question in the ' || case v_subj when 'maths' then 'Mathematics'
                         when 'physics' then 'Physical sciences' else 'Natural and life sciences' end
                       || ' channel: do you know the answer?'
        else 'Question du jour dans la chaîne ' || case v_subj when 'maths' then 'Mathématiques'
               when 'physics' then 'Sciences physiques' else 'SVT' end || ' : tu connais la réponse ?' end;
      out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', title, 'body', body,
                                       'kind', 'channel', 'channel', r.channel_id, 'step', 0);
    end loop;
  end if;
  return out;
end
$function$;

commit;

-- Check (read only)
select
  (select count(*) from public.kl_prayer_times where day between '2026-09-01' and '2027-08-31') as prayer_days,
  (select count(*) from public.kl_calendar_days) as holiday_days,
  (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'push_batch') = '1bc312ab1f1af029ffdcce998228e1d3' as push_batch_115,
  (select count(*) from public.kl_prayer_times) >= 365
    and (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'push_batch') = '1bc312ab1f1af029ffdcce998228e1d3' as ready;
