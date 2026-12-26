-- 244_ROLLBACK_AUTO_DELETE_SWITCH.sql : ONLY if the advisor asks AND with the founder's written OK. Safe to run twice.
-- WARNING: after this the two automatic deletes work again WITHOUT a switch (push log after 90 days, app version per day after 60 days).
-- It deletes nothing by itself. The helper and the app_config line stay (nobody reads them any more).
begin;
set local lock_timeout = '5s';
do $chg$
declare r record; v_def text; v_md5 text;
begin
  for r in select * from (values
      ('public.notif_retention(integer)', '8ea306cdcbdd63bf88f4e161a41127ee', '30550408852020001aa7f2f2fb5040be',
       'where day < v_cut and public._auto_delete_on() order by id limit 50000',
       'where day < v_cut order by id limit 50000'),
      ('public.god_compute_day(date, boolean, text)', 'dd3e3e4617be7f6f76b2899188847782', 'b2396da5044e1004460a38a6c032e3bd',
       'where day < public.algiers_today() - 60 and public._auto_delete_on();',
       'where day < public.algiers_today() - 60;')) x(fn, md5_before, md5_after, line_before, line_after)
  loop
    if to_regprocedure(r.fn) is null then raise exception '244 ROLLBACK STOPPED: % is missing. Nothing changed. Send this line to Claude.', r.fn; end if;
    select md5(replace(p.prosrc, chr(13), '')), pg_get_functiondef(p.oid) into v_md5, v_def from pg_proc p where p.oid = to_regprocedure(r.fn);
    continue when v_md5 = r.md5_after;                                             -- already done
    if v_md5 <> r.md5_before then raise exception '244 ROLLBACK STOPPED: % is not the known text (%). Nothing changed. Send this line to Claude.', r.fn, v_md5; end if;
    execute replace(v_def, r.line_before, r.line_after);
    select md5(replace(p.prosrc, chr(13), '')) into v_md5 from pg_proc p where p.oid = to_regprocedure(r.fn);
    if v_md5 <> r.md5_after then raise exception '244 ROLLBACK STOPPED: % did not become the expected text. Nothing changed. Send this line to Claude.', r.fn; end if;
  end loop;
end $chg$;
commit;
select count(*) = 2 as old_texts_back from pg_proc p where (p.oid = to_regprocedure('public.notif_retention(integer)') and md5(replace(p.prosrc, chr(13), '')) = '30550408852020001aa7f2f2fb5040be')
  or (p.oid = to_regprocedure('public.god_compute_day(date, boolean, text)') and md5(replace(p.prosrc, chr(13), '')) = 'b2396da5044e1004460a38a6c032e3bd');
