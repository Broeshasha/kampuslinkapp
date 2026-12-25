-- Clips OFF again. Changes only this one switch.
update public.app_config set value = 'false'::jsonb where key = 'lesson_clips';
select value as lesson_clips from public.app_config where key = 'lesson_clips';
