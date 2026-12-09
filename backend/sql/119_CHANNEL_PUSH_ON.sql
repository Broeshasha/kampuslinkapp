-- 119_CHANNEL_PUSH_ON.sql  (founder 5 Dec: "channel notifications ON now")
--
-- Turns ON the channel bell pushes: app_config push_channels_enabled = true. Nothing else changes.
-- The rules stay exactly as they are (SQL 105 + 115, push_batch):
--   - only channels the student joined AND rang the bell for (kl_channel_members joined + push),
--   - only 13:05-21:59 (Algiers), one push per channel per day, max 3 a day per student (push_channels_max_day),
--   - never in school hours (Sun/Mon/Wed/Thu before 17:00, Tue before 12:00; Fri + Sat free),
--   - never at night and never from 30 min before to 30 min after Maghrib (115 quiet rule: the whole push run
--     sends nothing in a quiet time, channel pushes included).
-- Only the NEW app (1.4.1+) has channels and the bell; students on 1.4.0 are never in kl_channel_members.
-- STOPS (changes nothing) if push_batch is not the 115 version or the 121 version (both have the quiet rule).
-- Safe to run twice. No DROP, no delete. Test: 120_TEST_CHANNEL_PUSH_ON.sql (changes nothing).
-- Back to OFF (only if asked): 119_ROLLBACK_CHANNEL_PUSH_ON.sql.
-- Expected result (last select): switch_on = true | max_day = 3 | quiet_rule = true | ready = true

begin;

do $chk$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'push_batch';
  if h is distinct from '1bc312ab1f1af029ffdcce998228e1d3' and h is distinct from '261dba98b9d2e6957ddfa6529c7b649a' then
    raise exception '119 STOPPED: the live push_batch is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
  if to_regclass('public.kl_channel_push_log') is null or to_regclass('public.kl_prayer_times') is null then
    raise exception '119 STOPPED: 105 and 115 must run first. Nothing changed.';
  end if;
end $chk$;

insert into public.app_config (key, value) values ('push_channels_enabled', 'true'::jsonb)
on conflict (key) do update set value = excluded.value, updated_at = now();

insert into public.app_config (key, value) values ('push_channels_max_day', '3'::jsonb)
on conflict (key) do nothing;

commit;

-- Check (read only)
select
  (select value from public.app_config where key = 'push_channels_enabled') = 'true'::jsonb as switch_on,
  public._cfg_int('push_channels_max_day', 3) as max_day,
  (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'push_batch')
    in ('1bc312ab1f1af029ffdcce998228e1d3', '261dba98b9d2e6957ddfa6529c7b649a') as quiet_rule,
  (select value from public.app_config where key = 'push_channels_enabled') = 'true'::jsonb
    and public._cfg_int('push_channels_max_day', 3) = 3
    and (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'push_batch')
        in ('1bc312ab1f1af029ffdcce998228e1d3', '261dba98b9d2e6957ddfa6529c7b649a') as ready;
