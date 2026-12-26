-- 252_SLIM_OLD_V1.sql  (founder + advisor 26 Dec 2026: the old type of a lesson leaves the database when almost nobody needs it from there)
--
-- What it does: makes skill B (slim_old_v1) possible. No lesson changes here; the switch is off. The work itself is done by the functions of SQL 250.
--   Old-type lessons (V1) are read from Cloudflare by every app since 1.4.0; the database is only the way out when Cloudflare does not answer.
--   For a slim module four functions now say "content_on_cdn" instead of giving half a lesson. The phone then keeps what it has and tries again:
--     get_module_manifest, get_lesson_bundle, get_practice, get_module_bundle.  cdn_module_export refuses too, so no half lesson can be published.
--   For every module that is not slim they work exactly as today. Exam papers, slides, glossary, cards and questions of the old type are never slimmed:
--   the server needs the exam papers to count a student's points.
-- Gate (inside the database, SQL 250): 98 % of the students of the last 30 days on build 22 or newer, and the module has its new type live.
-- STOPS (changes nothing) if 250 has not run or a live function is not the known text.
-- Safe to run twice. Test: 253_TEST_SLIM_OLD_V1.sql. Rollback: 252_ROLLBACK_SLIM_OLD_V1.sql (refuses while an old module is slim).
-- Expected result: slim_now = 0 | readers = 5 | rights_ok = true | ready = true
begin;
set local lock_timeout = '5s';
do $s$ begin
  if to_regprocedure('public.slim_lesson_change(uuid, text, text, text)') is null then raise exception '252 STOPPED: run 250 first. Nothing changed.'; end if;
end $s$;

create or replace function public._slim_open(p_module bigint, p_part text)
returns boolean language plpgsql stable security definer set search_path = pg_catalog, pg_temp as $f$
begin perform public._slim_stop(p_module, p_part); return true; end $f$;
revoke all on function public._slim_open(bigint, text) from public, anon, authenticated, service_role;

do $p$
declare r record; v_def text; v_new text; h text; v_acl text; v_bad text := '';
begin
  for r in select * from (values
      ('get_module_manifest(bigint, text[], boolean)', '5dbfe838147b14f742da8608672bb06e', 'if not public.user_in_module(p_module) and not prev then raise exception ''not_in_module''; end if;', 'p_module'),
      ('get_practice(bigint, text, text[], boolean)', '1ac6c594a8a8609c960fb4563b468dd1', 'if not public.user_in_module(p_module) and not prev then raise exception ''not_in_module''; end if;', 'p_module'),
      ('get_lesson_bundle(bigint, text[], boolean)', 'ac072c9db2b9a29cf3b6e74b467baeec', 'if not public.user_in_module(mid) and not prev then raise exception ''not_in_module''; end if;', 'mid'),
      ('get_module_bundle(bigint, text[])', 'a36afd7a10351d6412484de4a5e1b62f', 'if not public.user_in_module(p_module) then raise exception ''not_in_module''; end if;', 'p_module'),
      ('cdn_module_export(bigint)', 'aa3053e19d924c003261464b4a1077ac', 'from public.study_modules m where m.id = p_module', '')) x(f, md5, a, v) loop
    if to_regprocedure('public.' || r.f) is null then raise exception '252 STOPPED: % is not here. Nothing changed. Send this line to Claude.', r.f; end if;
    select md5(replace(p.prosrc, chr(13), '')), p.proacl::text into h, v_acl from pg_proc p where p.oid = to_regprocedure('public.' || r.f);
    v_def := replace(pg_get_functiondef(to_regprocedure('public.' || r.f)), chr(13), '');
    if position('public._slim_stop(' in v_def) > 0 or position('public._slim_open(' in v_def) > 0 then continue; end if;
    if h <> r.md5 then v_bad := v_bad || ' ' || split_part(r.f, '(', 1) || '=' || h; continue; end if;                 -- look at all five, then stop
    if (length(v_def) - length(replace(v_def, r.a, ''))) <> length(r.a) then raise exception '252 STOPPED: % has another shape. Nothing changed.', r.f; end if;
    v_new := replace(v_def, r.a, r.a || case when r.v = '' then ' and public._slim_open(p_module, ''v1'')' else chr(10) || '  perform public._slim_stop(' || r.v || ', ''v1'');' end);
    execute v_new;
    if v_acl is distinct from (select p.proacl::text from pg_proc p where p.oid = to_regprocedure('public.' || r.f)) then raise exception '252 STOPPED: the rights of % changed. Nothing changed.', r.f; end if;
  end loop;
  if v_bad <> '' then raise exception '252 STOPPED, not the known text:%. Nothing changed. Send this line to Claude.', v_bad; end if;
end $p$;
commit;

select x.*, (x.readers = 5 and x.rights_ok) as ready from (select
  (select count(*) from public.kl_slim_modules where part = 'v1') as slim_now,
  (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('get_module_manifest', 'get_practice', 'get_lesson_bundle', 'get_module_bundle', 'cdn_module_export') and prosrc ~ '_slim_(stop|open)\(') as readers,
  not has_function_privilege('authenticated', 'public._slim_open(bigint, text)', 'execute') and has_function_privilege('authenticated', 'public.get_module_manifest(bigint, text[], boolean)', 'execute') as rights_ok) x;
