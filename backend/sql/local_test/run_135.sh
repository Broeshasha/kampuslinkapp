#!/usr/bin/env bash
# LOCAL TEST of 135/136 on a THROW-AWAY Postgres (never Supabase). bash local_test/run_135.sh <port> [psql]
set -u
PORT=${1:?port}
P=${2:-"C:/Program Files/PostgreSQL/18/bin/psql.exe"}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1; }
db() { q -d t135 "$@"; }
q -d postgres -c 'drop database if exists t135' -c 'create database t135' | tail -1
db -c "create table public.app_config (key text primary key, value jsonb not null, updated_at timestamptz not null default now())" \
   -c "insert into public.app_config values ('p2_challenge', 'true')" | tail -1
echo '== 136 before 135 (must FAIL)'; db -tAf 136_TEST_CHALLENGE_40_ON.sql
echo '== 135 x2'; db -tA -v ON_ERROR_STOP=1 -f 135_CHALLENGE_40_ON.sql | tail -1; db -tA -v ON_ERROR_STOP=1 -f 135_CHALLENGE_40_ON.sql | tail -1
echo '== 136'; db -tAf 136_TEST_CHALLENGE_40_ON.sql
echo '== rollback x2'; db -tA -f 135_ROLLBACK_CHALLENGE_40_ON.sql | tail -1; db -tA -f 135_ROLLBACK_CHALLENGE_40_ON.sql | tail -1
echo '== 136 after rollback (must FAIL)'; db -tAf 136_TEST_CHALLENGE_40_ON.sql
