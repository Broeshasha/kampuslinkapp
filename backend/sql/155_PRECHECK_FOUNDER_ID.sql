-- 155_PRECHECK_FOUNDER_ID.sql (READ ONLY, changes nothing). Run it BEFORE 155.
-- It shows which account the founder id in 155 belongs to, so you can check it is YOU before anything is saved.
-- Expected: one row: your_id = 83c13571-69e7-4a3c-be8b-c0a2cc005adb | profile_found = true | your_username = YOUR username
--           | created = 2026-08-20 ... | signed_in_with = google
-- If profile_found = false or the username is not yours: do NOT run 155; send this result to Claude.
select '83c13571-69e7-4a3c-be8b-c0a2cc005adb'::uuid as your_id,
       exists (select 1 from public.profiles where id = '83c13571-69e7-4a3c-be8b-c0a2cc005adb'::uuid) as profile_found,
       (select username from public.profiles where id = '83c13571-69e7-4a3c-be8b-c0a2cc005adb'::uuid) as your_username,
       (select created_at from auth.users where id = '83c13571-69e7-4a3c-be8b-c0a2cc005adb'::uuid) as created,
       (select raw_app_meta_data ->> 'provider' from auth.users where id = '83c13571-69e7-4a3c-be8b-c0a2cc005adb'::uuid)
         as signed_in_with;
