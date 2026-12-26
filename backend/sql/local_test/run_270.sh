#!/usr/bin/env bash
# LOCAL TEST of 270-275 on a THROW-AWAY Postgres (never Supabase). Usage from backend/sql:
#   bash local_test/run_270.sh <port> <folder with importer payloads of the LP modules (import_v2.py --emit-payloads)>
# Per file: TEST before (must FAIL), RUN x2, TEST x2, ROLLBACK x2, RUN, TEST. After every step: ALL answers of the student functions for one
# student of SE, M, TM, GE and a test account on SE are compared byte for byte with the answers before 270 (generated_at removed).
set -u
export PGCLIENTENCODING=UTF8
PORT=${1:?port}; PAY=${2:?payloads}; P="C:/Program Files/PostgreSQL/18/bin/psql.exe"
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1 | grep -vE '^(CONTEXT|PL/pgSQL function|SQL statement)'; }
db() { q -d tc270 "$@"; }
line() { grep -oE '(ERROR: .*|[A-Z0-9 ]*TEST: ALL.*)' | head -1 | cut -c1-260; }
run() { db -v ON_ERROR_STOP=1 -f "$1" | grep -vE '^\([0-9]+ row|^-|^$' | tail -2 | tr '\n' ' ' | cut -c1-330; echo; }
q -d postgres -c 'drop database if exists tc270' -c 'create database tc270'
db -v ON_ERROR_STOP=1 -f local_test/shim_content_v2.sql >/dev/null || { echo SHIM FAILED; exit 1; }
db -c "create table public.kl_offers (speciality_id int, year text, enabled boolean not null default true, primary key (speciality_id, year));
 insert into public.kl_offers values (74,'3AS',true),(75,'3AS',true),(76,'3AS',true),(77,'3AS',true);
 create or replace function public._is_offered(p_speciality int, p_year text) returns boolean language sql stable as \$\$ select exists (select 1 from public.kl_offers where speciality_id = p_speciality and year = p_year and enabled) \$\$;
 insert into public.study_modules (id, domain_id, speciality_id, academic_year, name) values (3001,12,74,'3AS','SVT'),(3002,12,74,'3AS','PHY'),(3003,12,74,'3AS','CHEM'),
  (3005,12,74,'3AS','HG'),(3007,12,74,'3AS','ENG'),(3011,12,75,'3AS','SVT'),(3013,12,75,'3AS','CHEM') on conflict do nothing;
 insert into public.kl_module_links values (3005,75),(3006,75),(3007,75),(3005,76),(3007,76),(3013,76) on conflict do nothing;
 insert into public.app_config (key, value) values ('bac_subjects', '{\"se\":[{\"key\":\"math\",\"modules\":[3004],\"coef\":5}],\"m\":[{\"key\":\"math\",\"modules\":[3014],\"coef\":7}]}'),
  ('daily5_only_subjects', '{\"mtm\":[{\"key\":\"hg\",\"modules\":[3005],\"coef\":1}],\"ge\":[{\"key\":\"hg\",\"modules\":[3005],\"coef\":1}]}'), ('daily5_mix_subjects', '{\"m\":[{\"key\":\"hg\",\"modules\":[3005],\"coef\":2}]}');"
for f in 139_CONTENT_V2_SCHEMA 141_CONTENT_V2_FUNCTIONS 143_CONTENT_V2_MODULES 145_CONTENT_V2_LANG_GE; do db -v ON_ERROR_STOP=1 -f $f.sql >/dev/null; done
db -c "update public.kl_offers set enabled = false where speciality_id = 77"   # 215 wants GE closed
for f in 213_TM_TECHNOLOGY 215_GE_HIDDEN 217_V2_CDN_ROLLOUT 219_OPTION_ORDER 227_TECH_FOR_OLD_BUILDS 160_BRAIN_V1_SCHEMA 161_BRAIN_V1_FUNCTIONS 164_BRAIN_BAC_SETTINGS 167_BRAIN_BAC_COEFFICIENTS; do
  db -v ON_ERROR_STOP=1 -f $f.sql | grep ERROR; done
db -c "update public.kl_offers set enabled = true where speciality_id = 77"
awk '/^create or replace function public.daily5_sources/{p=1} p{print} /^\$\$;/{if(p) exit}' 111_BAC_TM_OPEN.sql > "${TMPDIR:-/tmp}/d5s.sql"; db -v ON_ERROR_STOP=1 -f "$(cygpath -m "${TMPDIR:-/tmp}/d5s.sql")"
awk '/^CREATE OR REPLACE FUNCTION public.get_my_modules/{p=1} p{print} /^\$function\$$/{if(p) exit}' live/CONTENT_FUNCTIONS_2026-11-15.sql | sed '$s/$/;/' > "${TMPDIR:-/tmp}/gmm.sql"; db -v ON_ERROR_STOP=1 -f "$(cygpath -m "${TMPDIR:-/tmp}/gmm.sql")"
# get_onboarding_options of 233 (the push part is a stand-in here)
db -c "create table public.kl_stream_waits (user_id uuid, speciality_id int, pushed_at timestamptz); alter table public.kl_bac_streams add column icon text; alter table public.kl_speciality_meta add column display_name text;
 create table public.universities (id int, name text, city text, wilaya_id int); create table public.kl_waitlist (user_id uuid, speciality_id int); alter table public.specialities add column name text;
 create function public.stream_open_due(p_now timestamptz default now()) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$;" | grep ERROR
awk '/^CREATE OR REPLACE FUNCTION public.get_onboarding_options/{p=1} p{print} /^\$function\$;/{if(p) exit}' 233_STREAMS_FROM_SERVER.sql > "${TMPDIR:-/tmp}/goo.sql"; db -v ON_ERROR_STOP=1 -f "$(cygpath -m "${TMPDIR:-/tmp}/goo.sql")"
# like production today: V2 live + on the CDN for 3009, 3004, 3016-3019, 3021-3024; 100 % from the CDN, 0 % old
db -c "do \$x\$ declare m int; l bigint; begin
  foreach m in array array[3004,3009,3016,3017,3018,3019,3021,3022,3023,3024] loop
    perform public.content_v2_import(jsonb_build_object('module_id', m, 'lessons', jsonb_build_array(jsonb_build_object('ref','v2/chapter_01/ep1','position',1000101,'source_lang','ar','chapter_ref','chapter_01','unit_number',1,'unit_title',jsonb_build_object('ar','x'),'i18n',jsonb_build_array(jsonb_build_object('lang','ar','title','t','blocks','[]'::jsonb)))),
      'skills', jsonb_build_array(jsonb_build_object('skill_id','S-1','chapter_ref','chapter_01','position',1,'name','{}'::jsonb,'streams',jsonb_build_array('SE','M','TM','GE')))));
    perform public.content_v2_set_state(m, 'v2'); perform public.content_v2_cdn_set(m, 1, 'v2/m/'||m||'/1-0123456789abcdef/manifest.json');
  end loop; perform public.content_v2_rollout(100); end \$x\$;
 insert into public.profiles (id, track, bac_stream, academic_year, speciality_id) values ('00000000-0000-0000-0000-000000000005','bac','M','3AS',75),('00000000-0000-0000-0000-000000000006','bac','LP','3AS',78),
  ('00000000-0000-0000-0000-000000000007','bac','LE','3AS',79),('00000000-0000-0000-0000-000000000008','bac','LP','3AS',78) on conflict do nothing;" | grep ERROR
# 3005 + 3007 have published old-type lessons on the CDN, like production
db -c "insert into public.learn_lessons (module_id, position, status, source_lang, rights_status, chapter_ref, unit_number, unit_title) select m, 101, 'published', 'ar', 'own_work', 'chapter_01', 1, '{}' from unnest(array[3005, 3007]) m;
 insert into public.module_content_versions (module_id) values (3005), (3007) on conflict do nothing;
 insert into public.kl_module_meta (module_id, name_i18n, display_name) values (3005, '{\"ar\":\"h\",\"fr\":\"Histoire\",\"en\":\"h\"}', 'HG'), (3007, '{\"ar\":\"e\",\"fr\":\"Anglais\",\"en\":\"e\"}', 'ENG') on conflict do nothing;
 update public.module_content_versions set cdn_version = version, cdn_path = 'v1/m/' || module_id || '/x/manifest.json' where module_id in (3005, 3007);" | grep ERROR
cat > "${TMPDIR:-/tmp}/snap.sql" <<'S'
\set ON_ERROR_STOP 1
select format($q$set request.jwt.claims = '{"sub":"%s","role":"authenticated"}'; select '%s', md5(x), x from (select concat_ws(E'\x01',
 (select string_agg(i::text, ',' order by i) from public.my_module_ids() i), (public.get_my_catalog() - 'generated_at' #- '{config,daily5_only_subjects,lp}')::text, (select string_agg(m::text, ';') from public.get_my_modules() m),
 public.content_v2_index(22)::text, public.content_v2_index(18)::text, public.get_my_content_v2()::text, (public.get_my_content_v2(3009, 'chapter_01') #- '{skills,0,streams}')::text, public.get_my_content_v2(3028, 'chapter_01')::text,
 (public.brain_config() #- '{bac_subjects,lp}')::text, public.brain_get_my_state()::text, public.brain_save('[{"kind":"skill","module_id":3028,"rev":1,"data":{}}]')::text, public.get_my_tech_option()::text, public.get_my_cdn_paths()::text,
 public.user_in_module(3028)::text, public.user_in_module(3009)::text, (public.daily5_sources() - 'generated_at' #- '{streams,lp}')::text) x) y;$q$, p.id, p.bac_stream)
  from public.profiles p where p.speciality_id in (74, 75, 76, 77) order by p.id \gexec
S
snap() { db -At -f "$(cygpath -m "${TMPDIR:-/tmp}/snap.sql")"; }
S0=$(snap); echo "snapshot: $(echo "$S0" | grep -c '|') accounts, $(echo "$S0" | wc -c) bytes, errors: $(echo "$S0" | grep -c ERROR)"; echo "$S0" | grep ERROR | head -3
same() { if [ "$(snap)" = "$S0" ]; then echo "  SE/M/TM/GE answers after $1: IDENTICAL"; else echo "  SE/M/TM/GE answers after $1: CHANGED"; diff <(echo "$S0" | tr '\001' '\n') <(snap | tr '\001' '\n') | cut -c1-200 | head -${2:-6}; fi; }
imp() { for f in "$PAY"/$1_*.json; do [ -f "$f" ] || continue; W=$(cygpath -m "$f"); db -At -c "select public.content_v2_import(pg_read_file('$W')::jsonb) ->> 'added_rows'"; done | awk '{n+=$1} END {print "  import '$1': " NR " payloads, " n+0 " rows"}'; }
cycle() { R=$1; T=$(ls $2_TEST_*.sql); B=${R%%_*}_ROLLBACK_${R#*_}.sql
  echo "== $R"; echo "before: $(db -f $T | line)"; echo "run:    $(run $R.sql)"; echo "again:  $(run $R.sql)"; echo "test:   $(db -f $T | line)"; echo "again:  $(db -f $T | line)"; }
back() { echo "back:   $(run $B)"; echo "back 2: $(run $B)"; echo "test after back: $(db -f $T | line)"; echo "re-run: $(run $R.sql)"; echo "test:   $(db -f $T | line)"; }
cycle 270_LP_MODULES_HIDDEN 271; same 270; back; same "270 + rollback + 270"
echo "146 (T3 must fail now): $(db -f 146_TEST_CONTENT_V2_LANG_GE.sql | line)"
echo "== import"; for m in 3025 3026 3027 3028 3029 3030 3031; do imp $m; done; same "the import (draft)"
for m in 3025 3026 3027 3029 3030 3031; do db -At -c "do \$x\$ declare r int; begin
  if not exists (select 1 from public.content_v2_releases where module_id = $m) then perform public.content_v2_import(jsonb_build_object('module_id',$m,'lessons',jsonb_build_array(jsonb_build_object('ref','v2/chapter_01/ep1','position',1000101,'source_lang','ar','chapter_ref','chapter_01','unit_number',1,'unit_title',jsonb_build_object('ar','x'))))); end if;
  perform public.content_v2_set_state($m, 'v2'); select rev into r from public.content_v2_releases where module_id = $m; perform public.content_v2_cdn_set($m, r, 'v2/m/$m/' || r || '-0123456789abcdef/manifest.json'); end \$x\$"; done
same "release + CDN of the six"; echo "271 after the import: $(db -f 271_TEST_LP_MODULES_HIDDEN.sql | line)"
echo "270 again: $(run 270_LP_MODULES_HIDDEN.sql)"; echo "rollback now (must STOP): $(run 270_ROLLBACK_LP_MODULES_HIDDEN.sql)"
if [ -f 272_LP_OPEN.sql ]; then cycle 272_LP_OPEN 273; same "272 (its own lp entries left out of the comparison)"; back
  echo "271 while LP is open: $(db -f 271_TEST_LP_MODULES_HIDDEN.sql | line)"; fi
if [ -f 274_ISLAMIC_OPEN.sql ]; then echo "274 without its files on the CDN (must STOP): $(run 274_ISLAMIC_OPEN.sql)"
  db -At -c "do \$x\$ declare r int; begin perform public.content_v2_set_state(3028, 'v2'); select rev into r from public.content_v2_releases where module_id = 3028; perform public.content_v2_cdn_set(3028, r, 'v2/m/3028/' || r || '-0123456789abcdef/manifest.json'); end \$x\$"
  same "3028 live + CDN by mistake, lock A only"; echo "271 must say T2 FAILED only: $(db -f 271_TEST_LP_MODULES_HIDDEN.sql | line)"
  cycle 274_ISLAMIC_OPEN 275; echo "back:   $(run $B)"; echo "back 2: $(run $B)"; echo "271 after back: $(db -f 271_TEST_LP_MODULES_HIDDEN.sql | line)"; echo "273 after back: $(db -f 273_TEST_LP_OPEN.sql | line)"
  same "274 + rollback"; fi
# 276 on a copy with one e-mail filled in
db -c "create table if not exists auth.users (id uuid, email text); insert into auth.users values ('00000000-0000-0000-0000-000000000002', 'Test@Example.com'); alter table public.profiles add column if not exists bac_year text;" | grep ERROR
echo "276 without e-mail (must STOP): $(run 276_LP_TEST_ACCOUNT.sql)"
sed 's/TEST-ACCOUNT-EMAIL/test@example.com/' 276_LP_TEST_ACCOUNT.sql > "${TMPDIR:-/tmp}/276.sql"; W=$(cygpath -m "${TMPDIR:-/tmp}/276.sql"); echo "276: $(run "$W")"; echo "276 again: $(run "$W")"
