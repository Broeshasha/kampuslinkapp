#!/usr/bin/env bash
# LOCAL TEST of 119/120 + 121/122 (+ 115/116 before them) on a THROW-AWAY Postgres (never Supabase).
# Claude's own cluster: initdb -A trust, any free port. Usage (Git Bash, from backend/sql):
#   bash local_test/run_121.sh <port> [psql path]
# Creates database t121, runs everything, prints one line per step, keeps the database for crosscheck_sql.py:
#   python tools/autopilot/crosscheck_sql.py --db t121 --port <port> --psql <psql>
set -u
PORT=${1:?port}
P=${2:-"C:/Program Files/PostgreSQL/18/bin/psql.exe"}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1 | grep -v '^CONTEXT' | grep -v 'no transaction in progress'; }
db() { q -d t121 "$@"; }
last() { tail -n "${1:-1}"; }
q -d postgres -c 'drop database if exists t121' -c 'create database t121' | last
echo '== shim (live 115 push_batch + 113 autopilot_watch_state)'; db -v ON_ERROR_STOP=1 -f local_test/shim_push121.sql | last
echo '== 115';                db -v ON_ERROR_STOP=1 -1 -f 115_PUSH_QUIET_TIMES.sql | last 2
echo '== 116';                db -f 116_TEST_PUSH_QUIET_TIMES.sql | last
echo '== 119 (before 121)';   db -v ON_ERROR_STOP=1 -f 119_CHANNEL_PUSH_ON.sql | last 2
echo '== 120 (before 121)';   db -f 120_TEST_CHANNEL_PUSH_ON.sql | last
echo '== 121 first';          db -v ON_ERROR_STOP=1 -f 121_RAMADAN_QUIET.sql | last 2
echo '== 121 again';          db -v ON_ERROR_STOP=1 -f 121_RAMADAN_QUIET.sql | last 2
echo '== 122';                db -f 122_TEST_RAMADAN_QUIET.sql | last
echo '== 119 again';          db -v ON_ERROR_STOP=1 -f 119_CHANNEL_PUSH_ON.sql | last 2
echo '== 120 (after 121)';    db -f 120_TEST_CHANNEL_PUSH_ON.sql | last
echo '== 116 (after 121)';    db -f 116_TEST_PUSH_QUIET_TIMES.sql | last
echo '== 121 rollback x2';    db -v ON_ERROR_STOP=1 -f 121_ROLLBACK_RAMADAN_QUIET.sql | last 2
                              db -v ON_ERROR_STOP=1 -f 121_ROLLBACK_RAMADAN_QUIET.sql | last 2
echo '== 116 (after rollback)';             db -f 116_TEST_PUSH_QUIET_TIMES.sql | last
echo '== 122 (after rollback: must FAIL)';  db -f 122_TEST_RAMADAN_QUIET.sql | last
echo '== 121 after rollback + ramadan on again'
db -v ON_ERROR_STOP=1 -f 121_RAMADAN_QUIET.sql | last 2
db -c "update public.app_config set value = value || '{\"enabled\": true}'::jsonb where key = 'ramadan'"
echo '== 122 again';          db -f 122_TEST_RAMADAN_QUIET.sql | last
echo '== 119 rollback';       db -f 119_ROLLBACK_CHANNEL_PUSH_ON.sql | last 2
echo '== 120 after 119 rollback (must FAIL T1)'; db -f 120_TEST_CHANNEL_PUSH_ON.sql | last
echo '== 119 again';          db -v ON_ERROR_STOP=1 -f 119_CHANNEL_PUSH_ON.sql | last 2
echo '== guard: a different push_batch stops 121 and 119'
db -c "create or replace function public.push_batch(p_limit integer default 300) returns jsonb language sql as \$\$ select '[]'::jsonb \$\$"
db -v ON_ERROR_STOP=1 -f 121_RAMADAN_QUIET.sql | grep -o '121 STOPPED[^.]*'
db -v ON_ERROR_STOP=1 -f 119_CHANNEL_PUSH_ON.sql | grep -o '119 STOPPED[^.]*'
