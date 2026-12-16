#!/usr/bin/env bash
# LOCAL TEST of 147/148 (TM English) on a THROW-AWAY Postgres (never Supabase). Usage (Git Bash, from backend/sql):
#   bash local_test/run_tm_english.sh <port> [psql path]
set -u
PORT=${1:?port}; P=${2:-"C:/Program Files/PostgreSQL/18/bin/psql.exe"}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1 | grep -v '^CONTEXT' | grep -v '^PL/pgSQL function'; }
db() { q -d tte "$@"; }
q -d postgres -c 'drop database if exists tte' -c 'create database tte' > /dev/null
db -v ON_ERROR_STOP=1 -f local_test/shim_content_v2.sql > /dev/null || { echo 'SHIM FAILED'; exit 1; }
# the production rows the shim lacks: English 3007 (owner SE 74), chemistry 3013 (owner M 75, linked to TM)
db -v ON_ERROR_STOP=1 -c "insert into public.study_modules (id, domain_id, speciality_id, academic_year, name)
  select 3007, domain_id, 74, academic_year, 'ENG' from public.study_modules where id = 3014 on conflict do nothing;
  insert into public.study_modules (id, domain_id, speciality_id, academic_year, name)
  select 3013, domain_id, 75, academic_year, 'CHEM' from public.study_modules where id = 3014 on conflict do nothing;
  insert into public.kl_module_links values (3013, 76) on conflict do nothing;" > /dev/null
echo '-- 148 before 147 (must FAIL)'; db -f 148_TEST_TM_ENGLISH.sql | grep -o 'ERROR: .*' | head -1
echo '-- 147';        db -v ON_ERROR_STOP=1 -f 147_TM_ENGLISH.sql | tail -3 | head -1
echo '-- 147 again';  db -v ON_ERROR_STOP=1 -f 147_TM_ENGLISH.sql | tail -3 | head -1
echo '-- 148';        db -f 148_TEST_TM_ENGLISH.sql | grep -o 'TM ENGLISH TEST[^"]*' | head -1
echo '-- rollback';   db -v ON_ERROR_STOP=1 -f 147_ROLLBACK_TM_ENGLISH.sql | tail -3 | head -1
echo '-- 148 after rollback (must FAIL)'; db -f 148_TEST_TM_ENGLISH.sql | grep -o 'ERROR: .*' | head -1
echo '-- 147 after rollback'; db -v ON_ERROR_STOP=1 -f 147_TM_ENGLISH.sql | tail -3 | head -1
echo '-- 148';        db -f 148_TEST_TM_ENGLISH.sql | grep -o 'TM ENGLISH TEST[^"]*' | head -1
echo '-- MTM not 76 -> 147 STOPS'
db -c "begin; update public.kl_bac_streams set speciality_id = 99 where code = 'MTM';" -f 147_TM_ENGLISH.sql | grep -o '147 STOPPED[^.]*' | head -1
