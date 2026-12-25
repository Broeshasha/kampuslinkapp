-- 231_ROLLBACK_LESSON_BLOCK_FIX.sql  (only if the advisor says so). Closes the function. Corrected texts stay; every old text is in content_v2_log.
-- Expected result: script_can_fix = false
begin;
do $r$ begin
  if to_regprocedure('public.content_fix_blocks(jsonb)') is not null then revoke execute on function public.content_fix_blocks(jsonb) from service_role; end if;
end $r$;
commit;
select coalesce(has_function_privilege('service_role', to_regprocedure('public.content_fix_blocks(jsonb)')::oid, 'execute'), false) as script_can_fix;
