-- 250_ROLLBACK_SLIM_LESSONS.sql : ONLY if the advisor asks. Safe to run twice. Deletes nothing, changes no lesson.
-- REFUSES while a module is slim: first the undo tool, module by module. Run 252_ROLLBACK first.
-- The guards go to sleep, the two readers get their old text back, the functions are closed for everybody.
begin;
set local lock_timeout = '5s';
do $r$
declare r record; f text; v_def text;
begin
  if to_regclass('public.kl_slim_modules') is null then return; end if;
  if exists (select 1 from public.kl_slim_modules) then raise exception '250 ROLLBACK STOPPED: % module(s) are slim. Undo them first. Nothing changed.', (select count(*) from public.kl_slim_modules); end if;
  if exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname = 'cdn_module_export' and prosrc like '%\_slim\_open(%') then raise exception '250 ROLLBACK STOPPED: run 252_ROLLBACK first. Nothing changed.'; end if;
  update public.app_config set value = 'false'::jsonb where key = 'slim_lessons';
  for r in select * from (values
      ('get_my_content_v2(bigint, text)', 'if public._slim_is(p_module, ''v2'') or not (', 'if not ('),
      ('content_v2_export(bigint, text)', 'perform public._slim_stop(p_module, ''v2'');' || chr(10) || '  ', '')) x(f, a, b) loop
    v_def := replace(pg_get_functiondef(to_regprocedure('public.' || r.f)), chr(13), '');
    if position(r.a in v_def) > 0 then execute replace(v_def, r.a, r.b); end if;
  end loop;
  for r in select tgrelid::regclass as t from pg_trigger where tgname = 'trg_slim_keep' loop execute format('alter table %s disable trigger trg_slim_keep', r.t); end loop;
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^slim_lesson_' loop
    execute 'revoke all on function ' || f || ' from public, anon, authenticated, service_role';
    if exists (select 1 from pg_roles where rolname = 'kl_backup') then execute 'revoke all on function ' || f || ' from kl_backup'; end if;
  end loop;
end $r$;
commit;
select (select count(*) from pg_trigger where tgname = 'trg_slim_keep' and tgenabled <> 'D') = 0
   and (select bool_and(md5(replace(prosrc, chr(13), '')) in ('d8c697d4f0fa9af50a6660b5f520e593', '592c1963e6c4eedbfa1727e3e233d224')) from pg_proc
         where pronamespace = 'public'::regnamespace and proname in ('get_my_content_v2', 'content_v2_export')) as rolled_back;
