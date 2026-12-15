-- 150_CHECK_NOTIF_V2_READY.sql  (Notifications V2, founder 10 Dec 2026) - READ ONLY. Changes nothing.
-- Reads the facts that 151-158 depend on, BEFORE anything is written:
--   1 fn       fingerprints (md5 of the text with \r removed, length, security definer, search_path) of every live
--              function V2 replaces, reads, calls or must leave alone (register_push_token = Play 1.4.0: must NOT change)
--   2 col      columns of the tables V2 reads or extends (push_tokens, kl_calendar_days, kl_prayer_times, ...)
--   3 count    counts only: tokens (total, by platform, active 30 days), students with a token, Night Battle
--              «Remind me» rows by mode, channel bells, push testers. No student data, no token, no id.
--   4 calendar kl_calendar_days coverage: first/last day, rows per kind, months Sep 2026 - Aug 2027 with no row
--   5 prayer   kl_prayer_times: first/last day, days missing, days left before the table ends
--   6 template kl_notification_templates: rows, enabled, rows with {name} (count per kind), does the app's
--              get_notification_templates() filter on "enabled"?
--   7 config   app_config keys V2 reads (values of the push switches; no tester fingerprints) + notif_v2 must be missing
--   8 cron     is pg_cron installed? names + schedules of the jobs (for the 90-day log clean-up of 153)
--   9 new      the V2 tables / functions must NOT exist yet; database size (Supabase free = 500 MB)
-- Missing tables / functions say 'missing', never an error.
-- HOW TO RUN: Supabase > SQL editor > New query > paste this whole file > Run. Result: ONE table (section, item,
-- detail). Click "Copy" (as JSON) and send it to Claude: it becomes docs/claude/BASELINE_150.md.
begin;
create temp table _n150 (section text, item text, detail text) on commit drop;

do $$
declare
  f text; t text; n bigint; d text; r record; m date;
  fns text[] := array['push_batch','_push_batch_at','_push_quiet_reason','_ramadan_cfg','_cfg_hm','_cfg_minutes',
    '_cfg_int','_push_nudge_minute','_push_channel_open','_channel_push_body','_nb_server_cfg','_nb_push_text',
    'register_push_token','unregister_push_token','push_dead_tokens','set_nb_reminder','get_nb_reminder',
    'push_test_me','nb_push_test_me','channel_push_test_me','push_test_targets','push_test_due','push_test_done',
    'autopilot_watch_state','autopilot_alert_once','autopilot_pause_push_kind','autopilot_weekly_summary',
    'autopilot_signup_state','set_channel_reads','get_channel_reads','get_notification_templates','set_reminders',
    'streak_close_day','algiers_today','_touch_activity','get_me','is_admin'];
  tabs text[] := array['push_tokens','kl_calendar_days','kl_prayer_times','kl_notification_templates',
    'user_reminder_state','study_daily','study_stats','kl_daily5_results','kl_nb_reminders','kl_nb_push_log',
    'kl_channel_members','kl_channel_reads','kl_push_log','kl_push_testers','kl_push_tests','kl_bac_streams',
    'app_config','profiles'];
begin
  -- 1. function fingerprints (every overload)
  foreach f in array fns loop
    if not exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace
                    where s.nspname = 'public' and p.proname = f) then
      insert into _n150 values ('1 fn', f, 'missing');
      continue;
    end if;
    for r in select p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')' as sig,
                    md5(replace(p.prosrc, chr(13), '')) as h, length(replace(p.prosrc, chr(13), '')) as len,
                    p.prosecdef, coalesce(array_to_string(p.proconfig, ','), '-') as cfg,
                    position('enabled' in p.prosrc) > 0 as has_enabled
               from pg_proc p join pg_namespace s on s.oid = p.pronamespace
              where s.nspname = 'public' and p.proname = f order by 1
    loop
      insert into _n150 values ('1 fn', r.sig, 'md5 ' || r.h || ' | ' || r.len || ' chars | definer ' || r.prosecdef
        || ' | ' || r.cfg || case when f = 'get_notification_templates' then ' | reads enabled: ' || r.has_enabled else '' end);
    end loop;
  end loop;
  -- who may run register_push_token / the push RPCs (1.4.0 = authenticated)
  for r in select p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')' as sig, p.oid
             from pg_proc p join pg_namespace s on s.oid = p.pronamespace
            where s.nspname = 'public' and p.proname in ('register_push_token', 'push_batch', 'push_dead_tokens', 'set_nb_reminder')
  loop
    insert into _n150 values ('1 grant', r.sig,
      'anon ' || has_function_privilege('anon', r.oid, 'execute') || ' | authenticated '
      || has_function_privilege('authenticated', r.oid, 'execute') || ' | service_role '
      || case when exists (select 1 from pg_roles where rolname = 'service_role')
              then has_function_privilege('service_role', r.oid, 'execute')::text else 'no role' end);
  end loop;

  -- 2. columns + rules of the tables V2 reads / extends (no rows)
  foreach t in array tabs loop
    if to_regclass('public.' || t) is null then
      insert into _n150 values ('2 col', t, 'missing');
      continue;
    end if;
    select string_agg(a.attname || ' ' || format_type(a.atttypid, a.atttypmod)
                      || case when a.attnotnull then ' not null' else '' end, ', ' order by a.attnum)
      into d from pg_attribute a where a.attrelid = ('public.' || t)::regclass and a.attnum > 0 and not a.attisdropped;
    insert into _n150 values ('2 col', t, coalesce(d, '-') || ' | rls ' ||
      (select c.relrowsecurity::text from pg_class c where c.oid = ('public.' || t)::regclass));
    for r in select conname, pg_get_constraintdef(oid) def from pg_constraint
              where conrelid = ('public.' || t)::regclass and contype in ('c', 'u', 'p') order by conname
    loop
      insert into _n150 values ('2 rule', t || '.' || r.conname, r.def);
    end loop;
    for r in select indexname, indexdef from pg_indexes where schemaname = 'public' and tablename = t
              and t in ('push_tokens', 'kl_calendar_days', 'kl_nb_reminders') order by 1
    loop
      insert into _n150 values ('2 index', t || '.' || r.indexname, r.indexdef);
    end loop;
  end loop;

  -- 3. counts only
  if to_regclass('public.push_tokens') is not null then
    insert into _n150 select '3 count', 'push_tokens total', count(*)::text from public.push_tokens;
    insert into _n150 select '3 count', 'push_tokens updated in the last 30 days (active)', count(*)::text
      from public.push_tokens where updated_at > now() - interval '30 days';
    insert into _n150 select '3 count', 'push_tokens updated in the last 7 days', count(*)::text
      from public.push_tokens where updated_at > now() - interval '7 days';
    insert into _n150 select '3 count', 'push_tokens platform ' || coalesce(platform, 'null'), count(*)::text
      from public.push_tokens group by platform;
    insert into _n150 select '3 count', 'students with a token', count(distinct user_id)::text from public.push_tokens;
    insert into _n150 select '3 count', 'students with 2+ tokens', count(*)::text
      from (select user_id from public.push_tokens group by user_id having count(*) > 1) x;
  end if;
  if to_regclass('public.profiles') is not null then
    insert into _n150 select '3 count', 'profiles total', count(*)::text from public.profiles;
  end if;
  if to_regclass('public.kl_nb_reminders') is not null then
    insert into _n150 select '3 count', 'kl_nb_reminders mode ' || mode, count(*)::text from public.kl_nb_reminders group by mode;
    insert into _n150 select '3 count', 'kl_nb_reminders total', count(*)::text from public.kl_nb_reminders;
  end if;
  if to_regclass('public.kl_nb_push_log') is not null then
    insert into _n150 select '3 count', 'kl_nb_push_log last 7 days', count(*)::text from public.kl_nb_push_log
     where day > (now() at time zone 'Africa/Algiers')::date - 7;
  end if;
  if to_regclass('public.kl_channel_members') is not null then
    execute $q$select count(*) filter (where joined and push), count(distinct user_id) filter (where joined and push)
                from public.kl_channel_members$q$ into n, d;
    insert into _n150 values ('3 count', 'channel bells ON (rows | students)', n || ' | ' || d);
  end if;
  if to_regclass('public.kl_channel_reads') is not null then
    insert into _n150 select '3 count', 'kl_channel_reads rows', count(*)::text from public.kl_channel_reads;
  end if;
  if to_regclass('public.kl_push_testers') is not null then
    insert into _n150 select '3 count', 'kl_push_testers rows', count(*)::text from public.kl_push_testers;
  end if;
  if to_regclass('public.kl_push_log') is not null then
    insert into _n150 select '3 count', 'kl_push_log last 7 days kind ' || coalesce(kind, 'comeback'), count(*)::text
      from public.kl_push_log where day > (now() at time zone 'Africa/Algiers')::date - 7 group by kind;
  end if;
  if to_regclass('public.user_reminder_state') is not null then
    execute $q$select count(*), count(*) filter (where unsubscribed) from public.user_reminder_state$q$ into n, d;
    insert into _n150 values ('3 count', 'user_reminder_state rows | unsubscribed', n || ' | ' || d);
  end if;

  -- 4. calendar coverage
  if to_regclass('public.kl_calendar_days') is not null then
    insert into _n150 select '4 calendar', 'first .. last day | rows', coalesce(min(day)::text, '-') || ' .. '
      || coalesce(max(day)::text, '-') || ' | ' || count(*) from public.kl_calendar_days;
    insert into _n150 select '4 calendar', 'kind ' || kind, count(*)::text from public.kl_calendar_days group by kind;
    insert into _n150 select '4 calendar', 'label ' || label, count(*)::text || ' (' || min(day) || ' .. ' || max(day) || ')'
      from public.kl_calendar_days group by label;
    insert into _n150 select '4 calendar', 'months Sep 2026 - Aug 2027 with NO row',
      coalesce(string_agg(to_char(mo, 'YYYY-MM'), ', ' order by mo), 'none')
      from generate_series('2026-09-01'::date, '2027-08-01'::date, interval '1 month') mo
     where not exists (select 1 from public.kl_calendar_days c where date_trunc('month', c.day) = mo);
    insert into _n150 select '4 calendar', 'rows Jun-Aug 2027 (summer / post-bac)', count(*)::text
      from public.kl_calendar_days where day between '2027-06-01' and '2027-08-31';
  else
    insert into _n150 values ('4 calendar', 'kl_calendar_days', 'missing');
  end if;

  -- 5. prayer times coverage
  if to_regclass('public.kl_prayer_times') is not null then
    select max(day) into m from public.kl_prayer_times;
    insert into _n150 select '5 prayer', 'first .. last day | rows', coalesce(min(day)::text, '-') || ' .. '
      || coalesce(max(day)::text, '-') || ' | ' || count(*) from public.kl_prayer_times;
    insert into _n150 select '5 prayer', 'days missing between first and last',
      ((max(day) - min(day) + 1) - count(*))::text from public.kl_prayer_times;
    insert into _n150 values ('5 prayer', 'days left before the table ends',
      coalesce((m - (now() at time zone 'Africa/Algiers')::date)::text, '-'));
  else
    insert into _n150 values ('5 prayer', 'kl_prayer_times', 'missing');
  end if;

  -- 6. templates
  if to_regclass('public.kl_notification_templates') is not null then
    execute $q$select count(*), count(*) filter (where enabled) from public.kl_notification_templates$q$ into n, d;
    insert into _n150 values ('6 template', 'rows | enabled', n || ' | ' || d);
    execute $q$select count(*), count(*) filter (where enabled) from public.kl_notification_templates
                where position('{name}' in title || body) > 0$q$ into n, d;
    insert into _n150 values ('6 template', 'rows with {name} | of them enabled', n || ' | ' || d);
    insert into _n150 select '6 template', 'with {name}: kind ' || kind || ' lang ' || lang, count(*)::text
      from public.kl_notification_templates where position('{name}' in title || body) > 0 group by kind, lang;
    insert into _n150 select '6 template', 'kind ' || kind, count(*)::text || ' (enabled ' || count(*) filter (where enabled) || ')'
      from public.kl_notification_templates group by kind;
  end if;

  -- 7. config (values of the push switches only)
  if to_regclass('public.app_config') is not null then
    insert into _n150 select '7 config', c.key, left(c.value::text, 300) from public.app_config c
     where c.key in ('push_enabled', 'push_missed_days', 'push_daily5_enabled', 'push_channels_enabled',
                     'push_channels_max_day', 'push_kind_caps', 'push_paused_kinds', 'nb_server_reminder',
                     'push_pct_min_answers', 'notif_v2', 'notif_v2_held', 'notif_v2_155');
    insert into _n150 select '7 config', 'ramadan (dates only)', coalesce(c.value ->> 'enabled', '-') || ' | '
      || coalesce(c.value ->> 'from', '-') || ' .. ' || coalesce(c.value ->> 'to', '-') || ' | channel_window '
      || coalesce((c.value -> 'channel_window')::text, '-') from public.app_config c where c.key = 'ramadan';
    insert into _n150 select '7 config', 'push_channel_testers (count only)',
      case when jsonb_typeof(c.value) = 'array' then jsonb_array_length(c.value)::text else '-' end
      from public.app_config c where c.key = 'push_channel_testers';
    if not exists (select 1 from public.app_config where key = 'notif_v2') then
      insert into _n150 values ('7 config', 'notif_v2', 'missing (good: 151 adds it with mode off)');
    end if;
  end if;

  -- 8. pg_cron
  if to_regclass('cron.job') is not null then
    execute $q$select count(*), coalesce(string_agg(jobname || ' [' || schedule || ']', ', ' order by jobname), '-') from cron.job$q$
      into n, d;
    insert into _n150 values ('8 cron', 'pg_cron installed: jobs', n || ' | ' || d);
  else
    insert into _n150 values ('8 cron', 'pg_cron', 'not installed (153: the Worker calls notif_retention() once a day)');
  end if;

  -- 9. V2 objects must not exist yet; size
  for t in select unnest(array['kl_notif_prefs', 'kl_notif_state', 'kl_notif_sends', 'kl_broadcasts', 'kl_notif_admins',
                               'kl_notif_daily_stats', 'kl_notif_counters']) loop
    insert into _n150 values ('9 new', 'table ' || t, case when to_regclass('public.' || t) is null then 'missing (good)' else 'EXISTS' end);
  end loop;
  insert into _n150 select '9 new', 'functions named notif_* / register_push_token_v2 / *_notif_prefs',
    count(*)::text from pg_proc p join pg_namespace s on s.oid = p.pronamespace
   where s.nspname = 'public' and (p.proname like 'notif\_%' or p.proname like '\_notif\_%'
                                   or p.proname in ('register_push_token_v2', 'get_notif_prefs', 'set_notif_prefs'));
  for t in select unnest(array['notif_v', 'app_build', 'lang', 'notif_perm', 'blocked_channels', 'last_seen_at']) loop
    insert into _n150 values ('9 new', 'push_tokens.' || t,
      case when exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'push_tokens'
                         and column_name = t) then 'EXISTS' else 'missing (good)' end);
  end loop;
  insert into _n150 values ('9 new', 'kl_calendar_days.source',
    case when exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'kl_calendar_days'
                       and column_name = 'source') then 'EXISTS' else 'missing (good: 155 adds it)' end);
  insert into _n150 values ('9 size', 'database', pg_size_pretty(pg_database_size(current_database())));
  insert into _n150 select '9 size', 'push_tokens + kl_push_log',
    pg_size_pretty(coalesce(pg_total_relation_size(to_regclass('public.push_tokens')), 0)
                   + coalesce(pg_total_relation_size(to_regclass('public.kl_push_log')), 0));
  insert into _n150 values ('9 role', 'service_role exists',
    exists (select 1 from pg_roles where rolname = 'service_role')::text);
end $$;

select section, item, detail from _n150 order by section, item;
rollback;
