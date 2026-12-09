#!/usr/bin/env bash
# LOCAL TEST of 123/124 on top of the run chain 115 -> 122, on a THROW-AWAY Postgres (never Supabase).
# Claude's own cluster: initdb -A trust, any free port. Usage (Git Bash, from backend/sql):
#   bash local_test/run_123.sh <port> [psql path]
# Creates database t123, prints one line per step, keeps the database for crosscheck_sql.py:
#   python tools/autopilot/crosscheck_sql.py --db t123 --port <port> --psql <psql>
set -u
PORT=${1:?port}
P=${2:-"C:/Program Files/PostgreSQL/18/bin/psql.exe"}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1 | grep -v '^CONTEXT' | grep -v 'no transaction in progress'; }
db() { q -d t123 "$@"; }
last() { tail -n "${1:-1}"; }
q -d postgres -c 'drop database if exists t123' -c 'create database t123' | last
echo '== shim (live 115 push_batch + 113 autopilot_watch_state)'; db -v ON_ERROR_STOP=1 -f local_test/shim_push121.sql | last
echo '== 115';                db -v ON_ERROR_STOP=1 -1 -f 115_PUSH_QUIET_TIMES.sql | last 3
echo '== 116';                db -f 116_TEST_PUSH_QUIET_TIMES.sql | last
echo '== 119';                db -v ON_ERROR_STOP=1 -f 119_CHANNEL_PUSH_ON.sql | last 3
echo '== 120';                db -f 120_TEST_CHANNEL_PUSH_ON.sql | last
echo '== 121';                db -v ON_ERROR_STOP=1 -f 121_RAMADAN_QUIET.sql | last 3
echo '== 122';                db -f 122_TEST_RAMADAN_QUIET.sql | last
echo '== 123 first';          db -v ON_ERROR_STOP=1 -f 123_RAMADAN_CHANNEL_WINDOW.sql | last 3
echo '== 123 again';          db -v ON_ERROR_STOP=1 -f 123_RAMADAN_CHANNEL_WINDOW.sql | last 3
echo '== 124';                db -f 124_TEST_RAMADAN_CHANNEL_WINDOW.sql | last
echo '== 116 (after 123)';    db -f 116_TEST_PUSH_QUIET_TIMES.sql | last
echo '== 120 (after 123)';    db -f 120_TEST_CHANNEL_PUSH_ON.sql | last
echo '== 122 (after 123)';    db -f 122_TEST_RAMADAN_QUIET.sql | last
echo '== founder dates kept: a second 123 never overwrites them'
db -c "update public.app_config set value = value || '{\"from\": \"2027-02-09\", \"channel_window\": {\"from\": \"22:15\", \"to\": \"23:00\"}}'::jsonb where key = 'ramadan'"
db -v ON_ERROR_STOP=1 -f 123_RAMADAN_CHANNEL_WINDOW.sql > /dev/null
db -At -c "select value ->> 'from', value -> 'channel_window' from public.app_config where key = 'ramadan'"
db -c "update public.app_config set value = value || '{\"from\": \"2027-02-08\", \"channel_window\": {\"from\": \"22:00\", \"to\": \"23:15\"}}'::jsonb where key = 'ramadan'"
echo '== 123 rollback x2';    db -v ON_ERROR_STOP=1 -f 123_ROLLBACK_RAMADAN_CHANNEL_WINDOW.sql | last 3
                              db -v ON_ERROR_STOP=1 -f 123_ROLLBACK_RAMADAN_CHANNEL_WINDOW.sql | last 3
echo '== 122 (after rollback: passes again, = 121)';  db -f 122_TEST_RAMADAN_QUIET.sql | last
echo '== 124 (after rollback: must FAIL)';            db -f 124_TEST_RAMADAN_CHANNEL_WINDOW.sql | last
echo '== 123 after rollback';  db -v ON_ERROR_STOP=1 -f 123_RAMADAN_CHANNEL_WINDOW.sql | last 3
echo '== 124 again';           db -f 124_TEST_RAMADAN_CHANNEL_WINDOW.sql | last
echo '== guard: a different _push_batch_at stops 123'
db -c "create or replace function public._push_batch_at(p_limit integer, p_now timestamptz) returns jsonb language sql as \$\$ select '[]'::jsonb \$\$"
db -v ON_ERROR_STOP=1 -f 123_RAMADAN_CHANNEL_WINDOW.sql | grep -o '123 STOPPED[^.]*'
echo '== put 123 back for crosscheck'
db -v ON_ERROR_STOP=1 -f 123_ROLLBACK_RAMADAN_CHANNEL_WINDOW.sql > /dev/null
db -v ON_ERROR_STOP=1 -f 123_RAMADAN_CHANNEL_WINDOW.sql | last 3
