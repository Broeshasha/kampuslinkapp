-- 166_ROLLBACK_BRAIN_MODE_TESTERS.sql - ONLY if Claude asks: brain OFF for everyone again (the phones fall back to
-- the old boxes at their next daily check). Nothing deleted. Safe to run twice.
-- Expected result: mode = off
begin;
update public.brain_settings set value = '"off"'::jsonb, updated_at = now() where key = 'mode';
commit;
select (select value #>> '{}' from public.brain_settings where key = 'mode') as mode;
