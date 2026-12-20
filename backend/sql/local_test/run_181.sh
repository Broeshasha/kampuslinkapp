#!/usr/bin/env bash
# LOCAL TEST of SQL 181/182 (autopilot_alert_release) + 113/114 + the read-only 180 health check, on a THROW-AWAY
# Postgres (never Supabase).
# Usage (Git Bash, from backend/sql): bash local_test/run_181.sh <port> [psql path]
# Database ta181 = a small shim (roles, app_config, algiers_today, the 4 tables 113 reads: kl_push_log,
# kl_channel_push_log, kl_daily5_results, study_daily) + the REAL 113. Then: 114, 180, TEST 182 before RUN (must FAIL),
# RUN 181 x2, TEST 182 x2, ROLLBACK x2, TEST (must FAIL), RUN, TEST, 114 again, 180 again.
set -u
PORT=${1:?port}
P=${2:-"C:/Program Files/PostgreSQL/18/bin/psql.exe"}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" </dev/null 2>&1 | grep -v '^CONTEXT' | grep -v '^PL/pgSQL function' | grep -v '^SQL statement'; }
db() { q -d ta181 "$@"; }
shim() { "$P" -p "$PORT" -U postgres -h localhost -X -q -d ta181 -v ON_ERROR_STOP=1 2>&1; }  # reads the heredoc below
passed() { grep -o '[A-Z0-9 ]*TEST[^"]*PASSED[^"]*' | head -1; }
failed() { grep -o 'ERROR: .*' | head -1 | cut -c1-160; }

q -d postgres -c 'drop database if exists ta181' -c 'create database ta181' | tail -1
shim > /dev/null <<'SQL'
do $r$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin; end if;
end $r$;
create table public.app_config (key text primary key, value jsonb not null, updated_at timestamptz not null default now());
create function public.algiers_today() returns date language sql stable as $f$ select (now() at time zone 'Africa/Algiers')::date $f$;
create table public.kl_push_log (user_id uuid, day date, kind text, sent_at timestamptz default now());
create table public.kl_channel_push_log (day date);
create table public.kl_daily5_results (user_id uuid, day date);
create table public.study_daily (user_id uuid, day date, active_seconds int default 0);
SQL
echo "== shim: $(db -At -c "select count(*) from pg_tables where schemaname = 'public'") tables"
echo "-- 113 (expected: alerts_table | functions = 4 | caps | ready)"; db -v ON_ERROR_STOP=1 -f 113_AUTOPILOT.sql | tail -3 | head -1
echo "-- 113 again";  db -v ON_ERROR_STOP=1 -f 113_AUTOPILOT.sql | tail -3 | head -1
echo "-- 114";        db -f 114_TEST_AUTOPILOT.sql | passed
echo "-- 180 (read only) before 181"; db -f 180_CHECK_AUTOPILOT_HEALTH.sql
echo "-- 182 before 181 (must FAIL)"; db -f 182_TEST_AUTOPILOT_ALERT_RELEASE.sql | failed
echo "-- 181 (expected: release_fn | students_blocked | ready = t | t | t)"; db -v ON_ERROR_STOP=1 -f 181_AUTOPILOT_ALERT_RELEASE.sql | tail -3 | head -1
echo "-- 181 again";  db -v ON_ERROR_STOP=1 -f 181_AUTOPILOT_ALERT_RELEASE.sql | tail -3 | head -1
echo "-- 182";        db -f 182_TEST_AUTOPILOT_ALERT_RELEASE.sql | passed
echo "-- 182 again";  db -f 182_TEST_AUTOPILOT_ALERT_RELEASE.sql | passed
echo "== alert rows left (tests rolled back): $(db -At -c 'select count(*) from public.kl_autopilot_alerts')"
echo '-- 181 rollback x2 (expected: f)'; db -v ON_ERROR_STOP=1 -f 181_ROLLBACK_AUTOPILOT_ALERT_RELEASE.sql | tail -3 | head -1
                                         db -v ON_ERROR_STOP=1 -f 181_ROLLBACK_AUTOPILOT_ALERT_RELEASE.sql | tail -3 | head -1
echo "-- 182 after rollback (must FAIL)"; db -f 182_TEST_AUTOPILOT_ALERT_RELEASE.sql | failed
echo "-- 113 functions still there after the rollback: $(db -At -c "select count(*) from pg_proc where proname like 'autopilot_%'")"
echo "-- 181 after rollback"; db -v ON_ERROR_STOP=1 -f 181_AUTOPILOT_ALERT_RELEASE.sql | tail -3 | head -1
echo "-- 182";        db -f 182_TEST_AUTOPILOT_ALERT_RELEASE.sql | passed
echo "-- 114 again (113 unchanged by 181)"; db -f 114_TEST_AUTOPILOT.sql | passed
echo "-- 180 (read only) at the end"; db -f 180_CHECK_AUTOPILOT_HEALTH.sql
echo "== alert rows left at the end: $(db -At -c 'select count(*) from public.kl_autopilot_alerts')"
