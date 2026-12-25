-- 235_CLIPS_ON.sql (founder, 26 Dec 2026): short lesson clips ON.
-- Changes ONE switch: app_config lesson_clips = true. Nothing else.
-- Who sees clips: only app version 1.4.2 (build 22) and newer. Older apps do not know this switch.
-- Turn off again at any time (one line):
--   update public.app_config set value = 'false'::jsonb where key = 'lesson_clips';
-- Expected result: lesson_clips = true | ready = true
insert into public.app_config (key, value) values ('lesson_clips', 'true'::jsonb)
on conflict (key) do update set value = excluded.value;

select value as lesson_clips, value = 'true'::jsonb as ready from public.app_config where key = 'lesson_clips';
