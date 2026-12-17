#!/usr/bin/env bash
# LOCAL TEST of Brain V1 stage 1 SQL (160-163) on a THROW-AWAY Postgres (never Supabase).
# Usage (Git Bash, from backend/sql): bash local_test/run_brain_v1.sh <port> [psql path]
# Builds database tb1 = shim_content_v2 + 139 + 141 + 143 + 145 (production chain), then per file:
# TEST before RUN (must FAIL), RUN, RUN again, TEST x2, ROLLBACK x2, TEST (must FAIL), RUN, TEST.
# After every step: the md5 of the old functions (sync_progress etc.) and the 1.4.0 fingerprint must not change.
set -u
PORT=${1:?port}
P=${2:-"C:/Program Files/PostgreSQL/18/bin/psql.exe"}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1 | grep -v '^CONTEXT' | grep -v '^PL/pgSQL function' | grep -v '^SQL statement'; }
db() { q -d tb1 "$@"; }
last() { tail -n "${1:-1}"; }
passed() { grep -o '[A-Z0-9 ]*TEST[^"]*PASSED[^"]*' | head -1; }
failed() { grep -o 'ERROR: .*' | head -1 | cut -c1-160; }
fp() { db -At -f local_test/content_v2_fingerprint.sql | grep -v '^[tf]$'; }
md5s() { db -At -c "select p.proname || ' ' || md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace
  and p.proname in ('submit_answer','review_card','complete_lesson','save_reading_position','sync_progress','my_module_ids','user_in_module','get_my_content_v2') order by 1"; }
same() {
  if [ "$(md5s)" = "$M0" ]; then echo "  old functions after $1: IDENTICAL"; else echo "  old functions after $1: CHANGED (FAIL)"; fi
  if [ "$(fp)" = "$FP0" ]; then echo "  1.4.0 fingerprint after $1: IDENTICAL"; else echo "  1.4.0 fingerprint after $1: CHANGED (FAIL)"; diff <(echo "$FP0") <(fp) | head -4; fi
}

q -d postgres -c 'drop database if exists tb1' -c 'create database tb1' | last
db -v ON_ERROR_STOP=1 -f local_test/shim_content_v2.sql > /dev/null || { echo 'SHIM FAILED'; exit 1; }
for f in 139_CONTENT_V2_SCHEMA 141_CONTENT_V2_FUNCTIONS 143_CONTENT_V2_MODULES 145_CONTENT_V2_LANG_GE; do
  db -v ON_ERROR_STOP=1 -f $f.sql > /dev/null || { echo "CHAIN FAILED at $f"; exit 1; }
done
echo '== chain built; sync_progress md5:'; md5s | grep sync_progress
M0=$(md5s); FP0=$(fp)

for n in 160:162:SCHEMA 161:163:FUNCTIONS; do
  R=${n%%:*}; rest=${n#*:}; T=${rest%%:*}; NAME=${rest#*:}
  RUN=${R}_BRAIN_V1_${NAME}.sql; RB=${R}_ROLLBACK_BRAIN_V1_${NAME}.sql; TEST=${T}_TEST_BRAIN_V1_${NAME}.sql
  echo "== $R"
  echo "-- $T before $R (must FAIL)"; db -f $TEST | failed
  echo "-- $R";        db -v ON_ERROR_STOP=1 -f $RUN | last 3 | head -1
  echo "-- $R again";  db -v ON_ERROR_STOP=1 -f $RUN | last 3 | head -1
  echo "-- $T";        db -f $TEST | passed
  echo "-- $T again";  db -f $TEST | passed
  same "$R"
  echo '-- rollback x2'; db -v ON_ERROR_STOP=1 -f $RB | last 3 | head -1
                         db -v ON_ERROR_STOP=1 -f $RB | last 3 | head -1
  echo "-- $T after rollback (must FAIL)"; db -f $TEST | failed
  same "$R rollback"
  echo "-- $R after rollback"; db -v ON_ERROR_STOP=1 -f $RUN | last 3 | head -1
  echo "-- $T";        db -f $TEST | passed
done
echo '-- 162 again at the end'; db -f 162_TEST_BRAIN_V1_SCHEMA.sql | passed
echo '== switch still off at the end:'; db -At -c "select value from brain_settings where key = 'mode'"
echo '== tables empty at the end (tests rolled back):'; db -At -c "select (select count(*) from brain_skill_state) + (select count(*) from brain_card_memory)"
