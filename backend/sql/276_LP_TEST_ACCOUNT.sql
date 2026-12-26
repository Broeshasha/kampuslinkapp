-- 276_LP_TEST_ACCOUNT.sql  (26 Dec 2026): ONE test account sees LP while LP is still closed for everybody else. Run AFTER 270.
-- BEFORE RUNNING: put the e-mail of the TEST account between the quotes. Do not save this file with a real e-mail in it.
-- What it does (nothing deleted): 1) that account becomes a test account (content_v2_testers), 2) its stream becomes LP (3AS).
--   A test account also gets Islamic sciences 3028: only in "Me > Content V2 preview" (the founder's account and debug builds), as a draft.
-- Use a TEST account only: its Study tab shows the LP subjects from now on. Its progress in other subjects is kept.
-- BACK TO ANOTHER STREAM: in the app (build 22 or later), "change my stream" in the profile. No SQL needed.
-- STOPS (changes nothing) if the e-mail is not found or 270 has not run. Safe to run twice.
-- Expected result: account_on_lp = 1 | subjects = 9 | islamic_for_tester = true | ready = true
do $$
declare v_mail text := 'TEST-ACCOUNT-EMAIL'; u uuid;
begin
  if (select count(*) from public.study_modules where id between 3025 and 3031 and speciality_id = 78) <> 7 then raise exception 'STOP: run 270 first. Nothing was changed.'; end if;
  select id into u from auth.users where lower(email) = lower(trim(v_mail));
  if u is null or not exists (select 1 from public.profiles where id = u) then raise exception 'STOP: no account with this e-mail. Nothing was changed.'; end if;
  insert into public.content_v2_testers (user_id, note) values (u, 'LP test account (276)') on conflict (user_id) do nothing;
  update public.profiles set track = 'bac', speciality_id = 78, bac_stream = 'LP', academic_year = '3AS', bac_year = '3AS', current_semester = null, university_id = null where id = u;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, false);
end $$;

select x.*, (x.account_on_lp = 1 and x.subjects = 9 and x.islamic_for_tester) as ready from (select
  (select count(*) from public.profiles where id = auth.uid() and speciality_id = 78) as account_on_lp,
  (select count(*) from public.my_module_ids() m where m <> 3028) as subjects,
  (select public.user_in_module(3028)) as islamic_for_tester) x;
