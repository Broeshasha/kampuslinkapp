#!/usr/bin/env bash
# LOCAL TEST of Content V2 (139-146) on a THROW-AWAY Postgres (never Supabase).
# Claude's own cluster: initdb -A trust, any free port. Usage (Git Bash, from backend/sql):
#   bash local_test/run_content_v2.sh <port> [psql path] [payload dir]
# Builds database tc2 = shim_content_v2.sql (stand-in tables + the V1 functions copied byte-for-byte from the repo
# files that match production md5 of SQL 138, + a V1 fixture: module 3004 on the CDN, students, progress).
# Per file: TEST before RUN (must FAIL), RUN, RUN again, TEST x2, ROLLBACK x2, TEST (must FAIL), RUN, TEST; guards.
# After every step: the 1.4.0 fingerprint (content_v2_fingerprint.sql) and the V1 progress probe
# (content_v2_probe_v1.sql) must be IDENTICAL to the ones taken before 139.
# Third argument: a folder of importer payloads (tools/import_v2.py --emit-payloads): they are imported for real
# into the local copy (twice: the second run must add nothing), then the fingerprint must still be identical.
set -u
PORT=${1:?port}
P=${2:-"C:/Program Files/PostgreSQL/18/bin/psql.exe"}
PAY=${3:-}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1 | grep -v '^CONTEXT' | grep -v '^PL/pgSQL function' | grep -v '^SQL statement'; }
db() { q -d tc2 "$@"; }
last() { tail -n "${1:-1}"; }
passed() { grep -o '[A-Z0-9 ]*TEST[^"]*PASSED[^"]*' | head -1; }
failed() { grep -o 'ERROR: .*' | head -1 | cut -c1-160; }
fp() { db -At -f local_test/content_v2_fingerprint.sql | grep -v '^[tf]$'; }
probe() { db -At -f local_test/content_v2_probe_v1.sql | grep -v '^[tf]$'; }
same() {  # same <label>
  if [ "$(fp)" = "$FP0" ]; then echo "  1.4.0 fingerprint after $1: IDENTICAL"; else echo "  1.4.0 fingerprint after $1: CHANGED (FAIL)"; diff <(echo "$FP0") <(fp) | head -5; fi
  if [ "$(probe)" = "$PR0" ]; then echo "  V1 progress probe after $1: IDENTICAL"; else echo "  V1 progress probe after $1: CHANGED (FAIL)"; diff <(echo "$PR0") <(probe) | head -5; fi
}
md5s() { db -At -c "select p.proname || ' ' || md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace
  and p.proname in ('trg_bump_module_version','submit_answer','review_card','complete_lesson','save_reading_position','sync_progress',
  'app_open','get_my_cdn_paths','cdn_module_export','cdn_set_path','_lesson_json') order by 1"; }

q -d postgres -c 'drop database if exists tc2' -c 'create database tc2' | last
db -v ON_ERROR_STOP=1 -f local_test/shim_content_v2.sql > /dev/null || { echo 'SHIM FAILED'; exit 1; }
echo '== baseline md5 of the V1 functions (must equal BASELINE_138.md)'
BASE=$(md5s); echo "$BASE"
FP0=$(fp); PR0=$(probe)
echo "== 1.4.0 fingerprint before 139: $(echo "$FP0" | wc -l) lines; V1 probe: $(echo "$PR0" | wc -l) lines"
echo "$PR0" | grep -c 'ERROR' | sed 's/^/  probe lines with an expected error (draft lesson): /'

for n in 139:140:SCHEMA 141:142:FUNCTIONS 143:144:MODULES 145:146:LANG_GE; do
  R=${n%%:*}; rest=${n#*:}; T=${rest%%:*}; NAME=${rest#*:}
  RUN=${R}_CONTENT_V2_${NAME}.sql; RB=${R}_ROLLBACK_CONTENT_V2_${NAME}.sql; TEST=${T}_TEST_CONTENT_V2_${NAME}.sql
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
echo '-- 140 + 142 again at the end'; db -f 140_TEST_CONTENT_V2_SCHEMA.sql | passed; db -f 142_TEST_CONTENT_V2_FUNCTIONS.sql | passed

echo '== guards (each in a thrown-away transaction): a changed function stops the file'
printf '%s\n' 'begin;' "create or replace function public.review_card(p_card bigint, p_correct boolean, p_at timestamptz default null) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$;" '\i 141_CONTENT_V2_FUNCTIONS.sql' \
  | db -v ON_ERROR_STOP=1 | grep -o '141 STOPPED: [^.]*' | head -1
printf '%s\n' 'begin;' "create or replace function public.trg_bump_module_version() returns trigger language plpgsql as \$\$ begin return null; end \$\$;" '\i 139_CONTENT_V2_SCHEMA.sql' \
  | db -v ON_ERROR_STOP=1 | grep -o '139 STOPPED: [^.]*' | head -1
q -d postgres -c 'drop database if exists tc2g' -c 'create database tc2g template tc2' > /dev/null
printf '%s\n' 'begin;' "update public.study_modules set speciality_id = 75 where id = 3015;" '\i 143_CONTENT_V2_MODULES.sql' \
  | q -d tc2g -v ON_ERROR_STOP=1 | grep -o '143 STOPPED: [^.]*' | head -1
q -d postgres -c 'drop database if exists tc2g' > /dev/null
echo '-- guard: 143 rollback refuses once 3015 has lessons'
printf '%s\n' 'begin;' "insert into public.learn_lessons (module_id, position, status, ref, v2_state) values (3015, 1000101, 'draft', 'v2/x', 'v2_draft');" '\i 143_ROLLBACK_CONTENT_V2_MODULES.sql' \
  | db -v ON_ERROR_STOP=1 | grep -o '143 ROLLBACK STOPPED: [^.]*' | head -1

if [ -n "$PAY" ] && [ -d "$PAY" ]; then
  echo "== real importer payloads from $PAY (local copy only)"
  for f in "$PAY"/*.json; do
    W=$(cygpath -m "$f" 2>/dev/null || echo "$f")
    r1=$(db -At -c "select public.content_v2_import(pg_read_file('$W')::jsonb) ->> 'added_rows'")
    r2=$(db -At -c "select public.content_v2_import(pg_read_file('$W')::jsonb) ->> 'added_rows'")
    echo "  $(basename "$f"): first run added $r1 rows, second run added $r2 (must be 0)"
  done
  db -At -c "select 'V2 rows: lessons ' || count(*) filter (where v2_state is not null) || ', published V2 ' || count(*) filter (where v2_state is not null and status = 'published') from public.learn_lessons"
  db -At -c "select 'V2 cards ' || (select count(*) from public.learn_cards where v2_state is not null) || ', questions ' || (select count(*) from public.learn_questions where v2_state is not null) || ', items ' || (select count(*) from public.content_v2_items) || ', skills ' || (select count(*) from public.learn_skills) || ', v1 map (cards with v1_id) ' || (select count(*) from public.learn_cards where v1_id is not null)"
  same "real import"
  echo '-- tester reads one chapter (founder debug build path)'
  db -At -c "insert into public.content_v2_testers (user_id) values ('00000000-0000-0000-0000-000000000003') on conflict do nothing" > /dev/null
  db -At -c "begin; select set_config('request.jwt.claims', '{\"sub\":\"00000000-0000-0000-0000-000000000003\"}', true) is null;
    select 'modules ' || (select string_agg(k, ',' order by k) from jsonb_object_keys(public.get_my_content_v2() -> 'modules') k);
    select 'chapter lessons ' || jsonb_array_length(public.get_my_content_v2(3004, 'chapter_02') -> 'lessons')
      || ', kB ' || length(public.get_my_content_v2(3004, 'chapter_02')::text) / 1024; rollback;" | grep -v '^[tf]$'
  echo '-- TM student, 1.4.0 catalog still without 3015 / 3020; new app (tester) sees 3015'
  db -At -c "insert into public.content_v2_testers (user_id) values ('00000000-0000-0000-0000-000000000002') on conflict do nothing" > /dev/null
  db -At -c "begin; select set_config('request.jwt.claims', '{\"sub\":\"00000000-0000-0000-0000-000000000002\"}', true) is null;
    select 'TM catalog modules: ' || coalesce((select string_agg(x ->> 'id', ',') from jsonb_array_elements(public.get_my_catalog() -> 'modules') x), 'none');
    select 'TM V2 modules: ' || coalesce((select string_agg(k, ',' order by k) from jsonb_object_keys(public.get_my_content_v2() -> 'modules') k), 'none'); rollback;" | grep -v '^[tf]$'
  db -At -c "delete from public.content_v2_testers" > /dev/null
  same "tester reads"
fi

echo '== full rollback chain 145 -> 139 (V2 rows stay, unreachable)'
for f in 145_ROLLBACK_CONTENT_V2_LANG_GE 141_ROLLBACK_CONTENT_V2_FUNCTIONS 139_ROLLBACK_CONTENT_V2_SCHEMA; do db -v ON_ERROR_STOP=1 -f $f.sql | last 1; done
if [ "$(md5s)" = "$BASE" ]; then echo '  function md5s back to the 138 baseline: YES'; else echo '  function md5s back to baseline: NO (FAIL)'; fi
same "full rollback"
