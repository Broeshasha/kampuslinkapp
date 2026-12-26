-- 252_ROLLBACK_SLIM_OLD_V1.sql : ONLY if the advisor asks. Safe to run twice. Deletes nothing, changes no lesson.
-- REFUSES while an old-type module is slim: first the undo tool. The five readers get their old text back.
begin;
set local lock_timeout = '5s';
do $r$
declare r record; v_def text;
begin
  if to_regclass('public.kl_slim_modules') is null then return; end if;
  if exists (select 1 from public.kl_slim_modules where part = 'v1') then raise exception '252 ROLLBACK STOPPED: an old-type module is slim. Undo it first. Nothing changed.'; end if;
  update public.app_config set value = 'false'::jsonb where key = 'slim_old_v1';
  for r in select p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('get_module_manifest', 'get_practice', 'get_lesson_bundle', 'get_module_bundle', 'cdn_module_export') loop
    v_def := replace(pg_get_functiondef(r.oid), chr(13), '');
    v_def := replace(replace(replace(v_def, chr(10) || '  perform public._slim_stop(p_module, ''v1'');', ''), chr(10) || '  perform public._slim_stop(mid, ''v1'');', ''), ' and public._slim_open(p_module, ''v1'')', '');
    execute v_def;
  end loop;
end $r$;
commit;
select count(*) = 5 as rolled_back from pg_proc where pronamespace = 'public'::regnamespace and md5(replace(prosrc, chr(13), '')) in
  ('5dbfe838147b14f742da8608672bb06e', '1ac6c594a8a8609c960fb4563b468dd1', 'ac072c9db2b9a29cf3b6e74b467baeec', 'a36afd7a10351d6412484de4a5e1b62f', 'aa3053e19d924c003261464b4a1077ac');
