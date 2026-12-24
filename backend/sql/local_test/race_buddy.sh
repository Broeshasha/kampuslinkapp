#!/usr/bin/env bash
# LOCAL ONLY: 8 students accept 8 different codes of ONE student at the same moment (max 3 may win), and 6 students
# race for ONE code (1 may win). Run after run_social.sh. bash local_test/race_buddy.sh <port>
P="C:/Program Files/PostgreSQL/18/bin/psql.exe"; PORT=${1:?port}
q() { "$P" -p "$PORT" -U postgres -h localhost -X -q -At -d tsoc "$@" 2>&1; }
id() { printf '00000000-0000-0000-0000-0000000000%02d' "$1"; }
q -c "update app_config set value='true' where key='social_buddy'; update kl_buddy_pairs set ended_at=now(), end_reason='left' where ended_at is null; update kl_buddy_tries set n=0;" 
L=(A B C D E F G H); TAG=$(q -c "select string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ', 1+floor(random()*24)::int, 1), '') from generate_series(1,5)")
for i in 0 1 2 3 4 5 6 7; do q -c "insert into kl_buddy_invites(code,owner,day,expires_at) values ('FH-$TAG${L[$i]}','$(id 1)','2020-01-01',now()+interval '1 hour')"; done
acc() { q -c "select set_config('request.jwt.claims','{\"sub\":\"$(id $1)\"}',false); select set_config('request.jwt.claim.sub','$(id $1)',false); select public.buddy_accept('$2')" | tail -1; }
for i in 0 1 2 3 4 5 6 7; do acc $((i+2)) "FH-$TAG${L[$i]}" & done | sort | cut -c1-40 | uniq -c; wait
echo "active pairs of student 1 (must be 3): $(q -c "select count(*) from kl_buddy_pairs where ended_at is null and '$(id 1)' in (user_a,user_b)")"
q -c "insert into kl_buddy_invites(code,owner,day,expires_at) values ('FH-${TAG}Z','$(id 14)','2020-01-01',now()+interval '1 hour')"
for i in 8 9 10 11 12 13; do acc $i "FH-${TAG}Z" & done | sort | cut -c1-40 | uniq -c; wait
echo "pairs made from one code (must be 1): $(q -c "select count(*) from kl_buddy_pairs where ended_at is null and '$(id 14)' in (user_a,user_b)")"
