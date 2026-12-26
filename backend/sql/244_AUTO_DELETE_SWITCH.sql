-- 244_AUTO_DELETE_SWITCH.sql  (founder rule 26 Dec 2026: no new automatic delete without his written OK)
--
-- What it does: ONE switch, app_config key 'auto_delete_logs', set to false = nothing is deleted. Two automatic deletes obey it:
--   1) notif_retention (SQL 153): push log kl_notif_sends older than 90 days. Called by the pg_cron job "notif-retention" AND by kl-push:
--      both call this function, so kl-push needs no change.
--   2) god_compute_day (SQL 186): kl_app_seen older than 60 days.
--   In each function ONE condition is added to ONE line; the rest of the live text stays as it is, byte for byte.
--   Missing or odd value = false. No row, table or job is deleted. purge-client-ops (SQL 44, November) is not touched.
-- STOPS (changes nothing) if one of the two live functions is not the known text.
-- Safe to run twice (a switch that is already there keeps its value). Test: 245_TEST_AUTO_DELETE_SWITCH.sql. Rollback: 244_ROLLBACK_AUTO_DELETE_SWITCH.sql.
-- Switch on, ONLY after the founder's written OK:
--   update public.app_config set value = 'true'::jsonb, updated_at = now() where key = 'auto_delete_logs';
-- Expected result: deletes_now = false | both_obey = true | ready = true
begin;
set local lock_timeout = '5s';
insert into public.app_config (key, value) values ('auto_delete_logs', 'false'::jsonb) on conflict (key) do nothing;

create or replace function public._auto_delete_on()
returns boolean language sql stable security definer set search_path = pg_catalog, pg_temp as $f$
  select coalesce((select c.value = 'true'::jsonb from public.app_config c where c.key = 'auto_delete_logs'), false)
$f$;
revoke all on function public._auto_delete_on() from public, anon, authenticated;
grant execute on function public._auto_delete_on() to service_role;

do $chg$
declare r record; v_def text; v_md5 text;
begin
  for r in select * from (values
      ('public.notif_retention(integer)', '30550408852020001aa7f2f2fb5040be', '8ea306cdcbdd63bf88f4e161a41127ee',
       'where day < v_cut order by id limit 50000',
       'where day < v_cut and public._auto_delete_on() order by id limit 50000'),
      ('public.god_compute_day(date, boolean, text)', 'b2396da5044e1004460a38a6c032e3bd', 'dd3e3e4617be7f6f76b2899188847782',
       'where day < public.algiers_today() - 60;',
       'where day < public.algiers_today() - 60 and public._auto_delete_on();')) x(fn, md5_before, md5_after, line_before, line_after)
  loop
    if to_regprocedure(r.fn) is null then raise exception '244 STOPPED: % is missing. Nothing changed. Send this line to Claude.', r.fn; end if;
    select md5(replace(p.prosrc, chr(13), '')), pg_get_functiondef(p.oid) into v_md5, v_def from pg_proc p where p.oid = to_regprocedure(r.fn);
    continue when v_md5 = r.md5_after;                                             -- already done
    if v_md5 <> r.md5_before then raise exception '244 STOPPED: % is not the known text (%). Nothing changed. Send this line to Claude.', r.fn, v_md5; end if;
    execute replace(v_def, r.line_before, r.line_after);
    select md5(replace(p.prosrc, chr(13), '')) into v_md5 from pg_proc p where p.oid = to_regprocedure(r.fn);
    if v_md5 <> r.md5_after then raise exception '244 STOPPED: % did not become the expected text. Nothing changed. Send this line to Claude.', r.fn; end if;
  end loop;
end $chg$;
commit;

select x.*, (not x.deletes_now and x.both_obey) as ready from (select public._auto_delete_on() as deletes_now,
  (select count(*) = 2 from pg_proc p where (p.oid = to_regprocedure('public.notif_retention(integer)') and md5(replace(p.prosrc, chr(13), '')) = '8ea306cdcbdd63bf88f4e161a41127ee')
     or (p.oid = to_regprocedure('public.god_compute_day(date, boolean, text)') and md5(replace(p.prosrc, chr(13), '')) = 'dd3e3e4617be7f6f76b2899188847782')) as both_obey) x;
