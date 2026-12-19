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
echo '== 164 (brain bac settings, advisor 17 Dec evening)'
AC() { db -At -c "select md5(string_agg(key || '=' || value::text, '|' order by key)) from app_config"; }
AC0=$(AC)
echo "-- 165 before 164 (must FAIL)"; db -f 165_TEST_BRAIN_BAC_SETTINGS.sql | failed
echo "-- 164";        db -v ON_ERROR_STOP=1 -f 164_BRAIN_BAC_SETTINGS.sql | last 3 | head -1
echo "-- 164 again";  db -v ON_ERROR_STOP=1 -f 164_BRAIN_BAC_SETTINGS.sql | last 3 | head -1
echo "-- 165";        db -f 165_TEST_BRAIN_BAC_SETTINGS.sql | passed
echo "-- 163 still";  db -f 163_TEST_BRAIN_V1_FUNCTIONS.sql | passed
same 164
echo '-- proof: brain coefficients + bac date set in brain_settings (as the advisor will send them later)'
db -q -c "insert into brain_settings (key, value) values ('bac_subjects', '{\"m\":[{\"key\":\"philo\",\"modules\":[3006],\"coef\":2}]}'), ('bac_date', '\"2027-06-14T08:30:00+01:00\"') on conflict (key) do update set value = excluded.value"
same "brain_settings rows"
if [ "$(AC)" = "$AC0" ]; then echo "  app_config: IDENTICAL"; else echo "  app_config: CHANGED (FAIL)"; fi
db -q -c "delete from brain_settings where key in ('bac_subjects', 'bac_date')"
echo '-- negative control: the SAME change made in app_config DOES change the 1.4.0 fingerprint (so the check works)'
OLD=$(db -At -c "select value::text from app_config where key = 'bac_date'")
db -q -c "insert into app_config (key, value) values ('bac_date', '\"2027-06-14T08:30:00+01:00\"') on conflict (key) do update set value = excluded.value"
if [ "$(fp)" = "$FP0" ]; then echo "  fingerprint after an app_config change: IDENTICAL (check is blind!)"; else echo "  fingerprint after an app_config change: CHANGED (expected: the check sees app_config)"; fi
if [ -z "$OLD" ]; then db -q -c "delete from app_config where key = 'bac_date'"; else db -q -c "update app_config set value = '$OLD'::jsonb where key = 'bac_date'"; fi
same "app_config restored"
echo '-- 164 rollback x2'; db -v ON_ERROR_STOP=1 -f 164_ROLLBACK_BRAIN_BAC_SETTINGS.sql | last 3 | head -1
                       db -v ON_ERROR_STOP=1 -f 164_ROLLBACK_BRAIN_BAC_SETTINGS.sql | last 3 | head -1
echo "-- 165 after rollback (must FAIL)"; db -f 165_TEST_BRAIN_BAC_SETTINGS.sql | failed
echo "-- 163 after 164 rollback"; db -f 163_TEST_BRAIN_V1_FUNCTIONS.sql | passed
echo "-- 164 after rollback"; db -v ON_ERROR_STOP=1 -f 164_BRAIN_BAC_SETTINGS.sql | last 3 | head -1
echo "-- 165";        db -f 165_TEST_BRAIN_BAC_SETTINGS.sql | passed
same "164 final"
echo '== 167 (official coefficients, advisor 18 Dec)'
# test fixture only (throw-away db): the shim has 6 modules; production has all 15 of the list
db -q -c "insert into study_modules (id, domain_id, speciality_id, academic_year, name) values (3001,12,74,'3AS','SVT'),(3002,12,74,'3AS','PHY'),(3003,12,74,'3AS','CHEM'),(3005,12,74,'3AS','HG'),(3007,12,74,'3AS','ENG'),(3011,12,75,'3AS','SVT'),(3013,12,75,'3AS','CHEM') on conflict (id) do nothing"
FP0=$(fp); M0=$(md5s); AC0=$(AC)   # new baseline after the fixture rows
echo "-- 168 before 167 (must FAIL)"; db -f 168_TEST_BRAIN_BAC_COEFFICIENTS.sql | failed
echo "-- 167";        db -v ON_ERROR_STOP=1 -f 167_BRAIN_BAC_COEFFICIENTS.sql | last 3 | head -1
echo "-- 167 again";  db -v ON_ERROR_STOP=1 -f 167_BRAIN_BAC_COEFFICIENTS.sql | last 3 | head -1
echo "-- 168";        db -f 168_TEST_BRAIN_BAC_COEFFICIENTS.sql | passed
echo "-- 165 still";  db -f 165_TEST_BRAIN_BAC_SETTINGS.sql | passed
same 167
if [ "$(AC)" = "$AC0" ]; then echo "  app_config after 167: IDENTICAL"; else echo "  app_config after 167: CHANGED (FAIL)"; fi
echo '-- 167 rollback x2'; db -v ON_ERROR_STOP=1 -f 167_ROLLBACK_BRAIN_BAC_COEFFICIENTS.sql | last 3 | head -1
                       db -v ON_ERROR_STOP=1 -f 167_ROLLBACK_BRAIN_BAC_COEFFICIENTS.sql | last 3 | head -1
echo "-- 168 after rollback (must FAIL)"; db -f 168_TEST_BRAIN_BAC_COEFFICIENTS.sql | failed
echo "-- 167 after rollback"; db -v ON_ERROR_STOP=1 -f 167_BRAIN_BAC_COEFFICIENTS.sql | last 3 | head -1
echo "-- 168";        db -f 168_TEST_BRAIN_BAC_COEFFICIENTS.sql | passed
same "167 final"
echo '== 169 (brain stage 3: hint table, worker config, home config, switches off; advisor 18 Dec)'
AC0=$(AC)
echo "-- 170 before 169 (must FAIL)"; db -f 170_TEST_BRAIN_STAGE3.sql | failed
echo "-- 169";        db -v ON_ERROR_STOP=1 -f 169_BRAIN_STAGE3.sql | last 3 | head -1
echo "-- 169 again";  db -v ON_ERROR_STOP=1 -f 169_BRAIN_STAGE3.sql | last 3 | head -1
echo "-- 170";        db -f 170_TEST_BRAIN_STAGE3.sql | passed
echo "-- 170 again";  db -f 170_TEST_BRAIN_STAGE3.sql | passed
echo "-- 165 still";  db -f 165_TEST_BRAIN_BAC_SETTINGS.sql | passed
echo "-- 168 still";  db -f 168_TEST_BRAIN_BAC_COEFFICIENTS.sql | passed
same 169
if [ "$(AC)" = "$AC0" ]; then echo "  app_config after 169: IDENTICAL"; else echo "  app_config after 169: CHANGED (FAIL)"; fi
echo '-- 169 rollback x2'; db -v ON_ERROR_STOP=1 -f 169_ROLLBACK_BRAIN_STAGE3.sql | last 3 | head -1
                       db -v ON_ERROR_STOP=1 -f 169_ROLLBACK_BRAIN_STAGE3.sql | last 3 | head -1
echo "-- 170 after rollback (must FAIL)"; db -f 170_TEST_BRAIN_STAGE3.sql | failed
same "169 rollback"
echo "-- 169 after rollback"; db -v ON_ERROR_STOP=1 -f 169_BRAIN_STAGE3.sql | last 3 | head -1
echo "-- 170";        db -f 170_TEST_BRAIN_STAGE3.sql | passed
same "169 final"
echo '== stage 3 switches at the end:'; db -At -c "select key || '=' || (value #>> '{}') from brain_settings where key in ('home_ranker', 'notif_planner') order by key"
echo '== hint rows at the end (tests rolled back):'; db -At -c "select count(*) from brain_notif_hints"
echo '== 171 (brain stage 4: params + nightly runs tables, job functions, models shadow; advisor 18 Dec)'
AC0=$(AC)
echo "-- 172 before 171 (must FAIL)"; db -f 172_TEST_BRAIN_STAGE4.sql | failed
echo "-- 171";        db -v ON_ERROR_STOP=1 -f 171_BRAIN_STAGE4.sql | last 3 | head -1
echo "-- 171 again";  db -v ON_ERROR_STOP=1 -f 171_BRAIN_STAGE4.sql | last 3 | head -1
echo "-- 172";        db -f 172_TEST_BRAIN_STAGE4.sql | passed
echo "-- 172 again";  db -f 172_TEST_BRAIN_STAGE4.sql | passed
echo "-- 170 still";  db -f 170_TEST_BRAIN_STAGE3.sql | passed
echo "-- 168 still";  db -f 168_TEST_BRAIN_BAC_COEFFICIENTS.sql | passed
echo "-- 165 still";  db -f 165_TEST_BRAIN_BAC_SETTINGS.sql | passed
same 171
if [ "$(AC)" = "$AC0" ]; then echo "  app_config after 171: IDENTICAL"; else echo "  app_config after 171: CHANGED (FAIL)"; fi
echo '-- 171 rollback x2'; db -v ON_ERROR_STOP=1 -f 171_ROLLBACK_BRAIN_STAGE4.sql | last 3 | head -1
                       db -v ON_ERROR_STOP=1 -f 171_ROLLBACK_BRAIN_STAGE4.sql | last 3 | head -1
echo "-- 172 after rollback (must FAIL)"; db -f 172_TEST_BRAIN_STAGE4.sql | failed
same "171 rollback"
echo "-- 171 after rollback"; db -v ON_ERROR_STOP=1 -f 171_BRAIN_STAGE4.sql | last 3 | head -1
echo "-- 172";        db -f 172_TEST_BRAIN_STAGE4.sql | passed
same "171 final"
echo '== stage 4 models at the end:'; db -At -c "select value::text from brain_settings where key = 'stage4_models'"
echo '== stage 4 rows at the end (tests rolled back):'; db -At -c "select (select count(*) from brain_student_params) + (select count(*) from brain_nightly_runs)"
echo '== 173 (founder read of the nightly runs, admin only)'
echo "-- 174 before 173 (must FAIL)"; db -f 174_TEST_BRAIN_FOUNDER_NIGHTLY.sql | failed
echo "-- 173";        db -v ON_ERROR_STOP=1 -f 173_BRAIN_FOUNDER_NIGHTLY.sql | last 3 | head -1
echo "-- 173 again";  db -v ON_ERROR_STOP=1 -f 173_BRAIN_FOUNDER_NIGHTLY.sql | last 3 | head -1
echo "-- 174";        db -f 174_TEST_BRAIN_FOUNDER_NIGHTLY.sql | passed
echo "-- 172 still";  db -f 172_TEST_BRAIN_STAGE4.sql | passed
same 173
echo '-- 173 rollback x2'; db -v ON_ERROR_STOP=1 -f 173_ROLLBACK_BRAIN_FOUNDER_NIGHTLY.sql | last 3 | head -1
                       db -v ON_ERROR_STOP=1 -f 173_ROLLBACK_BRAIN_FOUNDER_NIGHTLY.sql | last 3 | head -1
echo "-- 174 after rollback (must FAIL)"; db -f 174_TEST_BRAIN_FOUNDER_NIGHTLY.sql | failed
echo "-- 173 after rollback"; db -v ON_ERROR_STOP=1 -f 173_BRAIN_FOUNDER_NIGHTLY.sql | last 3 | head -1
echo "-- 174";        db -f 174_TEST_BRAIN_FOUNDER_NIGHTLY.sql | passed
same "173 final"
# STAGE34_HOOK
echo '-- 162 again at the end'; db -f 162_TEST_BRAIN_V1_SCHEMA.sql | passed
echo '== switch still off at the end:'; db -At -c "select value from brain_settings where key = 'mode'"
echo '== tables empty at the end (tests rolled back):'; db -At -c "select (select count(*) from brain_skill_state) + (select count(*) from brain_card_memory)"
