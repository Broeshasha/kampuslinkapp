#!/usr/bin/env bash
# LOCAL TEST of 133/134 on a THROW-AWAY Postgres (never Supabase). bash local_test/run_133.sh <port> [psql]
set -u
PORT=${1:?port}
P=${2:-"C:/Program Files/PostgreSQL/18/bin/psql.exe"}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1 | grep -v '^CONTEXT' | grep -v 'no transaction in progress'; }
db() { q -d t133 "$@"; }
last() { tail -n "${1:-1}"; }
q -d postgres -c 'drop database if exists t133' -c 'create database t133' | last
echo '== shim'; db -v ON_ERROR_STOP=1 -f local_test/shim_auth_min.sql | last
db -v ON_ERROR_STOP=1 -c "do \$\$ begin if not exists (select 1 from pg_roles where rolname='service_role') then create role service_role nologin; end if; end \$\$;" \
  -c "create table if not exists auth.users (id uuid primary key, is_anonymous boolean not null default false, created_at timestamptz not null default now())" \
  -c "create table if not exists public.app_config (key text primary key, value jsonb not null, updated_at timestamptz not null default now())" \
  -c "insert into auth.users select gen_random_uuid(), true, now() - (g || ' hours')::interval from generate_series(2, 100) g" | last
echo '== 134 before 133 (must FAIL)'; db -f 134_TEST_SIGNUP_WATCH.sql | grep -o 'ERROR: .*' | head -1
echo '== 133';        db -v ON_ERROR_STOP=1 -f 133_SIGNUP_WATCH.sql | last 3
echo '== founder value kept by a second 133'
db -c "update public.app_config set value = '{\"max_hour\": 500, \"ratio\": 4, \"min_hour\": 20}' where key = 'signup_alert'" | last
db -v ON_ERROR_STOP=1 -f 133_SIGNUP_WATCH.sql | last 3
db -tAc "select value ->> 'max_hour' from public.app_config where key = 'signup_alert'"
echo '== 134';        db -f 134_TEST_SIGNUP_WATCH.sql | last
echo '== state';      db -tAc "select public.autopilot_signup_state()"
echo '== rollback x2'; db -v ON_ERROR_STOP=1 -f 133_ROLLBACK_SIGNUP_WATCH.sql | last 3; db -v ON_ERROR_STOP=1 -f 133_ROLLBACK_SIGNUP_WATCH.sql | last 3
echo '== 134 after rollback (must FAIL)'; db -f 134_TEST_SIGNUP_WATCH.sql | grep -o 'ERROR: .*' | head -1
echo '== 133 + 134 again'; db -v ON_ERROR_STOP=1 -f 133_SIGNUP_WATCH.sql | last 3; db -f 134_TEST_SIGNUP_WATCH.sql | last
