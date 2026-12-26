-- 238_ROLLBACK_BACKUP_READER.sql : ONLY if the advisor asks. Safe to run twice. Deletes nothing.
-- The backup user can no longer log in and can no longer read anything. (The backup job then fails and tells the founder.)
begin;
do $r$ begin
  if exists (select 1 from pg_roles where rolname = 'kl_backup') then
    alter role kl_backup with nologin password null;
    revoke pg_read_all_data from kl_backup;
  end if;
end $r$;
commit;
select coalesce((select not rolcanlogin from pg_roles where rolname = 'kl_backup'), true) as closed;
