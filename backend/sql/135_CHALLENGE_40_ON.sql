-- 135_CHALLENGE_40_ON.sql  (founder 9 Dec: Challenge a friend with 20 / 30 / 40 questions)
-- RUN ONLY AFTER the kl-challenge Worker with 5..40 questions is deployed (commit d23997a). Before that the Worker
-- refuses 20/30/40 and the app would show an error when sending.
-- One switch for everyone: app_config p2_challenge_40 = true (the app then offers 5/10/20/30/40 and may cap to the
-- questions available). No table changed, nothing deleted. Safe to run twice.
-- Test: 136_TEST_CHALLENGE_40_ON.sql. Rollback: 135_ROLLBACK_CHALLENGE_40_ON.sql (switch false = 5/10 only).
-- Expected result (last select): challenge_40_on = true
begin;
insert into public.app_config (key, value) values ('p2_challenge_40', 'true'::jsonb)
on conflict (key) do update set value = 'true'::jsonb, updated_at = now();
commit;
select (select value from public.app_config where key = 'p2_challenge_40') = 'true'::jsonb as challenge_40_on;
