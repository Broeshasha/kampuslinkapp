#!/usr/bin/env bash
# LOCAL TEST of 131/132 on a THROW-AWAY Postgres (never Supabase). Usage (Git Bash, from backend/sql):
#   bash local_test/run_131.sh <port> [psql path]
set -u
PORT=${1:?port}
P=${2:-"C:/Program Files/PostgreSQL/18/bin/psql.exe"}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1 | grep -v '^CONTEXT' | grep -v 'no transaction in progress'; }
db() { q -d t131 "$@"; }
last() { tail -n "${1:-1}"; }
q -d postgres -c 'drop database if exists t131' -c 'create database t131' | last
echo '== shim';                 db -v ON_ERROR_STOP=1 -f local_test/shim_auth_min.sql | last
echo '== 132 before 131 (must FAIL)'; db -f 132_TEST_CHANNEL_READS.sql | grep -o 'ERROR: .*' | head -1
echo '== 131';                  db -v ON_ERROR_STOP=1 -f 131_CHANNEL_READS.sql | last 3
echo '== 131 again';            db -v ON_ERROR_STOP=1 -f 131_CHANNEL_READS.sql | last 3
echo '== 132';                  db -f 132_TEST_CHANNEL_READS.sql | last
echo '== 132 again';            db -f 132_TEST_CHANNEL_READS.sql | last
echo '== rows left by the test (must be 0)'; db -tAc "select count(*) from public.kl_channel_reads" | last
echo '== rollback x2';          db -v ON_ERROR_STOP=1 -f 131_ROLLBACK_CHANNEL_READS.sql | last 3
                                db -v ON_ERROR_STOP=1 -f 131_ROLLBACK_CHANNEL_READS.sql | last 3
echo '== 132 after rollback (must FAIL)'; db -f 132_TEST_CHANNEL_READS.sql | grep -o 'ERROR: .*' | head -1
echo '== 131 after rollback';   db -v ON_ERROR_STOP=1 -f 131_CHANNEL_READS.sql | last 3
echo '== 132';                  db -f 132_TEST_CHANNEL_READS.sql | last
