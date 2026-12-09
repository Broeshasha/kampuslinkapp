-- 136_TEST_CHALLENGE_40_ON.sql - run AFTER 135. Read only. Expected one row: test = 'CHALLENGE 40 TEST: PASSED'
select case when (select value from public.app_config where key = 'p2_challenge_40') = 'true'::jsonb
                 and (select value from public.app_config where key = 'p2_challenge') = 'true'::jsonb
            then 'CHALLENGE 40 TEST: PASSED'
            else 'CHALLENGE 40 TEST: FAILED (p2_challenge_40 or p2_challenge is not true)' end as test;
