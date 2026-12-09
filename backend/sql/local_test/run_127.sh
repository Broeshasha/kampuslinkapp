#!/usr/bin/env bash
# LOCAL TEST of 127/128 on a THROW-AWAY Postgres (never Supabase): the 125 chain (run_125.sh, database t125), then
# production facts the shim missed: step check 0..4 (02_V1_SCHEMA) and push_missed_days [2,4,7,14,30].
#   bash local_test/run_127.sh <port> [psql path]
set -u
PORT=${1:?port}
P=${2:-"C:/Program Files/PostgreSQL/18/bin/psql.exe"}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1 | grep -v '^CONTEXT' | grep -v 'no transaction in progress'; }
db() { q -d t125 "$@"; }
last() { tail -n "${1:-1}"; }
bash local_test/run_125.sh "$PORT" "$P" > /dev/null
echo '== production facts: step check 0..4 + push_missed_days with 5 entries + a real student at step 4'
db -c "alter table public.user_reminder_state add constraint user_reminder_state_step_check check (step between 0 and 4)" | last
db -c "update public.app_config set value = '[2,4,7,14,30]'::jsonb where key = 'push_missed_days'" | last
db -c "insert into public.app_config(key, value) select 'push_missed_days', '[2,4,7,14,30]'::jsonb where not exists (select 1 from public.app_config where key = 'push_missed_days')" | last
db -c "insert into public.user_reminder_state (user_id, step, last_active_at, unsubscribed, stopped, study_time, study_days) select id, 4, '2026-11-20 18:35+00', false, false, '17:00', '{1,2,3,4,5,6,7}' from public.profiles order by id desc limit 1 on conflict (user_id) do update set step = 4, last_active_at = excluded.last_active_at, last_sent_at = null" | last
db -c "insert into public.push_tokens (token, user_id, platform, updated_at) select 'zz-real-like', id, 'android', now() from public.profiles order by id desc limit 1 on conflict (token) do nothing" | last
echo '== 126 now (must FAIL like production: 23514)'; db -f 126_TEST_PUSH_SPACING.sql | grep -o 'violates check constraint "[a-z_]*"\|PUSH SPACING TEST[^)]*)' | head -1
echo '== 128 before 127 (must FAIL)';  db -f 128_TEST_PUSH_STEP_CAP.sql | grep -o 'PUSH STEP CAP TEST T0 FAILED[^(]*\|PUSH SPACING TEST[^)]*)' | head -1
echo '== 127 first';  db -v ON_ERROR_STOP=1 -f 127_PUSH_STEP_CAP.sql | last 3
echo '== 127 again';  db -v ON_ERROR_STOP=1 -f 127_PUSH_STEP_CAP.sql | last 3
echo '== 128';        db -f 128_TEST_PUSH_STEP_CAP.sql | last
echo '== 128 again';  db -f 128_TEST_PUSH_STEP_CAP.sql | last
echo '== 126 (after 127)'; db -f 126_TEST_PUSH_SPACING.sql | last
echo '== 116 (after 127)'; db -f 116_TEST_PUSH_QUIET_TIMES.sql | last
echo '== real clock run (push_batch) does not fail'; db -tAc "select jsonb_typeof(public.push_batch(5000))" | last
echo '== rollback x2'; db -v ON_ERROR_STOP=1 -f 127_ROLLBACK_PUSH_STEP_CAP.sql | last 3
                       db -v ON_ERROR_STOP=1 -f 127_ROLLBACK_PUSH_STEP_CAP.sql | last 3
echo '== 128 after rollback (must FAIL)'; db -f 128_TEST_PUSH_STEP_CAP.sql | grep -o 'PUSH STEP CAP TEST T0 FAILED[^(]*\|PUSH SPACING TEST[^)]*)' | head -1
echo '== 127 after rollback'; db -v ON_ERROR_STOP=1 -f 127_PUSH_STEP_CAP.sql | last 3
echo '== 128 again'; db -f 128_TEST_PUSH_STEP_CAP.sql | last
echo '== guard: a different _push_batch_at stops 127'
db -c "create or replace function public._push_batch_at(p_limit integer, p_now timestamptz) returns jsonb language sql as \$\$ select '[]'::jsonb \$\$" | last
db -v ON_ERROR_STOP=1 -f 127_PUSH_STEP_CAP.sql | grep -o '127 STOPPED[^.]*'
