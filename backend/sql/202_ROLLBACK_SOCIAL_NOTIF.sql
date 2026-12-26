-- 202_ROLLBACK_SOCIAL_NOTIF.sql - ONLY if the advisor asks. Stops every social alert, deletes nothing (no DROP).
-- The wider kind list stays: it only ALLOWS more names, and going back would be refused if a social row exists.
-- kl_social_prefs stays (the students' choices). Running 202 again turns it back on. Safe to run twice.
-- Expected result: callable = 0 | old_kinds_still_ok = true
begin;
do $r$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p where p.pronamespace = 'public'::regnamespace
             and p.proname in ('get_social_prefs', 'set_social_prefs', 'social_due', 'social_hold_kind') loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f.sig);
  end loop;
end $r$;
commit;
select (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace
          and p.proname in ('get_social_prefs', 'set_social_prefs', 'social_due', 'social_hold_kind')
          and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('service_role', p.oid, 'execute'))) as callable,
  (select bool_and(position('''' || k || '''' in pg_get_constraintdef(c.oid)) > 0)
     from pg_constraint c, unnest(array['study', 'channels', 'broadcast', 'nb', 'challenge', 'test']) k
    where c.conrelid = 'public.kl_notif_sends'::regclass and c.conname = 'kl_notif_sends_kind_check') as old_kinds_still_ok;
