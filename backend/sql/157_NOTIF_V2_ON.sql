-- 157_NOTIF_V2_ON.sql  (Notifications V2 ON; NOTIF_V2_DECISIONS.md "Proof before ON") - run ONLY with the founder's
-- yes, after: kl-push v2 deployed with mode off, ONE shadow day, the lead's check of the plan log, the phone proof.
--
-- In ONE transaction:
--   1) app_config notif_v2 mode = 'on'  -> kl-push v2 sends; it stops calling the old push_batch path.
--   2) app_config nb_server_reminder enabled = false -> the SQL 129 Night Battle reminder stops, so a student never
--      gets two Night Battle pushes (V2 sends nb_before + nb_start instead).
-- Nothing else changes; the old functions stay as they are (rollback = 157_ROLLBACK, the old path sends again).
-- STOPS (changes nothing) if push_batch / _push_batch_at are not the 129 texts or 151 / 153 / 155 did not run.
-- Test: 158_TEST_NOTIF_V2_ON.sql. Expected result: mode = on | nb_server_reminder_off = true | ready = true
--
-- Runbook one-liner for the SHADOW day (plan + log, sends nothing; the old system keeps sending), founder yes first:
--   update public.app_config set value = value || '{"mode": "shadow"}'::jsonb, updated_at = now() where key = 'notif_v2';
-- and back to off:
--   update public.app_config set value = value || '{"mode": "off"}'::jsonb, updated_at = now() where key = 'notif_v2';

begin;

do $chk$
declare h text; f text; want text;
begin
  for f, want in select * from (values
      ('push_batch',          '261dba98b9d2e6957ddfa6529c7b649a'),
      ('_push_batch_at',      '4b76802e5a94f993906583a2a0975ad4'),
      ('register_push_token', 'ee2d74da3aa5f254820707b94fe2881e'),
      ('_push_quiet_reason',  '71c1cac8eea7c35f3e4bd2aa7865310b')) v(a, b)
  loop
    select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname = f;
    if h is distinct from want then
      raise exception 'STOP: % changed (md5 %), send this line to Claude. Nothing changed.', f, h;
    end if;
  end loop;
  if (select value ->> 'mode' from public.app_config where key = 'notif_v2') is null
     or to_regprocedure('public.notif_due(timestamptz, jsonb)') is null
     or to_regprocedure('public.notif_admin_whoami()') is null
     or not has_function_privilege('authenticated', 'public.register_push_token_v2(text, text, smallint, integer, text, boolean, text[])', 'execute')
     or (exists (select 1 from pg_roles where rolname = 'service_role')
         and not has_function_privilege('service_role', 'public.notif_due(timestamptz, jsonb)', 'execute')) then
    raise exception 'STOP: 151, 153 and 155 must be live first, send this line to Claude. Nothing changed.';
  end if;
  if not exists (select 1 from public.app_config where key = 'nb_server_reminder') then
    raise exception 'STOP: app_config nb_server_reminder (SQL 129) missing, send this line to Claude. Nothing changed.';
  end if;
end $chk$;

update public.app_config set value = value || '{"mode": "on"}'::jsonb, updated_at = now() where key = 'notif_v2';
update public.app_config set value = (case when jsonb_typeof(value) = 'object' then value else '{}'::jsonb end)
       || '{"enabled": false}'::jsonb, updated_at = now() where key = 'nb_server_reminder';

commit;

select (select value ->> 'mode' from public.app_config where key = 'notif_v2') as mode,
  (select value -> 'enabled' from public.app_config where key = 'nb_server_reminder') = 'false'::jsonb as nb_server_reminder_off,
  (select value ->> 'mode' from public.app_config where key = 'notif_v2') = 'on'
    and public._nb_server_cfg((now() at time zone 'Africa/Algiers')::date) is null as ready;
