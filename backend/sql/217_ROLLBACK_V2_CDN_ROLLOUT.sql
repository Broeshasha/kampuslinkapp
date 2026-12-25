-- 217_ROLLBACK_V2_CDN_ROLLOUT.sql  (only if the advisor says so). Closes V2 for students at once: percent 0, and the app can no
-- longer ask for the CDN list (build 22 then uses the old way: test accounts only). Nothing is deleted; student progress stays.
-- FASTER way to close V2 without a rollback:  select public.content_v2_rollout(0);
-- Expected result: cdn_percent = 0 | students_can_ask = false
begin;
update public.content_v2_settings set value = '0'::jsonb, updated_at = now() where key = 'cdn_percent';
do $r$ begin
  if to_regprocedure('public.content_v2_index(integer)') is not null then revoke execute on function public.content_v2_index(integer) from authenticated; end if;
end $r$;
commit;
select (select value from public.content_v2_settings where key = 'cdn_percent') as cdn_percent,
       has_function_privilege('authenticated', 'public.content_v2_index(integer)', 'execute') as students_can_ask;
