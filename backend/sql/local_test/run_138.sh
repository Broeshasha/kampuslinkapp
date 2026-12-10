#!/usr/bin/env bash
# LOCAL TEST of 138 (read-only check) on a THROW-AWAY Postgres (never Supabase). bash local_test/run_138.sh <port> [psql]
# Case A: empty database -> every table 'missing', no error.
# Case B: fake lesson tables (status check, unique key), study_modules with a sequence and 3015 taken, streams,
#         links, a trigger and the functions -> all sections filled; the file must change nothing (row counts equal).
set -u
PORT=${1:?port}
P=${2:-"C:/Program Files/PostgreSQL/18/bin/psql.exe"}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q "$@" 2>&1; }
db() { q -d t138 "$@"; }
q -d postgres -c 'drop database if exists t138' -c 'create database t138' | tail -1
echo '== A: empty database'; db -At -v ON_ERROR_STOP=1 -f 138_CHECK_CONTENT_V2_READY.sql | grep -c 'missing'
db -v ON_ERROR_STOP=1 -c "
  create table study_modules (id serial primary key, name text, speciality_id int, created_at timestamptz default now());
  insert into study_modules (id, name, speciality_id) values (3014, 'MATH', 75), (3015, 'TAKEN', 76);
  select setval('study_modules_id_seq', 3015);
  create table learn_lessons (id serial primary key, module_id int, position int, status text
    check (status in ('draft','published','archived')), unique (module_id, position));
  insert into learn_lessons (module_id, position, status) values (3014, 1, 'published'), (3014, 2, 'draft');
  create table learn_cards (id serial primary key, lesson_id int references learn_lessons(id), position int);
  create table module_content_versions (module_id int primary key, version int, cdn_path text);
  create table kl_bac_streams (id serial primary key, code text unique, speciality_id int, position int);
  insert into kl_bac_streams (code, speciality_id, position) values ('SE', 70, 1), ('M', 75, 2), ('MTM', 76, 3);
  create table kl_module_links (module_id int, stream_id int);
  insert into kl_module_links values (3008, 2), (3009, 3), (3001, 1);
  create function trg_bump_module_version() returns trigger language plpgsql as \$f\$ begin return new; end \$f\$;
  create trigger bump after insert on learn_cards for each row execute function trg_bump_module_version();
  create function submit_answer(p int) returns int language sql as \$f\$ select p \$f\$;" | tail -1
echo '== B: filled database'; db -At -v ON_ERROR_STOP=1 -f 138_CHECK_CONTENT_V2_READY.sql > b.out; cat b.out
echo '== checks (each must say OK)'
grep -q 'C 3015|id 3015 taken?|TAKEN' b.out && echo 'OK 3015 taken seen' || echo 'FAIL 3015'
grep -q "B status|learn_lessons|draft: 1, published: 1" b.out && echo 'OK status counts' || echo 'FAIL status'
grep -q "A rule|learn_lessons.learn_lessons_status_check|CHECK" b.out && echo 'OK check rule' || echo 'FAIL check'
grep -q "E function|submit_answer(p integer)|md5 " b.out && echo 'OK fingerprint' || echo 'FAIL fingerprint'
grep -q "E trigger|learn_cards.bump|calls trg_bump_module_version" b.out && echo 'OK trigger' || echo 'FAIL trigger'
grep -q 'D link|-|{"module_id":3008' b.out && ! grep -q '"module_id":3001' b.out && echo 'OK links 3008/3009 only' || echo 'FAIL links'
grep -q "C 3015|sequence public.study_modules_id_seq|3015 (used)" b.out && echo 'OK sequence' || echo 'FAIL sequence'
echo '== nothing changed? (must be: 2 2 0)'
db -At -c "select (select count(*) from learn_lessons), (select count(*) from study_modules),
  (select count(*) from pg_class where relname like '\_v2check%')" | tr '|' ' '
rm -f b.out
