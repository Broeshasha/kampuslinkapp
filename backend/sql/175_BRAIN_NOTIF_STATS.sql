-- 175_BRAIN_NOTIF_STATS.sql - Brain stage 4: push totals for the nightly bandit (advisor 19 Dec, simulator 11.6).
-- Why: brain_nightly_config (171) reads kl_notif_daily_stats, which is only filled by notif_retention for send-log
--   rows OLDER than 90 days, so inside the job's 60-day window it is always empty: the bandit never gets data.
-- What it does (only ONE new function; nothing else is changed, app_config is NOT touched, no table):
--   brain_nightly_notif(p_days): anonymous totals of SENT pushes of the last p_days (1..90, default 60) days before
--   today (Algiers), per day x kind x form x variant: {day, kind, form, variant, sent, opened}. From the live send log
--   kl_notif_sends (not test rows, variant set) + kl_notif_daily_stats (archived rows). Counts only, no user id.
--   Service role only (the nightly job). Students / signed out cannot call it.
-- STOPS (changes nothing) if 171 has not run. Safe to run twice. Test: 176_TEST_BRAIN_NOTIF_STATS.sql.
-- Rollback (only if Claude asks): 175_ROLLBACK_BRAIN_NOTIF_STATS.sql.
-- Expected result (last select): job_can_call = true | students_can_call = false | ready = true

begin;

do $chk$
begin
  if to_regprocedure('public.brain_nightly_config()') is null then
    raise exception 'STOP: run 171 first (brain_nightly_config missing). Nothing changed.';
  end if;
end $chk$;

create or replace function public.brain_nightly_notif(p_days int default 60)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_days int := least(greatest(coalesce(p_days, 60), 1), 90);
  v_today date := (now() at time zone 'Africa/Algiers')::date;
  v_rows jsonb := '[]'::jsonb;
  v_src text := 'none';
begin
  if to_regclass('public.kl_notif_sends') is not null then
    v_src := 'kl_notif_sends';
    execute format($q$
      select coalesce(jsonb_agg(jsonb_build_object('day', x.day, 'kind', x.kind, 'form', x.form, 'variant', x.variant_id,
                                                   'sent', x.sent, 'opened', x.opened)
                                order by x.day, x.kind, x.form, x.variant_id), '[]'::jsonb)
        from (select u.day, u.kind, u.form, u.variant_id, sum(u.sent)::int as sent, sum(u.opened)::int as opened
                from (select s.day, s.kind, coalesce(s.form, '') as form, s.variant_id, 1 as sent,
                             case when s.opened_at is not null then 1 else 0 end as opened
                        from public.kl_notif_sends s
                       where s.status = 'sent' and not s.test and coalesce(s.variant_id, '') <> ''
                         and s.day >= $1 - $2 and s.day < $1
                      %s) u
               group by u.day, u.kind, u.form, u.variant_id) x $q$,
      case when to_regclass('public.kl_notif_daily_stats') is not null then
        'union all select d.day, d.kind, d.form, d.variant_id, d.n, d.opened from public.kl_notif_daily_stats d
          where d.status = ''sent'' and not d.test and d.variant_id <> '''' and d.day >= $1 - $2 and d.day < $1'
      else '' end)
      into v_rows using v_today, v_days;
  end if;
  return jsonb_build_object('ok', true, 'v', 1, 'days', v_days, 'source', v_src, 'rows', coalesce(v_rows, '[]'::jsonb));
end $$;

revoke all on function public.brain_nightly_notif(int) from public, anon, authenticated;
grant execute on function public.brain_nightly_notif(int) to service_role;

commit;

select has_function_privilege('service_role', 'public.brain_nightly_notif(int)', 'execute') as job_can_call,
       has_function_privilege('authenticated', 'public.brain_nightly_notif(int)', 'execute') as students_can_call,
       (public.brain_nightly_notif(60) ->> 'ok')::boolean as ready;
