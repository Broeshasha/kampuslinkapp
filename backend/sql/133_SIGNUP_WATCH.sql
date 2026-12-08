-- 133_SIGNUP_WATCH.sql  (founder 9 Dec: CAPTCHA is OFF for guest sign-in -> alert the founder if guest sign-ups spike)
--
-- New, read-only numbers for the kl-push autopilot (every 15 min): guest (anonymous) accounts created in the last
-- 60 minutes and the 7-day hourly average. Counts only: no ids, no emails. The Worker alerts the founder (Telegram,
-- private) when last_hour > max_hour, or last_hour > ratio x avg_hour_7d (and >= min_hour, so a quiet app gets no noise).
-- Thresholds are in app_config signup_alert {"max_hour":1000,"ratio":5,"min_hour":30} (the founder can change them;
-- a second run never overwrites his values).
--   autopilot_signup_state() -> {last_hour, avg_hour_7d, total_7d, cfg}   service key only (students cannot call it)
-- New function + 1 app_config row only. No table changed, no DROP, no delete. Safe to run twice.
-- Test: 134_TEST_SIGNUP_WATCH.sql. Rollback: 133_ROLLBACK_SIGNUP_WATCH.sql. Expected last row: ready = true.

begin;

create or replace function public.autopilot_signup_state()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  with a as (
    select count(*) filter (where u.created_at >= now() - interval '1 hour')  as last_hour,
           count(*) filter (where u.created_at >= now() - interval '7 days')  as total_7d
      from auth.users u
     where u.is_anonymous
       and u.created_at >= now() - interval '7 days'
  )
  select jsonb_build_object(
    'last_hour', a.last_hour,
    'total_7d', a.total_7d,
    'avg_hour_7d', round(a.total_7d / 168.0, 2),
    'cfg', coalesce((select c.value from public.app_config c where c.key = 'signup_alert'),
                    '{"max_hour": 1000, "ratio": 5, "min_hour": 30}'::jsonb))
    from a
$$;

revoke all on function public.autopilot_signup_state() from public, anon, authenticated;
grant execute on function public.autopilot_signup_state() to service_role;

insert into public.app_config (key, value)
values ('signup_alert', '{"max_hour": 1000, "ratio": 5, "min_hour": 30}'::jsonb)
on conflict (key) do nothing;

commit;

-- Check (read only)
select to_regprocedure('public.autopilot_signup_state()') is not null
   and exists (select 1 from public.app_config where key = 'signup_alert') as ready;
