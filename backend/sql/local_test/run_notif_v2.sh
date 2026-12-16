#!/usr/bin/env bash
# LOCAL TEST of Notifications V2 (150-158) on a THROW-AWAY Postgres (never Supabase).
# Claude's own cluster: initdb -A trust, any free port. Usage (Git Bash, from backend/sql):
#   bash local_test/run_notif_v2.sh <port> [psql path] [base]
# Builds database tn2 = the live push chain (shim_push121 -> 115 -> 119 -> 121 -> 123 -> 125 -> 127 -> 129 -> 131
# + shim_notif_v2), then per file: TEST before RUN (must FAIL), RUN, RUN again, TEST, ROLLBACK x2, TEST (must FAIL
# or show the rollback), RUN again, TEST. Third argument "base" = only build the chain and print the md5 baseline.
set -u
PORT=${1:?port}
P=${2:-"C:/Program Files/PostgreSQL/18/bin/psql.exe"}
ONLY=${3:-all}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1 | grep -v '^CONTEXT' | grep -v 'no transaction in progress' | grep -v '^PL/pgSQL function' | grep -v '^SQL statement'; }
db() { q -d tn2 "$@"; }
last() { tail -n "${1:-1}"; }
passed() { grep -o '[A-Z0-9 ]*TEST[^"]*PASSED[^"]*' | head -1; }
failed() { grep -o 'ERROR: .*' | head -1 | cut -c1-200; }

q -d postgres -c 'drop database if exists tn2' -c 'create database tn2' | last
echo '== base chain (push 115..129 + 131 + notif shim)'
db -v ON_ERROR_STOP=1 -f local_test/shim_push121.sql | last
db -v ON_ERROR_STOP=1 -1 -f 115_PUSH_QUIET_TIMES.sql > /dev/null
for f in 119_CHANNEL_PUSH_ON 121_RAMADAN_QUIET 123_RAMADAN_CHANNEL_WINDOW 125_PUSH_SPACING 127_PUSH_STEP_CAP 129_NB_SERVER_REMINDER 131_CHANNEL_READS; do
  db -v ON_ERROR_STOP=1 -f $f.sql > /dev/null || echo "FAIL $f"
done
db -c "alter table public.user_reminder_state add constraint user_reminder_state_step_check check (step between 0 and 4)" > /dev/null
db -c "update public.app_config set value = '[2,4,7,14,30]'::jsonb where key = 'push_missed_days'" > /dev/null
db -c "insert into public.profiles values ('00000000-0000-0000-0000-000000000004', 'fr'), ('00000000-0000-0000-0000-000000000005', 'en'), ('00000000-0000-0000-0000-000000000006', null) on conflict do nothing" > /dev/null
db -v ON_ERROR_STOP=1 -f local_test/shim_notif_v2.sql | last
echo '== baseline md5 (must equal the constants in 151/153/155/157)'
db -At -c "select p.proname || ' ' || md5(replace(p.prosrc, chr(13), '')) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname in ('push_batch','_push_batch_at','_push_quiet_reason','_ramadan_cfg','register_push_token',
  'push_dead_tokens','set_nb_reminder','get_nb_reminder','set_channel_reads','_cfg_hm','_cfg_minutes') order by 1"
[ "$ONLY" = base ] && exit 0

echo '== 150 (read only): one table, nothing changed'
db -At -v ON_ERROR_STOP=1 -f 150_CHECK_NOTIF_V2_READY.sql > n150.out; echo "rows: $(wc -l < n150.out)"
grep -E '^(1 fn|2 col|3 count|4 calendar|5 prayer|6 template|7 config|8 cron)' n150.out | cut -c1-160 | head -80
db -At -c "select count(*) from pg_class where relname like 'kl\\_notif\\_%' or relname = 'kl_broadcasts'" | sed 's/^/V2 tables after 150 (must be 0): /'
rm -f n150.out

echo '== 151'
echo '-- 152 before 151 (must FAIL)'; db -f 152_TEST_NOTIF_V2_SCHEMA_APP.sql | failed
echo '-- 151';        db -v ON_ERROR_STOP=1 -f 151_NOTIF_V2_SCHEMA_APP.sql | last 2
echo '-- 151 again';  db -v ON_ERROR_STOP=1 -f 151_NOTIF_V2_SCHEMA_APP.sql | last 2
echo '-- 152';        db -f 152_TEST_NOTIF_V2_SCHEMA_APP.sql | passed
echo '-- 152 again';  db -f 152_TEST_NOTIF_V2_SCHEMA_APP.sql | passed
echo '-- rollback x2'; db -v ON_ERROR_STOP=1 -f 151_ROLLBACK_NOTIF_V2_SCHEMA_APP.sql | last 2
                       db -v ON_ERROR_STOP=1 -f 151_ROLLBACK_NOTIF_V2_SCHEMA_APP.sql | last 2
echo '-- 152 after rollback (must FAIL)'; db -f 152_TEST_NOTIF_V2_SCHEMA_APP.sql | failed
echo '-- 151 after rollback'; db -v ON_ERROR_STOP=1 -f 151_NOTIF_V2_SCHEMA_APP.sql | last 2
echo '-- 152';        db -f 152_TEST_NOTIF_V2_SCHEMA_APP.sql | passed
echo '-- guard: a changed register_push_token stops 151 (thrown away)'
printf '%s\n' 'begin;' "create or replace function public.register_push_token(p_token text, p_platform text default 'android') returns void language plpgsql as \$\$ begin null; end \$\$;" '\i 151_NOTIF_V2_SCHEMA_APP.sql' \
  | db -v ON_ERROR_STOP=1 | grep -o 'STOP: [^.]*' | head -1

echo '== 153'
echo '-- 154 before 153 (must FAIL)'; db -f 154_TEST_NOTIF_V2_ENGINE.sql | failed
echo '-- 153';        db -v ON_ERROR_STOP=1 -f 153_NOTIF_V2_ENGINE.sql | last 2
echo '-- 153 again';  db -v ON_ERROR_STOP=1 -f 153_NOTIF_V2_ENGINE.sql | last 2
echo '-- 154';        db -f 154_TEST_NOTIF_V2_ENGINE.sql | passed
echo '-- 154 again';  db -f 154_TEST_NOTIF_V2_ENGINE.sql | passed
echo '-- 152 (after 153)'; db -f 152_TEST_NOTIF_V2_SCHEMA_APP.sql | passed
echo '-- rollback x2'; db -v ON_ERROR_STOP=1 -f 153_ROLLBACK_NOTIF_V2_ENGINE.sql | last 2
                       db -v ON_ERROR_STOP=1 -f 153_ROLLBACK_NOTIF_V2_ENGINE.sql | last 2
echo '-- 154 after rollback (must FAIL)'; db -f 154_TEST_NOTIF_V2_ENGINE.sql | failed
echo '-- 153 after rollback'; db -v ON_ERROR_STOP=1 -f 153_NOTIF_V2_ENGINE.sql | last 2
echo '-- 154';        db -f 154_TEST_NOTIF_V2_ENGINE.sql | passed
echo '-- guard: a changed _push_quiet_reason stops 153 (thrown away)'
printf '%s\n' 'begin;' "create or replace function public._push_quiet_reason(p_at timestamp) returns text language sql as \$\$ select null::text \$\$;" '\i 153_NOTIF_V2_ENGINE.sql' \
  | db -v ON_ERROR_STOP=1 | grep -o 'STOP: [^.]*' | head -1

echo '== 155'
echo '-- 156 before 155 (must FAIL)'; db -f 156_TEST_NOTIF_V2_FOUNDER_DATA.sql | failed
echo '-- 155 as shipped (founder id written in; local profile exists)'; db -v ON_ERROR_STOP=1 -f 155_NOTIF_V2_FOUNDER_DATA.sql | last 2
echo '-- 155 with an id filled in (local copy of the file, id of local student 03)'
sed "s/PASTE-YOUR-USER-ID-HERE/00000000-0000-0000-0000-000000000003/" 155_NOTIF_V2_FOUNDER_DATA.sql > n155_filled.sql
db -v ON_ERROR_STOP=1 -f n155_filled.sql | last 2
echo '-- 155 again';  db -v ON_ERROR_STOP=1 -f n155_filled.sql | last 2
echo '-- 156';        db -f 156_TEST_NOTIF_V2_FOUNDER_DATA.sql | passed
echo '-- 156 again';  db -f 156_TEST_NOTIF_V2_FOUNDER_DATA.sql | passed
echo '-- 154 (after 155)'; db -f 154_TEST_NOTIF_V2_ENGINE.sql | passed
echo '-- calendar rows marked | all (summer 2027-07-09..08-31: 54 days, 15 Aug already there -> 53 marked; 49 + 53 = 102)'
db -At -c "select count(*) filter (where source = 'notif_v2_155'), count(*) from public.kl_calendar_days"
echo '-- rollback x2'; db -v ON_ERROR_STOP=1 -f 155_ROLLBACK_NOTIF_V2_FOUNDER_DATA.sql | last 2
                       db -v ON_ERROR_STOP=1 -f 155_ROLLBACK_NOTIF_V2_FOUNDER_DATA.sql | last 2
echo '-- after rollback: marked rows (0) | all rows (49 again) | {name} templates enabled again (2)'
db -At -c "select (select count(*) from public.kl_calendar_days where source = 'notif_v2_155'), (select count(*) from public.kl_calendar_days),
  (select count(*) from public.kl_notification_templates where enabled and position('{name}' in title || body) > 0)"
echo '-- 156 after rollback (must FAIL)'; db -f 156_TEST_NOTIF_V2_FOUNDER_DATA.sql | failed
echo '-- 155 after rollback'; db -v ON_ERROR_STOP=1 -f n155_filled.sql | last 2
echo '-- 156';        db -f 156_TEST_NOTIF_V2_FOUNDER_DATA.sql | passed
rm -f n155_filled.sql

echo '== 157'
echo '-- 158 before 157 (must FAIL)'; db -f 158_TEST_NOTIF_V2_ON.sql | failed
echo '-- 157';        db -v ON_ERROR_STOP=1 -f 157_NOTIF_V2_ON.sql | last 2
echo '-- 157 again';  db -v ON_ERROR_STOP=1 -f 157_NOTIF_V2_ON.sql | last 2
echo '-- 158';        db -f 158_TEST_NOTIF_V2_ON.sql | passed
echo '-- 154 (mode on)'; db -f 154_TEST_NOTIF_V2_ENGINE.sql | passed
echo '-- rollback x2'; db -v ON_ERROR_STOP=1 -f 157_ROLLBACK_NOTIF_V2_ON.sql | last 2
                       db -v ON_ERROR_STOP=1 -f 157_ROLLBACK_NOTIF_V2_ON.sql | last 2
echo '-- 158 after rollback (must FAIL)'; db -f 158_TEST_NOTIF_V2_ON.sql | failed
echo '-- 130 after rollback (old NB server reminder works again)'; db -f 130_TEST_NB_SERVER_REMINDER.sql | passed
echo '-- 157 after rollback'; db -v ON_ERROR_STOP=1 -f 157_NOTIF_V2_ON.sql | last 2
echo '-- 158';        db -f 158_TEST_NOTIF_V2_ON.sql | passed
echo '-- guard: a changed _push_batch_at stops 157 (thrown away)'
printf '%s\n' 'begin;' "create or replace function public._push_batch_at(p_limit integer, p_now timestamptz) returns jsonb language sql as \$\$ select '[]'::jsonb \$\$;" '\i 157_NOTIF_V2_ON.sql' \
  | db -v ON_ERROR_STOP=1 | grep -o 'STOP: [^.]*' | head -1
echo '== register_push_token unchanged at the end (1.4.0)'
db -At -c "select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'register_push_token'"
echo '== 1.4.0 path: old register_push_token still works'
db -At -c "begin; select set_config('request.jwt.claims', '{\"sub\":\"00000000-0000-0000-0000-000000000001\"}', true); set local role authenticated;
  select public.register_push_token('zz-old-app-token-000000000001', 'android'); reset role;
  select 'old token: notif_v=' || coalesce(notif_v::text, 'null') from public.push_tokens where token = 'zz-old-app-token-000000000001'; rollback;" | grep 'old token'
