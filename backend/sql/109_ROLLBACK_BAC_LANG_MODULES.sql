-- 109_ROLLBACK_BAC_LANG_MODULES.sql - undoes 109 ONLY while 3008/3009 have no lessons (before the upload).
-- Stays in the repo (never part of a hand-off).
begin;
do $c$ begin
  if exists (select 1 from public.learn_lessons where module_id in (3008, 3009)) then
    raise exception '109 ROLLBACK STOPPED: 3008/3009 already have lessons. Nothing changed.';
  end if;
end $c$;
delete from public.kl_module_links where module_id in (3008, 3009);
delete from public.kl_module_meta where module_id in (3008, 3009);
delete from public.study_modules where id in (3008, 3009) and name in ('ARAB', 'FRAN');
commit;
