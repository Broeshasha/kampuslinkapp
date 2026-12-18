-- 166_BRAIN_MODE_TESTERS.sql - Brain V1: switch the brain ON for the test accounts only (content_v2_testers).
-- Run ONLY when Claude says so: after kl-brain is deployed, the brain CDN files are online, and a test build with
-- KL_BRAIN_URL is on the founder's phone. Every other student stays exactly as today (brain off).
-- To switch it off again later: Claude gives a one-line file (mode = off). Nothing is deleted. Safe to run twice.
-- Expected result (last select): mode = testers | testers = (number of test accounts, > 0) | ready = true
begin;
do $chk$
begin
  if to_regclass('public.brain_settings') is null or to_regprocedure('public._brain_on(uuid)') is null then
    raise exception 'STOP: run 160 and 161 first. Nothing changed.';
  end if;
  if not exists (select 1 from public.content_v2_testers) then
    raise exception 'STOP: no test accounts in content_v2_testers. Nothing changed.';
  end if;
end $chk$;
update public.brain_settings set value = '"testers"'::jsonb, updated_at = now() where key = 'mode';
commit;
select (select value #>> '{}' from public.brain_settings where key = 'mode') as mode,
  (select count(*) from public.content_v2_testers) as testers,
  (select value #>> '{}' from public.brain_settings where key = 'mode') = 'testers'
    and exists (select 1 from public.content_v2_testers) as ready;
