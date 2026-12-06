#!/usr/bin/env bash
# LOCAL TEST of 125/126 on top of the run chain 115 -> 124, on a THROW-AWAY Postgres (never Supabase).
# Claude's own cluster: initdb -A trust, any free port. Usage (Git Bash, from backend/sql):
#   bash local_test/run_125.sh <port> [psql path]
# Creates database t125, prints one line per step, keeps the database for crosscheck_sql.py:
#   python tools/autopilot/crosscheck_sql.py --db t125 --port <port> --psql <psql>
set -u
PORT=${1:?port}
P=${2:-"C:/Program Files/PostgreSQL/18/bin/psql.exe"}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1 | grep -v '^CONTEXT' | grep -v 'no transaction in progress'; }
db() { q -d t125 "$@"; }
last() { tail -n "${1:-1}"; }
q -d postgres -c 'drop database if exists t125' -c 'create database t125' | last
echo '== shim (live 115 push_batch + 113 autopilot_watch_state)'; db -v ON_ERROR_STOP=1 -f local_test/shim_push121.sql | last
echo '== 115';                db -v ON_ERROR_STOP=1 -1 -f 115_PUSH_QUIET_TIMES.sql | last 3
echo '== 119';                db -v ON_ERROR_STOP=1 -f 119_CHANNEL_PUSH_ON.sql | last 3
echo '== 121';                db -v ON_ERROR_STOP=1 -f 121_RAMADAN_QUIET.sql | last 3
echo '== 123 (live now)';     db -v ON_ERROR_STOP=1 -f 123_RAMADAN_CHANNEL_WINDOW.sql | last 3
echo '== 124';                db -f 124_TEST_RAMADAN_CHANNEL_WINDOW.sql | last
echo '== 126 before 125 (must FAIL)'; db -f 126_TEST_PUSH_SPACING.sql | last
echo '== 125 first';          db -v ON_ERROR_STOP=1 -f 125_PUSH_SPACING.sql | last 3
echo '== 125 again';          db -v ON_ERROR_STOP=1 -f 125_PUSH_SPACING.sql | last 3
echo '== 126';                db -f 126_TEST_PUSH_SPACING.sql | last
echo '== 126 again';          db -f 126_TEST_PUSH_SPACING.sql | last
echo '== 116 (after 125)';    db -f 116_TEST_PUSH_QUIET_TIMES.sql | last
echo '== 120 (after 125)';    db -f 120_TEST_CHANNEL_PUSH_ON.sql | last
echo '== 122 (after 125)';    db -f 122_TEST_RAMADAN_QUIET.sql | last
echo '== 124 (after 125)';    db -f 124_TEST_RAMADAN_CHANNEL_WINDOW.sql | last
echo '== 125 rollback x2';    db -v ON_ERROR_STOP=1 -f 125_ROLLBACK_PUSH_SPACING.sql | last 3
                              db -v ON_ERROR_STOP=1 -f 125_ROLLBACK_PUSH_SPACING.sql | last 3
echo '== 124 (after rollback: passes again, = 123)'; db -f 124_TEST_RAMADAN_CHANNEL_WINDOW.sql | last
echo '== 126 (after rollback: must FAIL)';           db -f 126_TEST_PUSH_SPACING.sql | last
echo '== 125 after rollback'; db -v ON_ERROR_STOP=1 -f 125_PUSH_SPACING.sql | last 3
echo '== 126 again';          db -f 126_TEST_PUSH_SPACING.sql | last
echo '== guard: a different _push_nudge_minute stops 125'
db -c "create or replace function public._push_nudge_minute(p_day date, p_time text, p_default text) returns int language sql as \$\$ select 1 \$\$"
db -v ON_ERROR_STOP=1 -f 125_PUSH_SPACING.sql | grep -o '125 STOPPED[^.]*'
echo '== put 125 back for crosscheck'
db -v ON_ERROR_STOP=1 -f 125_ROLLBACK_PUSH_SPACING.sql > /dev/null
db -v ON_ERROR_STOP=1 -f 125_PUSH_SPACING.sql | last 3
