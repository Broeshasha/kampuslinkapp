#!/usr/bin/env bash
# LOCAL TEST of SQL 175 (brain_nightly_notif) on a THROW-AWAY Postgres (never Supabase).
# Usage (Git Bash, from backend/sql): bash local_test/run_175.sh <port> [psql path]
# Database tb175 = a small shim (roles, profiles, app_config, a brain_nightly_config stub = "171 ran") + the REAL
# kl_notif_sends (151) and kl_notif_daily_stats (153) table definitions. Then: TEST before RUN (must FAIL), RUN x2,
# TEST x2, ROLLBACK x2, TEST (must FAIL), RUN, TEST; app_config md5 checked by the test itself.
set -u
PORT=${1:?port}
P=${2:-"C:/Program Files/PostgreSQL/18/bin/psql.exe"}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1 | grep -v '^CONTEXT' | grep -v '^PL/pgSQL function' | grep -v '^SQL statement'; }
db() { q -d tb175 "$@"; }
passed() { grep -o '[A-Z0-9 ]*TEST[^"]*PASSED[^"]*' | head -1; }
failed() { grep -o 'ERROR: .*' | head -1 | cut -c1-160; }

q -d postgres -c 'drop database if exists tb175' -c 'create database tb175' | tail -1
db -v ON_ERROR_STOP=1 > /dev/null <<'SQL'
do $r$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin; end if;
end $r$;
create table public.profiles (id uuid primary key, is_admin boolean not null default false);
insert into public.profiles (id) values ('00000000-0000-4000-8000-000000000001'), ('00000000-0000-4000-8000-000000000002');
create table public.app_config (key text primary key, value jsonb);
insert into public.app_config values ('x', '1');
create function public.brain_nightly_config() returns jsonb language sql as $f$ select '{"ok": true}'::jsonb $f$;
SQL
sed -n '/^create table if not exists public.kl_notif_sends (/,/^);/p' 151_NOTIF_V2_SCHEMA_APP.sql | db -v ON_ERROR_STOP=1 > /dev/null
sed -n '/^create unique index if not exists kl_notif_sends_one/p' 151_NOTIF_V2_SCHEMA_APP.sql | db -v ON_ERROR_STOP=1 > /dev/null
sed -n '/^create table if not exists public.kl_notif_daily_stats (/,/^);/p' 153_NOTIF_V2_ENGINE.sql | db -v ON_ERROR_STOP=1 > /dev/null
echo "== shim: $(db -At -c "select count(*) from pg_tables where tablename in ('kl_notif_sends','kl_notif_daily_stats')") notif tables"
echo "-- 176 before 175 (must FAIL)"; db -f 176_TEST_BRAIN_NOTIF_STATS.sql | failed
echo "-- 175";        db -v ON_ERROR_STOP=1 -f 175_BRAIN_NOTIF_STATS.sql | tail -3 | head -1
echo "-- 175 again";  db -v ON_ERROR_STOP=1 -f 175_BRAIN_NOTIF_STATS.sql | tail -3 | head -1
echo "-- 176";        db -f 176_TEST_BRAIN_NOTIF_STATS.sql | passed
echo "-- 176 again";  db -f 176_TEST_BRAIN_NOTIF_STATS.sql | passed
echo '-- 175 rollback x2'; db -v ON_ERROR_STOP=1 -f 175_ROLLBACK_BRAIN_NOTIF_STATS.sql | tail -3 | head -1
                           db -v ON_ERROR_STOP=1 -f 175_ROLLBACK_BRAIN_NOTIF_STATS.sql | tail -3 | head -1
echo "-- 176 after rollback (must FAIL)"; db -f 176_TEST_BRAIN_NOTIF_STATS.sql | failed
echo "-- 175 after rollback"; db -v ON_ERROR_STOP=1 -f 175_BRAIN_NOTIF_STATS.sql | tail -3 | head -1
echo "-- 176";        db -f 176_TEST_BRAIN_NOTIF_STATS.sql | passed
echo "== send log empty at the end (test rolled back): $(db -At -c 'select count(*) from public.kl_notif_sends')"
