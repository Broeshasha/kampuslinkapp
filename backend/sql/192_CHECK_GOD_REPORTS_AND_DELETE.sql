-- 192_CHECK_GOD_REPORTS_AND_DELETE.sql - READ ONLY (changes nothing; safe any time, before or after 184).
-- For the advisor (God mode v2): which report kinds and reasons really exist, and is the live delete_my_account
-- the text we tested (03_V1_FUNCTIONS.sql) so that deleting an account also deletes its kl_app_seen rows.
-- Totals only. A reason that is NOT one of the app's fixed values is never printed: it is counted as "(not in list)".
-- Result: one table with columns what | value | n.
with
cr as (select * from public.content_reports),
rp as (select * from public.reports)
select 'content_reports kind' as what, target_type as value, count(*) as n from cr group by 2
union all
select 'content_reports reason', case when reason in ('wrong_answer', 'typo', 'unclear', 'translation', 'other')
                                      then reason else '(not in list)' end, count(*) from cr group by 2
union all
select 'content_reports with a typed note', null, count(*) from cr where coalesce(note, '') <> ''
union all
select 'reports (people/chat) kind', target_type, count(*) from rp group by 2
union all
select 'reports (people/chat) reason', case when reason in ('spam', 'harassment', 'wrong_information', 'other')
                                            then reason else '(not in list)' end, count(*) from rp group by 2
union all
select 'content_reports reason: check rule in the table', pg_get_constraintdef(c.oid), 1
  from pg_constraint c where c.conrelid = 'public.content_reports'::regclass and c.contype = 'c'
union all
select 'delete_my_account = the tested 03 text',
       (md5(replace(p.prosrc, chr(13), '')) = 'a71198d1a3bbb114f96c5cbd639405bf')::text, 1
  from pg_proc p where p.oid = to_regprocedure('public.delete_my_account()')
union all
select 'delete_my_account deletes the profile row', (p.prosrc ~ 'delete from public\.profiles where id = target_user')::text, 1
  from pg_proc p where p.oid = to_regprocedure('public.delete_my_account()')
union all
select 'kl_app_seen goes with the profile (only after 184)', (c.confdeltype = 'c')::text, 1
  from pg_constraint c where c.conrelid = to_regclass('public.kl_app_seen') and c.contype = 'f'
order by 1, 2;
