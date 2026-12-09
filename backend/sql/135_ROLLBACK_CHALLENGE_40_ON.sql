-- 135_ROLLBACK_CHALLENGE_40_ON.sql - switch off: the app offers 5 / 10 questions only again (nothing deleted).
-- Safe to run twice. Expected result: challenge_40_off = true
begin;
insert into public.app_config (key, value) values ('p2_challenge_40', 'false'::jsonb)
on conflict (key) do update set value = 'false'::jsonb, updated_at = now();
commit;
select (select value from public.app_config where key = 'p2_challenge_40') = 'false'::jsonb as challenge_40_off;
