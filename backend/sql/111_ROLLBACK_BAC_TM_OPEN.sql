-- 111_ROLLBACK_BAC_TM_OPEN.sql - closes TM again (students who already picked TM keep their profile).
-- Stays in the repo (never part of a hand-off).
begin;
update public.kl_offers set enabled = false where speciality_id = 76 and year = '3AS';
delete from public.kl_module_links where speciality_id = 76 and module_id in (3005, 3012, 3013);
commit;
