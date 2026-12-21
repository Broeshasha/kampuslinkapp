#!/usr/bin/env bash
# LOCAL TEST of SQL 184-190 (FHEMT GOD MODE phase 1 + 1.5 journey + v2 app_seen cap) on a THROW-AWAY Postgres (never Supabase).
# Usage (Git Bash, from backend/sql): bash local_test/run_184.sh <port> [psql path]
# Database tg184 = shim_content_v2.sql (the V1 functions byte-for-byte + the V1 fixture used for the 1.4.0
# fingerprint) + the switch tables (brain_settings, content_v2_settings, app_config notif rows) + the tables God mode
# reads (study_daily, kl_daily5_results, reports, kl_notif_daily_stats, kl_autopilot_alerts, ...) with demo rows.
# Checks: TEST before RUN (must FAIL), RUN x2, TEST x2, ROLLBACK x2, TEST (must FAIL), RUN, TEST, for 184 and 186;
# after every step: the 1.4.0 fingerprint (content_v2_fingerprint.sql) and the md5 of EVERY function that existed
# before 184 must be IDENTICAL; the switch values must be the same as before (tests roll back).
set -u
PORT=${1:?port}
P=${2:-"C:/Program Files/PostgreSQL/18/bin/psql.exe"}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" </dev/null 2>&1 | grep -v '^CONTEXT' | grep -v '^PL/pgSQL function' | grep -v '^SQL statement'; }
qi() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1; }
db() { q -d tg184 "$@"; }
passed() { grep -o '[A-Z0-9 ]*TEST[^"]*PASSED[^"]*' | head -1; }
failed() { grep -o 'ERROR: .*' | head -1 | cut -c1-160; }
fp() { db -At -f local_test/content_v2_fingerprint.sql | grep -v '^[tf]$'; }
oldfns() { db -At -c "select p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ') ' || md5(replace(p.prosrc, chr(13), ''))
  || ' ' || coalesce(array_to_string(p.proacl, ','), '-') from pg_proc p where p.pronamespace = 'public'::regnamespace
  and p.proname not like 'god\_%' and p.proname not like '\_god\_%' and p.proname <> 'app_seen' order by 1"; }
switches() { db -At -c "select string_agg(key || '=' || value::text, ' ' order by key) from (select key, value from public.brain_settings
  union all select 'cv2_' || key, value from public.content_v2_settings union all select key, value from public.app_config
  where key in ('notif_v2', 'nb_server_reminder')) x"; }
same() {
  if [ "$(fp)" = "$FP0" ]; then echo "  1.4.0 fingerprint after $1: IDENTICAL"; else echo "  1.4.0 fingerprint after $1: CHANGED (FAIL)"; diff <(echo "$FP0") <(fp) | head -5; fi
  if [ "$(oldfns)" = "$FN0" ]; then echo "  old functions ($(echo "$FN0" | wc -l)) after $1: IDENTICAL"; else echo "  old functions after $1: CHANGED (FAIL)"; diff <(echo "$FN0") <(oldfns) | head -5; fi
  if [ "$(switches)" = "$SW0" ]; then echo "  switch values after $1: IDENTICAL"; else echo "  switch values after $1: CHANGED (FAIL)"; fi
}

q -d postgres -c 'drop database if exists tg184' -c 'create database tg184' | tail -1
qi -d tg184 -v ON_ERROR_STOP=1 -f local_test/shim_content_v2.sql > "${TMPDIR:-/tmp}/god_shim.log" || { echo "SHIM FAILED"; grep ERROR "${TMPDIR:-/tmp}/god_shim.log" | head -3; exit 1; }
qi -d tg184 -v ON_ERROR_STOP=1 -f local_test/shim_god.sql > /dev/null || { echo 'GOD SHIM FAILED'; qi -d tg184 -v ON_ERROR_STOP=1 -f local_test/shim_god.sql | grep ERROR | head -3; exit 1; }
FP0=$(fp); FN0=$(oldfns); SW0=$(switches)
echo "== baseline: 1.4.0 fingerprint $(echo "$FP0" | wc -l) lines; old functions $(echo "$FN0" | wc -l); switches: $SW0"

for n in 184:185:MODE_SCHEMA 186:187:MODE_FUNCTIONS 188:189:JOURNEY 190:190:APP_SEEN_CAP; do
  R=${n%%:*}; rest=${n#*:}; T=${rest%%:*}; NAME=${rest#*:}
  RUN=${R}_GOD_${NAME}.sql; RB=${R}_ROLLBACK_GOD_${NAME}.sql; TEST=${T}_TEST_GOD_${NAME}.sql
  echo "== $R"
  echo "-- $T before $R (must FAIL)"; db -f $TEST | failed
  echo "-- $R";        db -v ON_ERROR_STOP=1 -f $RUN | tail -3 | head -1
  echo "-- $R again";  db -v ON_ERROR_STOP=1 -f $RUN | tail -3 | head -1
  echo "-- $T";        db -f $TEST | passed
  echo "-- $T again";  db -f $TEST | passed
  same "$R"
  echo '-- rollback x2'; db -v ON_ERROR_STOP=1 -f $RB | tail -3 | head -1
                         db -v ON_ERROR_STOP=1 -f $RB | tail -3 | head -1
  echo "-- $T after rollback (must FAIL)"; db -f $TEST | failed
  same "$R rollback"
  echo "-- $R after rollback"; db -v ON_ERROR_STOP=1 -f $RUN | tail -3 | head -1
  echo "-- $T";        db -f $TEST | passed
done
echo '-- 185 + 187 + 189 + 190 again at the end'; db -f 185_TEST_GOD_MODE_SCHEMA.sql | passed; db -f 187_TEST_GOD_MODE_FUNCTIONS.sql | passed
db -f 189_TEST_GOD_JOURNEY.sql | passed; db -f 190_TEST_GOD_APP_SEEN_CAP.sql | passed
same "all"
echo '== read-only check 192 (local demo values)'; db -At -F ' | ' -f 192_CHECK_GOD_REPORTS_AND_DELETE.sql
echo '== delete_my_account (03 text) removes kl_app_seen rows'; db -f local_test/cascade_app_seen.sql | grep -o 'CASCADE PROOF [^(]*' | head -1
echo '== 186 without 184 (fresh copy, must STOP)'
q -d postgres -c 'drop database if exists tg184b' -c 'create database tg184b' | tail -1
qi -d tg184b -v ON_ERROR_STOP=1 -f local_test/shim_content_v2.sql > /dev/null
q -d tg184b -v ON_ERROR_STOP=1 -f 186_GOD_MODE_FUNCTIONS.sql | grep -o 'STOP: [^,]*' | head -1
q -d tg184b -v ON_ERROR_STOP=1 -f 190_GOD_APP_SEEN_CAP.sql | grep -o 'STOP: [^.]*' | head -1
q -d postgres -c 'drop database if exists tg184b' | tail -1
echo '== demo numbers (admin view, computed for yesterday) -> local_test/god_demo.json'
db -At -c "select set_config('request.jwt.claims', '{\"sub\":\"00000000-0000-0000-0000-0000000000a1\"}', false) is null;" \
       -c "select public.god_compute_day(public.algiers_today() - 1, true, 'job') ->> 'ok';" \
       -c "select jsonb_pretty(jsonb_build_object('today', public.god_today(), 'system', public.god_system(), 'switches', public.god_switches(), 'days', public.god_days(3)))" \
  > local_test/god_demo.json
head -c 600 local_test/god_demo.json; echo
db -At -c "select count(*) from public.god_daily" | sed 's/^/  saved days: /'
