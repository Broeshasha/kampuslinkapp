-- 238_BACKUP_READER.sql  (founder order 26 Dec 2026: nightly private backup)
--
-- What it does: makes one database user, kl_backup, for the nightly backup job. Nothing else changes (no table, no function, no row).
--   * It can only READ: every transaction of this user is read only, and it has no right to write, delete or create anything.
--   * It has NO password yet, so nobody can log in with it. tools/backup/setup_secrets.py makes the password on the founder's PC,
--     puts it in GitHub, and gives the founder one line for the SQL editor (that line holds a scrambled form, never the password).
--   * It reads all tables, also those with student rules (RLS): a backup that silently misses rows is worse than none.
-- STOPS (changes nothing) if Supabase does not allow it. Safe to run twice (a password that is already set stays).
-- Test: 239_TEST_BACKUP_READER.sql. Rollback: 238_ROLLBACK_BACKUP_READER.sql.
-- Expected result: reads_all = true | can_write = false | read_only = true | ready = true
begin;
set local lock_timeout = '5s';
do $chk$ begin
  if not (select rolsuper or (rolcreaterole and rolbypassrls) from pg_roles where rolname = current_user)
     or not (select rolsuper or pg_has_role(current_user, 'pg_read_all_data', 'MEMBER WITH ADMIN OPTION') from pg_roles where rolname = current_user) then
    raise exception '238 STOPPED: this user may not make a read-only user. Nothing changed. Send this line to Claude.'; end if;
end $chk$;
do $r$ begin
  if not exists (select 1 from pg_roles where rolname = 'kl_backup') then
    create role kl_backup login nocreatedb nocreaterole bypassrls connection limit 3; end if;
end $r$;
alter role kl_backup with login inherit nocreatedb nocreaterole bypassrls connection limit 3;
grant pg_read_all_data to kl_backup;
alter role kl_backup set default_transaction_read_only = on;
alter role kl_backup set idle_in_transaction_session_timeout = '20min';
commit;

select x.*, (x.reads_all and not x.can_write and x.read_only) as ready from (select
  pg_has_role('kl_backup', 'pg_read_all_data', 'USAGE') and (select rolbypassrls from pg_roles where rolname = 'kl_backup')
    and has_table_privilege('kl_backup', 'auth.users', 'select') and has_table_privilege('kl_backup', 'public.profiles', 'select') as reads_all,
  exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace where c.relkind = 'r' and n.nspname in ('public', 'auth', 'storage')
           and has_table_privilege('kl_backup', c.oid, 'insert, update, delete, truncate')) as can_write,
  coalesce('default_transaction_read_only=on' = any(r.rolconfig), false) as read_only
  from pg_roles r where r.rolname = 'kl_backup') x;
