#!/usr/bin/env bash
# LOCAL TEST of 137 (read-only check) on a THROW-AWAY Postgres (never Supabase). bash local_test/run_137.sh <port> [psql]
# Case A: none of the extensions -> 'not installed', found 0. Case B: fake cron.job / vault.secrets / a function with
# FAKE key-looking text -> found, kind shown, the fake value never printed.
set -u
PORT=${1:?port}
P=${2:-"C:/Program Files/PostgreSQL/18/bin/psql.exe"}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1; }
db() { q -d t137 "$@"; }
q -d postgres -c 'drop database if exists t137' -c 'create database t137' | tail -1
echo '== A: plain database'; db -At -v ON_ERROR_STOP=1 -f 137_CHECK_KEYS_IN_DB.sql
db -c "create schema cron; create table cron.job (jobname text, command text);
  insert into cron.job values ('push', \$\$select net.http_post('https://x', headers := '{\"apikey\":\"eyJFAKEFAKEFAKEFAKE.x\"}')\$\$), ('vacuum', 'vacuum');
  create schema vault; create table vault.secrets (name text, secret text); insert into vault.secrets values ('svc', 'FAKE');
  create function public.call_out() returns void language sql as \$\$ select 'sb_secret_FAKEFAKE' \$\$;" | tail -1
echo '== B: fake cron / vault / function'; db -At -v ON_ERROR_STOP=1 -f 137_CHECK_KEYS_IN_DB.sql
echo '== fake values printed? (must be 0)'; db -At -f 137_CHECK_KEYS_IN_DB.sql | grep -cE 'FAKEFAKE|eyJFAKE'
