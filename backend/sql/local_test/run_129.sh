#!/usr/bin/env bash
# LOCAL TEST of 129/130 on a THROW-AWAY Postgres (never Supabase): the 125 chain (run_125.sh, database t125), then
# production facts the shims missed (step check 0..4, push_missed_days [2,4,7,14,30], more students), then:
#   path A: 127 NOT run -> 129 straight on 125 (129 brings the 127 cap)
#   path B: 129 rollback (-> 127) -> 129 again on 127
#   bash local_test/run_129.sh <port> [psql path]       (Git Bash, from backend/sql)
set -u
PORT=${1:?port}
P=${2:-"C:/Program Files/PostgreSQL/18/bin/psql.exe"}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1 | grep -v '^CONTEXT' | grep -v 'no transaction in progress'; }
db() { q -d t125 "$@"; }
last() { tail -n "${1:-1}"; }
bash local_test/run_125.sh "$PORT" "$P" > /dev/null
echo '== production facts: step check 0..4, push_missed_days with 5 entries, 6 students, a student at step 4'
db -c "alter table public.user_reminder_state add constraint user_reminder_state_step_check check (step between 0 and 4)" | last
db -c "update public.app_config set value = '[2,4,7,14,30]'::jsonb where key = 'push_missed_days'" | last
db -c "insert into public.profiles values ('00000000-0000-0000-0000-000000000004', 'fr'), ('00000000-0000-0000-0000-000000000005', 'en'), ('00000000-0000-0000-0000-000000000006', null) on conflict do nothing" | last
db -c "insert into public.user_reminder_state (user_id, step, last_active_at, unsubscribed, stopped, study_time, study_days) select id, 4, '2026-11-20 18:35+00', false, false, '17:00', '{1,2,3,4,5,6,7}' from public.profiles order by id desc limit 1 on conflict (user_id) do update set step = 4, last_active_at = excluded.last_active_at, last_sent_at = null" | last
db -c "insert into public.push_tokens (token, user_id, platform, updated_at) select 'zz-real-like', id, 'android', now() from public.profiles order by id desc limit 1 on conflict (token) do nothing" | last
echo '== 130 before 129 (must FAIL)';  db -f 130_TEST_NB_SERVER_REMINDER.sql | grep -o 'ERROR: .*' | head -1
echo '== path A: 129 on 125 (127 not run)'; db -v ON_ERROR_STOP=1 -f 129_NB_SERVER_REMINDER.sql | last 3
echo '== 129 again';  db -v ON_ERROR_STOP=1 -f 129_NB_SERVER_REMINDER.sql | last 3
echo '== 130';        db -f 130_TEST_NB_SERVER_REMINDER.sql | last
echo '== 130 again';  db -f 130_TEST_NB_SERVER_REMINDER.sql | last
echo '== 128 (after 129: the 127 cap is in)'; db -f 128_TEST_PUSH_STEP_CAP.sql | last
echo '== 126 (after 129)'; db -f 126_TEST_PUSH_SPACING.sql | last
# 120/122/124 are not run here: with these production facts they already fail on 127 (their "3 channel pushes in
# one run" predates 125's one-per-run rule) - checked by hand, same answer on 127 and 129.
echo '== 116 (after 129)'; db -f 116_TEST_PUSH_QUIET_TIMES.sql | last
echo '== real clock run (push_batch) does not fail'; db -tAc "select jsonb_typeof(public.push_batch(5000))" | last
echo '== 127 after 129 (must STOP: 129 already has the cap)'; db -v ON_ERROR_STOP=1 -f 127_PUSH_STEP_CAP.sql | grep -o '127 STOPPED[^.]*'
echo '== rollback x2'; db -v ON_ERROR_STOP=1 -f 129_ROLLBACK_NB_SERVER_REMINDER.sql | last 3
                       db -v ON_ERROR_STOP=1 -f 129_ROLLBACK_NB_SERVER_REMINDER.sql | last 3
echo '== 128 after rollback (127 kept: passes)'; db -f 128_TEST_PUSH_STEP_CAP.sql | last
echo '== 130 after rollback (must FAIL)';        db -f 130_TEST_NB_SERVER_REMINDER.sql | grep -o 'ERROR: .*' | head -1
echo '== path B: 129 on 127 (switch back on: the rollback set enabled false, a second 129 never overwrites it)'
db -v ON_ERROR_STOP=1 -f 129_NB_SERVER_REMINDER.sql | last 3
db -c "update public.app_config set value = value || '{\"enabled\": true}'::jsonb where key = 'nb_server_reminder'" | last
echo '== 130';        db -f 130_TEST_NB_SERVER_REMINDER.sql | last
echo '== 128';        db -f 128_TEST_PUSH_STEP_CAP.sql | last
echo '== guard: a different _push_batch_at stops 129 (inside a transaction that is thrown away: 129 stays live)'
printf '%s\n' 'begin;' "create or replace function public._push_batch_at(p_limit integer, p_now timestamptz) returns jsonb language sql as \$\$ select '[]'::jsonb \$\$;" '\i 129_NB_SERVER_REMINDER.sql' \
  | db -v ON_ERROR_STOP=1 | grep -o '129 STOPPED[^.]*'
echo '== still 129 (kept for crosscheck)'; db -tAc "select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = '_push_batch_at'" | last
