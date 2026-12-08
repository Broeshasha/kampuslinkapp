-- 131_ROLLBACK_CHANNEL_READS.sql - undoes 131 WITHOUT deleting data: the 2 functions are removed (the app then
-- keeps read positions on the phone only); the table and its rows stay (run 131 again to bring the functions back).
-- Safe to run twice. Expected result (last select): rolled_back = true.
begin;
drop function if exists public.set_channel_reads(jsonb);
drop function if exists public.get_channel_reads();
commit;
select to_regprocedure('public.set_channel_reads(jsonb)') is null
   and to_regprocedure('public.get_channel_reads()') is null as rolled_back;
