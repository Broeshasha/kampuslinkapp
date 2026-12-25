#!/usr/bin/env bash
# LOCAL TEST of 213-220 on a THROW-AWAY Postgres (never Supabase). Usage from backend/sql:
#   bash local_test/run_213.sh <port> <folder with importer payloads: 3004 + 3016 (import_v2.py --emit-payloads)>
# Per file: TEST before (must FAIL), RUN x2, TEST x2, ROLLBACK x2, RUN, TEST; then V1 fingerprint + progress probe.
set -u
export PGCLIENTENCODING=UTF8
PORT=${1:?port}; PAY=${2:-}; P="C:/Program Files/PostgreSQL/18/bin/psql.exe"
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1 | grep -vE '^(CONTEXT|PL/pgSQL function|SQL statement)'; }
db() { q -d tc213 "$@"; }
line() { grep -oE '(ERROR: .*|[A-Z0-9 ]*TEST: ALL.*)' | head -1 | cut -c1-230; }
run() { db -v ON_ERROR_STOP=1 -f "$1" | grep -vE '^\([0-9]+ row|^-|^$' | tail -2 | tr '\n' ' ' | cut -c1-260; echo; }
q -d postgres -c 'drop database if exists tc213' -c 'create database tc213'
db -v ON_ERROR_STOP=1 -f local_test/shim_content_v2.sql >/dev/null || { echo SHIM FAILED; exit 1; }
db -c "create table if not exists public.kl_offers (speciality_id int, year text, enabled boolean not null default true, primary key (speciality_id, year));
 insert into public.study_modules (id, domain_id, speciality_id, academic_year, name) values (3005,12,74,'3AS','HG'),(3007,12,74,'3AS','ENG') on conflict do nothing;"
for f in 139_CONTENT_V2_SCHEMA 141_CONTENT_V2_FUNCTIONS 143_CONTENT_V2_MODULES 145_CONTENT_V2_LANG_GE; do db -v ON_ERROR_STOP=1 -f $f.sql >/dev/null; done
fp() { db -At -f local_test/content_v2_fingerprint.sql | grep -v '^[tf]$'; }; pr() { db -At -f local_test/content_v2_probe_v1.sql | grep -v '^[tf]$'; }
F0=$(fp); R0=$(pr)
imp() { for f in "$PAY"/*$1*.json; do [ -f "$f" ] || continue; W=$(cygpath -m "$f"); echo "  $(basename "$f") +$(db -At -c "select public.content_v2_import(pg_read_file('$W')::jsonb) ->> 'added_rows'")"; done; }
echo "== import 3004"; imp 3004; db -At -c "select public.content_v2_set_state(3004, 'v2') ->> 'state'"
for x in 213_TM_TECHNOLOGY:214 215_GE_HIDDEN:216 217_V2_CDN_ROLLOUT:218 219_OPTION_ORDER:220; do
  R=${x%%:*}; T=$(ls ${x#*:}_TEST_*.sql); B=${R%%_*}_ROLLBACK_${R#*_}.sql
  echo "== $R"; echo "before: $(db -f $T | line)"
  echo "run:    $(run $R.sql)"; echo "again:  $(run $R.sql)"
  echo "test:   $(db -f $T | line)"; echo "again:  $(db -f $T | line)"
  echo "back:   $(run $B)"; echo "back 2: $(run $B)"; echo "re-run: $(run $R.sql)"; echo "test:   $(db -f $T | line)"
  [ "$(fp)" = "$F0" ] && echo "V1 fingerprint: same" || { echo "V1 fingerprint: CHANGED"; diff <(echo "$F0") <(fp) | head -6; }
  [ "$(pr)" = "$R0" ] && echo "V1 progress:    same" || { echo "V1 progress: CHANGED"; diff <(echo "$R0") <(pr) | head -6; }
done
echo "== import 3016 after 213"; imp 3016
echo "== order of running: 214/216/218/220 all again"; for t in 214 216 218 220; do db -f $(ls ${t}_TEST_*.sql) | line; done
