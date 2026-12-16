-- 143_ROLLBACK_CONTENT_V2_MODULES.sql  (undo of 143)
-- Removes ONLY what 143 added and logged in content_v2_log: the link 3020 -> GE and the name rows of 3015 / 3020.
-- The module rows 3015 / 3020 STAY (module rows are never deleted, hard rule 3): without names, links or published
-- lessons nobody sees them. Refuses if V2 lessons were already imported into 3015 / 3020 (run the V2 kill switch
-- content_v2_set_state(module, 'off') instead). Safe to run twice.
-- Expected result: ge_link = false | names_left = 0
begin;

do $chk$ begin
  if exists (select 1 from public.learn_lessons where module_id in (3015, 3020)) then
    raise exception '143 ROLLBACK STOPPED: 3015 / 3020 already have lessons. Use content_v2_set_state(module, ''off''). Nothing changed.';
  end if;
end $chk$;

delete from public.kl_module_links k
 using public.content_v2_log g
 where g.file = '143' and g.action = 'module_link'
   and k.module_id = (g.detail ->> 'module_id')::bigint and k.speciality_id = (g.detail ->> 'speciality_id')::int;
delete from public.kl_module_meta mm
 using public.content_v2_log g
 where g.file = '143' and g.action = 'module_meta' and mm.module_id = (g.detail ->> 'module_id')::bigint;
delete from public.content_v2_log where file = '143' and action in ('module_link', 'module_meta');

commit;

select exists (select 1 from public.kl_module_links where module_id = 3020 and speciality_id = 77) as ge_link,
       (select count(*) from public.kl_module_meta where module_id in (3015, 3020)) as names_left;
