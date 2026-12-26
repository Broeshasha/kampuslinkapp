-- 239_TEST_BACKUP_READER.sql - run AFTER 238. Changes nothing: it ends with an error on purpose (all rolled back).
-- Expected last line: "BACKUP READER TEST: ALL 4 PASSED (rolled back on purpose)"
do $t$
declare v_ok int := 0; r pg_roles; n int;
begin
  select * into r from pg_roles where rolname = 'kl_backup';
  -- T1: the user exists, can log in, and is a small user
  if r.rolname is null or not r.rolcanlogin or r.rolsuper or r.rolcreaterole or r.rolcreatedb or r.rolreplication then raise exception 'BACKUP READER TEST T1 FAILED'; end if;
  v_ok := v_ok + 1;
  -- T2: it reads every table of public and auth
  select count(*) into n from pg_class c join pg_namespace s on s.oid = c.relnamespace where c.relkind = 'r' and s.nspname in ('public', 'auth')
     and not (has_schema_privilege('kl_backup', s.oid, 'usage') and has_table_privilege('kl_backup', c.oid, 'select'));
  if n > 0 or not r.rolbypassrls then raise exception 'BACKUP READER TEST T2 FAILED: % tables cannot be read', n; end if;
  v_ok := v_ok + 1;
  -- T3: it can write to none of them
  select count(*) into n from pg_class c join pg_namespace s on s.oid = c.relnamespace where c.relkind = 'r' and s.nspname in ('public', 'auth', 'storage')
     and has_table_privilege('kl_backup', c.oid, 'insert, update, delete, truncate');
  if n > 0 then raise exception 'BACKUP READER TEST T3 FAILED: % tables can be written', n; end if;
  v_ok := v_ok + 1;
  -- T4: its transactions are read only from the start
  if not coalesce('default_transaction_read_only=on' = any(r.rolconfig), false) then raise exception 'BACKUP READER TEST T4 FAILED'; end if;
  v_ok := v_ok + 1;
  raise exception 'BACKUP READER TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
