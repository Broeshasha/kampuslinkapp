-- 91_ROLLBACK_BAC_M_OPEN.sql - ONLY if the engineer asks. Never part of a normal hand-off.
-- Closes Bac M again for NEW sign-ups (students already in M keep their profile and modules).
-- Nothing deleted: the offer is disabled, the "m" key is removed from the bac_subjects value.
begin;
update public.kl_offers o set enabled = false
  from public.kl_bac_streams b
 where b.code = 'M' and o.speciality_id = b.speciality_id and o.year = '3AS';
update public.app_config set value = value - 'm' where key = 'bac_subjects';
commit;
select (select public._is_offered(b.speciality_id, '3AS') from public.kl_bac_streams b where b.code = 'M') as m_offered;
