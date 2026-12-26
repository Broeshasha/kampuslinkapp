-- Buddy and private notes closed again for everyone. No note, photo or buddy pair is deleted.
update public.app_config set value = 'false'::jsonb where key in ('social_buddy','social_notes');
select key, value from public.app_config where key in ('social_buddy','social_notes') order by key;
