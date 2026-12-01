-- 73_ROLLBACK_DAILY5_SOURCES.sql
-- Stops the picker from reading the sources (revokes execute). No DROP: the
-- function stays but nobody outside the database can call it.

begin;

revoke execute on function public.daily5_sources() from anon, authenticated;

commit;

select has_function_privilege('anon', 'public.daily5_sources()', 'execute') as anon_can_call;
