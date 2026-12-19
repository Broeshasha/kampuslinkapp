-- 180_CHECK_AUTOPILOT_HEALTH.sql  (autopilot health check, 19 Dec 2026) - READ ONLY. Changes nothing.
-- No rollback file: nothing to roll back (only a temp table that disappears at the end).
-- Reads:
--   1 cron    every pg_cron job: name, schedule, on/off, the last run (time, result, short message),
--             the last SUCCESS, and failures in the last 7 days. No command text (keys are never shown).
--   2 alerts  kl_autopilot_alerts (SQL 113) for the last 14 days: one line per Algiers day with the alert keys.
--             A row means kl-push / a job TRIED to send that message (it does not prove Telegram delivered it).
--             Look for notif_summary:<day> (the 08:00 summary) and summary:week (Sunday 09:00).
--   3 config  notifications mode (app_config notif_v2.mode), held kinds (notif_v2_held), old paused kinds
--             (push_paused_kinds). Values only, no ids.
--   4 pushes  counts only: old reminder pushes per day (kl_push_log) and V2 rows per day/status (kl_notif_sends),
--             last 7 days.
--   5 brain   does brain_nightly_runs exist; last run time + status (counts only).
-- Missing tables / extensions say 'missing', never an error.
-- HOW TO RUN: Supabase > SQL editor > New query > paste this whole file > Run. Result: ONE table
-- (section, item, detail). Click "Copy" and send it to Claude.
begin;
create temp table _h180 (section text, item text, detail text) on commit drop;

do $$
declare r record; n bigint; d text;
begin
  -- 1. pg_cron jobs + last runs
  if to_regclass('cron.job') is null then
    insert into _h180 values ('1 cron', 'pg_cron', 'missing (not installed)');
  else
    for r in execute $q$
      select j.jobid, j.jobname, j.schedule, j.active,
             (select max(start_time) from cron.job_run_details d where d.jobid = j.jobid) as last_start,
             (select status from cron.job_run_details d where d.jobid = j.jobid order by start_time desc limit 1) as last_status,
             (select left(regexp_replace(coalesce(return_message, ''), '\s+', ' ', 'g'), 120)
                from cron.job_run_details d where d.jobid = j.jobid order by start_time desc limit 1) as last_msg,
             (select max(start_time) from cron.job_run_details d where d.jobid = j.jobid and d.status = 'succeeded') as last_ok,
             (select count(*) from cron.job_run_details d where d.jobid = j.jobid and d.status <> 'succeeded'
                and d.start_time > now() - interval '7 days') as fails_7d
        from cron.job j order by j.jobname $q$
    loop
      insert into _h180 values ('1 cron', coalesce(r.jobname, 'job ' || r.jobid),
        '[' || r.schedule || '] active=' || r.active
        || ' | last run ' || coalesce(to_char(r.last_start at time zone 'Africa/Algiers', 'YYYY-MM-DD HH24:MI'), 'never')
        || ' ' || coalesce(r.last_status, '-') || ' ' || coalesce(nullif(r.last_msg, ''), '')
        || ' | last success ' || coalesce(to_char(r.last_ok at time zone 'Africa/Algiers', 'YYYY-MM-DD HH24:MI'), 'never')
        || ' | failures 7d ' || r.fails_7d);
    end loop;
  end if;

  -- 2. alerts tried, last 14 days
  if to_regclass('public.kl_autopilot_alerts') is null then
    insert into _h180 values ('2 alerts', 'kl_autopilot_alerts', 'missing');
  else
    for r in select day, count(*) as n,
                    string_agg(regexp_replace(key, ':\d{4}-\d{2}-\d{2}.*$', ''), ', ' order by created_at) as keys
               from public.kl_autopilot_alerts where day > current_date - 14 group by day order by day desc
    loop
      insert into _h180 values ('2 alerts', r.day::text, r.n || ' | ' || left(r.keys, 400));
    end loop;
    select count(*) into n from public.kl_autopilot_alerts where key like 'notif_summary:%';
    insert into _h180 values ('2 alerts', '08:00 summaries ever', n::text);
  end if;

  -- 3. config
  if to_regclass('public.app_config') is null then
    insert into _h180 values ('3 config', 'app_config', 'missing');
  else
    select coalesce((select value ->> 'mode' from public.app_config where key = 'notif_v2'), 'missing') into d;
    insert into _h180 values ('3 config', 'notif_v2 mode', d);
    select coalesce((select value::text from public.app_config where key = 'notif_v2_held'), 'missing') into d;
    insert into _h180 values ('3 config', 'notif_v2_held', left(d, 300));
    select coalesce((select value::text from public.app_config where key = 'push_paused_kinds'), 'missing') into d;
    insert into _h180 values ('3 config', 'push_paused_kinds (old)', left(d, 300));
  end if;

  -- 4. pushes (counts only)
  if to_regclass('public.kl_push_log') is not null then
    for r in select day, count(*) as n from public.kl_push_log where day > current_date - 8 group by day order by day desc loop
      insert into _h180 values ('4 pushes old', r.day::text, r.n::text);
    end loop;
  else
    insert into _h180 values ('4 pushes old', 'kl_push_log', 'missing');
  end if;
  if to_regclass('public.kl_notif_sends') is not null then
    for r in execute $q$select day, string_agg(status || '=' || n, ', ' order by status) as s
                          from (select day, status, count(*) n from public.kl_notif_sends
                                 where day > current_date - 8 group by day, status) x group by day order by day desc$q$ loop
      insert into _h180 values ('4 pushes v2', r.day::text, r.s);
    end loop;
  else
    insert into _h180 values ('4 pushes v2', 'kl_notif_sends', 'missing');
  end if;

  -- 5. brain nightly
  if to_regclass('public.brain_nightly_runs') is null then
    insert into _h180 values ('5 brain', 'brain_nightly_runs', 'missing (SQL 171 not run)');
  else
    execute 'select count(*) from public.brain_nightly_runs' into n;
    insert into _h180 values ('5 brain', 'nightly runs stored', n::text);
  end if;
end $$;

select section, item, detail from _h180 order by section, item desc;
commit;
