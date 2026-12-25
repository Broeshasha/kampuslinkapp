#!/usr/bin/env bash
# LOCAL TEST of the social SQL (200-...) on a THROW-AWAY Postgres (never Supabase). From backend/sql:
#   bash local_test/run_social.sh <port> [psql path]
# Base = the notif chain of run_notif_v2.sh (151, 153, 155, 157) + shim_social.sql, in database tsoc.
# Per file: TEST before RUN (must FAIL), RUN x2, TEST x2, ROLLBACK x2, TEST (must FAIL), RUN, TEST.
set -u
PORT=${1:?port}
P=${2:-"C:/Program Files/PostgreSQL/18/bin/psql.exe"}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1; }
db() { q -d tsoc "$@"; }
verdict() { grep -oE '(ERROR|FEHLER|ERREUR): .*' | head -1 | cut -c1-260; }
run() { local o; o=$(db -v ON_ERROR_STOP=1 -At -F' | ' -f "$1"); echo "   $1 -> $(echo "$o" | grep -v NOTICE | tail -1)"; }
t() { echo "   $1 -> $(db -f "$1" | verdict)"; }
q -d postgres -c 'drop database if exists tsoc' -c 'create database tsoc' | grep -v NOTICE
{
db -v ON_ERROR_STOP=1 -f local_test/shim_push121.sql
db -v ON_ERROR_STOP=1 -1 -f 115_PUSH_QUIET_TIMES.sql
for f in 119_CHANNEL_PUSH_ON 121_RAMADAN_QUIET 123_RAMADAN_CHANNEL_WINDOW 125_PUSH_SPACING 127_PUSH_STEP_CAP 129_NB_SERVER_REMINDER 131_CHANNEL_READS; do db -v ON_ERROR_STOP=1 -f $f.sql; done
db -c "insert into public.profiles values ('00000000-0000-0000-0000-000000000004', 'fr'), ('00000000-0000-0000-0000-000000000005', 'en'), ('00000000-0000-0000-0000-000000000006', null) on conflict do nothing"
db -v ON_ERROR_STOP=1 -f local_test/shim_notif_v2.sql
for f in 151_NOTIF_V2_SCHEMA_APP 153_NOTIF_V2_ENGINE; do db -v ON_ERROR_STOP=1 -f $f.sql; done
db -v ON_ERROR_STOP=1 -f 155_NOTIF_V2_FOUNDER_DATA.sql; db -v ON_ERROR_STOP=1 -f 157_NOTIF_V2_ON.sql
db -v ON_ERROR_STOP=1 -f local_test/shim_social.sql
} | grep -E 'ERROR|STOP' | head
md5s() { db -At -c "select md5(string_agg(proname || md5(prosrc) || coalesce(proacl::text, ''), ',' order by proname, oid)) from pg_proc where pronamespace = 'public'::regnamespace and (proname like '%notif%' or proname like '%push%') and proname not like '%social%'"; }
M0=$(md5s)
echo '== notif tests before (baseline)'; for f in 152_TEST_NOTIF_V2_SCHEMA_APP 154_TEST_NOTIF_V2_ENGINE 158_TEST_NOTIF_V2_ON; do t $f.sql; done
pair() { # RUN TEST ROLLBACK
  echo "== $1"; t "$2"; run "$1"; run "$1"; t "$2"; t "$2"; run "$3"; run "$3"; echo '   (must fail:)'; t "$2"; run "$1"; t "$2"; }
pair 200_BUDDY.sql 201_TEST_BUDDY.sql 200_ROLLBACK_BUDDY.sql
[ -f 203_TEST_SOCIAL_NOTIF.sql ] && pair 202_SOCIAL_NOTIF.sql 203_TEST_SOCIAL_NOTIF.sql 202_ROLLBACK_SOCIAL_NOTIF.sql
[ -f 205_TEST_NOTES.sql ] && pair 204_NOTES.sql 205_TEST_NOTES.sql 204_ROLLBACK_NOTES.sql && { echo '   (201 + 203 again after 204:)'; t 201_TEST_BUDDY.sql; t 203_TEST_SOCIAL_NOTIF.sql; }
[ -f 209_TEST_REPORT_STUDENT.sql ] && pair 208_REPORT_STUDENT.sql 209_TEST_REPORT_STUDENT.sql 208_ROLLBACK_REPORT_STUDENT.sql && { echo '   (205 again after 208:)'; t 205_TEST_NOTES.sql; }
# 210 before 206 / 207 (first argument after psql: "210first"), else after
open_t() { # the old tests with public notes open (210 closes them); the switch goes back to false
  db -c "update public.app_config set value = 'true' where key = 'social_notes_public'"; for f in "$@"; do t "$f"; done; db -c "update public.app_config set value = 'false' where key = 'social_notes_public'"; }
F210() { pair 210_PRIVATE_NOTES.sql 211_TEST_PRIVATE_NOTES.sql 210_ROLLBACK_PRIVATE_NOTES.sql; echo '   (old tests with public notes open:)'; open_t 201_TEST_BUDDY.sql 203_TEST_SOCIAL_NOTIF.sql 205_TEST_NOTES.sql 209_TEST_REPORT_STUDENT.sql; }
[ "${3:-}" = 210first ] && F210
[ -f 207_TEST_DESK.sql ] && [ "${3:-}" = 210first ] && { echo '== 206 after 210'; run 206_DESK.sql; run 206_DESK.sql; t 207_TEST_DESK.sql; echo '   (public notes open:)'; open_t 207_TEST_DESK.sql 205_TEST_NOTES.sql; t 211_TEST_PRIVATE_NOTES.sql; run 210_PRIVATE_NOTES.sql; t 211_TEST_PRIVATE_NOTES.sql; }
[ -f 207_TEST_DESK.sql ] && [ "${3:-}" != 210first ] && pair 206_DESK.sql 207_TEST_DESK.sql 206_ROLLBACK_DESK.sql && { echo '   (201, 203, 205, 209 again after 206:)'; t 201_TEST_BUDDY.sql; t 203_TEST_SOCIAL_NOTIF.sql; t 205_TEST_NOTES.sql; t 209_TEST_REPORT_STUDENT.sql; }
[ "${3:-}" != 210first ] && { F210; echo '   (207 after 210, closed and open:)'; t 207_TEST_DESK.sql; open_t 207_TEST_DESK.sql; }
echo '== notif tests after (must be the same)'; for f in 152_TEST_NOTIF_V2_SCHEMA_APP 154_TEST_NOTIF_V2_ENGINE 158_TEST_NOTIF_V2_ON; do t $f.sql; done
[ "$M0" = "$(md5s)" ] && echo 'every old notif/push function: identical text and rights' || echo 'OLD FUNCTIONS CHANGED'
echo "tables left with test rows (must be 0): $(db -At -c 'select (select count(*) from public.kl_buddy_pairs) + (select count(*) from public.kl_buddy_invites)')"
