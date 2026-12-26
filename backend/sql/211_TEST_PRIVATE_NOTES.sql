-- 211_TEST_PRIVATE_NOTES.sql - run AFTER 210, before or after 206/207. Changes nothing: it ends with an error on purpose, everything is rolled back.
-- Uses 7 students with a username who have no note, no report and no block.
-- Expected last line: "PRIVATE NOTES TEST: ALL 12 PASSED (rolled back on purpose)".
do $t$
declare
  s uuid[]; adm uuid; r jsonb; r2 jsonb; v_ok int := 0; i int; n int; one jsonb := '[[800, 1100]]'; k text; e text;
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); y uuid; pg uuid; dels int; alerts int; v_day date := (now() at time zone 'UTC')::date;
begin
  if to_regclass('public.kl_private_checks') is null or not exists (select 1 from pg_proc p where p.oid = 'public.note_begin(uuid, text, boolean, jsonb, text, int)'::regprocedure
       and position('social_notes_public' in p.prosrc) > 0) then raise exception 'PRIVATE NOTES TEST: 210 has not run (or was rolled back)'; end if;
  select array_agg(z.id order by z.id) into s from (select p.id from public.profiles p
    where nullif(p.username, '') is not null and not p.is_admin
      and not exists (select 1 from public.kl_notes q where q.owner = p.id)
      and not exists (select 1 from public.kl_reports q where q.reporter = p.id)
      and not exists (select 1 from public.kl_social_standing q where q.user_id = p.id)
      and not exists (select 1 from public.blocked_users q where p.id in (q.blocker_id, q.blocked_id)) order by p.id limit 7) z;
  if coalesce(cardinality(s), 0) < 7 then raise exception 'PRIVATE NOTES TEST: needs 7 free students'; end if;
  select id into adm from public.profiles where is_admin order by id limit 1;
  if adm is null then raise exception 'PRIVATE NOTES TEST: needs one admin account'; end if;
  update public.profiles set created_at = now() - interval '30 days' where id = any(s);
  execute $f$create function pg_temp.act(p uuid, p_guest boolean default false) returns void language plpgsql as
    'begin perform set_config(''request.jwt.claims'', json_build_object(''sub'', p, ''role'', ''authenticated'', ''is_anonymous'', p_guest)::text, true);
           perform set_config(''request.jwt.claim.sub'', p::text, true); end'$f$;
  -- the photos of a draft arrive (test only, without the Worker)
  execute $f$create function pg_temp.up(p uuid, p_note uuid) returns void language plpgsql as
    'declare g record; h text; begin
       for g in select id from public.kl_note_pages where note_id = p_note loop h := encode(sha256(convert_to(g.id::text, ''UTF8'')), ''hex'');
         perform public.media_claim(p, g.id, h, 1000); perform public.media_stored(p, g.id, h); end loop; end'$f$;
  -- the 15-minute round, only the photos of the test students
  execute $f$create function pg_temp.round(p uuid[]) returns jsonb language sql as
    'select coalesce(jsonb_agg(f), ''[]'') from jsonb_array_elements(public.media_check_claim(null, null, 10) -> ''files'') f
      where exists (select 1 from public.kl_note_pages g join public.kl_notes n on n.id = g.note_id where g.id = (f ->> ''id'')::uuid and n.owner = any(p))'$f$;
  update public.app_config set value = '1000000'::jsonb where key = 'social.ai_day_limit';
  update public.kl_photo_check_days set stopped = false;
  update public.kl_photo_checks set next_at = now() + interval '1 day' where state = 'waiting';
  update public.kl_private_checks set next_at = now() + interval '1 day' where state = 'waiting';
  update public.app_config set value = 'true'::jsonb where key = 'social_notes';
  update public.app_config set value = 'false'::jsonb where key in ('social_notes_public', 'social_check_private', 'social_desk');

  -- T1: the rules must still be accepted before the first PRIVATE note
  update public.app_config set value = to_jsonb(public._terms_version() + 1) where key = 'social.terms_version';
  perform pg_temp.act(s[1]);
  if public.note_begin(a, 'svt', false, one) ->> 'error' is distinct from 'terms' then raise exception 'PRIVATE NOTES TEST T1 FAILED'; end if;
  insert into public.kl_social_terms (user_id, version) select q.id, public._terms_version() from unnest(s) q(id) on conflict do nothing;
  v_ok := v_ok + 1;

  -- T2: closed: the server refuses public, for a new note and for an old one, called by a real student role
  execute 'set local role authenticated';
  r := public.note_begin(a, 'svt', true, one); r2 := public.note_begin(a, 'svt', false, one);
  execute 'reset role';
  if r ->> 'error' is distinct from 'public_off' or not (r2 ->> 'ok')::boolean then raise exception 'PRIVATE NOTES TEST T2 FAILED: % %', r, r2; end if;
  if public.note_set_public(a, true) ->> 'error' is distinct from 'public_off' then raise exception 'PRIVATE NOTES TEST T2 FAILED: draft'; end if;
  perform pg_temp.up(s[1], a); r := public.note_publish(a);
  if r is distinct from '{"ok": true, "public": false, "check": "none", "page": null}'::jsonb then raise exception 'PRIVATE NOTES TEST T2 FAILED: %', r; end if;
  if public.note_set_public(a, true) ->> 'error' is distinct from 'public_off' or not (public.note_set_public(a, false) ->> 'ok')::boolean
     or exists (select 1 from public.kl_photo_checks where item_id = a) then raise exception 'PRIVATE NOTES TEST T2 FAILED: live'; end if;
  v_ok := v_ok + 1;

  -- T3: my library works; the photo is mine only, not even for the admin
  r := public.notes_folders(); r2 := public.notes_folder('svt');
  if (r ->> 'total')::int is distinct from 1 or r2 #>> '{notes,0,id}' is distinct from a::text or public.media_read(s[1], jsonb_build_array(jsonb_build_object('k', 'note', 'id', a, 'p', 1))) = '[null]'::jsonb
     or public.media_read(s[2], jsonb_build_array(jsonb_build_object('k', 'note', 'id', a, 'p', 1))) is distinct from '[null]'::jsonb
     or public.media_read(adm, jsonb_build_array(jsonb_build_object('k', 'note', 'id', a, 'p', 1))) is distinct from '[null]'::jsonb then raise exception 'PRIVATE NOTES TEST T3 FAILED: % %', r, r2; end if;
  if public.feed_notes() ->> 'error' is distinct from 'off' or public.notes_home() ->> 'error' is distinct from 'off' then raise exception 'PRIVATE NOTES TEST T3 FAILED: feed'; end if;
  v_ok := v_ok + 1;

  -- T4: a public draft made while it was open is saved private after closing
  update public.app_config set value = 'true'::jsonb where key = 'social_notes_public';
  y := gen_random_uuid(); r := public.note_begin(y, 'maths', true, one); perform pg_temp.up(s[1], y);
  update public.app_config set value = 'false'::jsonb where key = 'social_notes_public';
  r2 := public.note_publish(y);
  if not (r ->> 'ok')::boolean or r2 ->> 'check' is distinct from 'none' or (r2 ->> 'public')::boolean or exists (select 1 from public.kl_photo_checks where item_id = y) then
    raise exception 'PRIVATE NOTES TEST T4 FAILED: % %', r, r2; end if;
  v_ok := v_ok + 1;

  -- T5: open: public works like in 204 (after the full check); closing hides it from the others at once, the owner keeps it; opening shows it again
  update public.app_config set value = 'true'::jsonb where key = 'social_notes_public';
  perform pg_temp.act(s[2]); r := public.note_begin(b, 'svt', true, one); perform pg_temp.up(s[2], b); r := public.note_publish(b);
  if r ->> 'check' is distinct from 'pending' then raise exception 'PRIVATE NOTES TEST T5 FAILED: %', r; end if;
  r := public.media_check_claim(s[2], b, 10);
  if jsonb_array_length(r -> 'files') is distinct from 1 or r #> '{files,0}' ? 'only' then raise exception 'PRIVATE NOTES TEST T5 FAILED: claim'; end if;
  perform public.media_check_done(jsonb_build_array(jsonb_build_object('id', r #>> '{files,0,id}', 'nudity', false, 'face', false, 'personal_info', false, 'unsure', false, 'neurons', 5)));
  perform pg_temp.act(s[3]);
  if not (public.note_open(b) ->> 'ok')::boolean then raise exception 'PRIVATE NOTES TEST T5 FAILED: open'; end if;
  update public.app_config set value = 'false'::jsonb where key = 'social_notes_public';
  if public.note_open(b) ->> 'error' is distinct from 'not_found' or public.react_item('note', b, 'fire') ->> 'error' is distinct from 'not_found'
     or public.media_read(s[3], jsonb_build_array(jsonb_build_object('k', 'note', 'id', b, 'p', 1))) is distinct from '[null]'::jsonb then raise exception 'PRIVATE NOTES TEST T5 FAILED: closed'; end if;
  perform pg_temp.act(s[2]);
  if not (public.note_open(b) ->> 'ok')::boolean then raise exception 'PRIVATE NOTES TEST T5 FAILED: owner'; end if;
  update public.app_config set value = 'true'::jsonb where key = 'social_notes_public';
  perform pg_temp.act(s[3]);
  if not (public.note_open(b) ->> 'ok')::boolean then raise exception 'PRIVATE NOTES TEST T5 FAILED: open again'; end if;
  v_ok := v_ok + 1;

  -- T6: reports of accounts younger than 3 days (and of guests) never hide a note; they are stored and the admin sees them
  update public.profiles set created_at = now() - interval '2 days 23 hours' where id in (s[3], s[4], s[5]);
  foreach y in array array[s[3], s[4], s[5]] loop perform pg_temp.act(y); r := public.report_item('note', b, 'face');
    if not (r ->> 'ok')::boolean then raise exception 'PRIVATE NOTES TEST T6 FAILED: %', r; end if; end loop;
  perform pg_temp.act(s[6], true);
  if public.report_item('note', b, 'face') ->> 'error' is distinct from 'guest' then raise exception 'PRIVATE NOTES TEST T6 FAILED: guest'; end if;
  select count(*) into alerts from public.kl_social_alerts where item_id = b;
  if (select count(*) from public.kl_reports where item_id = b) <> 3 or (select state from public.kl_notes where id = b) is distinct from 'live' or alerts <> 0 then
    raise exception 'PRIVATE NOTES TEST T6 FAILED: hidden by new accounts'; end if;
  perform pg_temp.act(adm); r := public.admin_reports_list();
  if not exists (select 1 from jsonb_array_elements(r -> 'items') q where q ->> 'id' = b::text and (q ->> 'reports')::int = 3) then raise exception 'PRIVATE NOTES TEST T6 FAILED: list'; end if;
  v_ok := v_ok + 1;

  -- T7: they do not count later either (their age at the moment of the report decides); 3 older accounts hide it
  update public.profiles set created_at = now() - interval '30 days' where id in (s[6], s[7], s[1]);
  foreach y in array array[s[6], s[7]] loop perform pg_temp.act(y); perform public.report_item('note', b, 'name'); end loop;
  if (select state from public.kl_notes where id = b) is distinct from 'live' then raise exception 'PRIVATE NOTES TEST T7 FAILED: 2 of 3'; end if;
  perform pg_temp.act(s[1]); perform public.report_item('note', b, 'name');
  if (select state from public.kl_notes where id = b) is distinct from 'hidden' or (select max(reports) from public.kl_social_alerts where item_id = b) is distinct from 3 then
    raise exception 'PRIVATE NOTES TEST T7 FAILED: third'; end if;
  v_ok := v_ok + 1;
  update public.app_config set value = 'false'::jsonb where key = 'social_notes_public';

  update public.profiles set created_at = now() - interval '30 days' where id = s[4];

  -- T8: the check of private photos is OFF: nothing private is asked, nothing is written
  r := pg_temp.round(s);
  if r <> '[]'::jsonb or exists (select 1 from public.kl_private_checks where owner = any(s)) then raise exception 'PRIVATE NOTES TEST T8 FAILED: %', r; end if;
  if has_table_privilege('authenticated', 'public.kl_private_checks', 'select, insert, update, delete') or has_table_privilege('anon', 'public.kl_private_checks', 'select')
     or has_function_privilege('authenticated', 'public.media_check_claim(uuid, uuid, int)', 'execute') then raise exception 'PRIVATE NOTES TEST T8 FAILED: rights'; end if;
  v_ok := v_ok + 1;

  -- T9: ON (here only for test students): 5 private photos are asked, each once and only about nudity
  update public.app_config set value = jsonb_build_array(s[4]::text) where key = 'social_check_private';
  perform pg_temp.act(s[4]); y := gen_random_uuid(); perform public.note_begin(y, 'svt', false, '[[8, 8], [8, 8], [8, 8], [8, 8], [8, 8]]'); perform pg_temp.up(s[4], y); perform public.note_publish(y);
  r := pg_temp.round(s); r2 := pg_temp.round(s);
  if jsonb_array_length(r) <> 5 or exists (select 1 from jsonb_array_elements(r) q where q ->> 'only' is distinct from 'nudity' or q ->> 'key' not like 'social/notes/%') or r2 <> '[]'::jsonb
     or exists (select 1 from public.kl_private_checks where owner = s[1]) then raise exception 'PRIVATE NOTES TEST T9 FAILED: % %', r, r2; end if;
  v_ok := v_ok + 1;

  -- T10: clean, nudity, unsure, half an answer, no answer. A flagged photo stays with the student: nothing hidden, sent or deleted
  select count(*) into dels from public.kl_media_deletes; select count(*) into alerts from public.kl_social_alerts;
  perform public.media_check_done(jsonb_build_array(
    jsonb_build_object('id', r #>> '{0,id}', 'only', 'nudity', 'nudity', false, 'unsure', false, 'neurons', 5),
    jsonb_build_object('id', r #>> '{1,id}', 'only', 'nudity', 'nudity', true, 'unsure', false, 'neurons', 5),
    jsonb_build_object('id', r #>> '{2,id}', 'only', 'nudity', 'nudity', false, 'unsure', true, 'neurons', 5),
    jsonb_build_object('id', r #>> '{3,id}', 'only', 'nudity', 'nudity', false, 'neurons', 5),
    jsonb_build_object('id', r #>> '{4,id}', 'only', 'nudity', 'error', 'failed')));
  select string_agg(q.state || ':' || coalesce(array_to_string(q.why, ','), '-'), ' ' order by x.ord) into e
    from jsonb_array_elements(r) with ordinality x(v, ord) join public.kl_private_checks q on q.id = (x.v ->> 'id')::uuid;
  if e is distinct from 'clean:- flagged:nudity flagged:unsure flagged:unsure waiting:-' then raise exception 'PRIVATE NOTES TEST T10 FAILED: %', e; end if;
  r2 := public.note_open(y);
  if not (r2 ->> 'ok')::boolean or r2 #>> '{note,check}' is distinct from 'none' or r2::text ~ 'nudity|flagged' or (select state from public.kl_notes where id = y) is distinct from 'live'
     or (select count(*) from jsonb_array_elements(public.media_read(s[4], (select jsonb_agg(jsonb_build_object('k', 'note', 'id', y, 'p', q)) from generate_series(1, 5) q))) f where f <> 'null'::jsonb) <> 5
     or (select count(*) from public.kl_media_deletes) <> dels or (select count(*) from public.kl_social_alerts) <> alerts then raise exception 'PRIVATE NOTES TEST T10 FAILED: touched'; end if;
  r2 := public.media_check_report() -> 'private';
  if (r2 ->> 'nudity')::int < 1 or (r2 ->> 'unsure')::int < 2 or (r2 ->> 'waiting')::int < 1 then raise exception 'PRIVATE NOTES TEST T10 FAILED: report %', r2; end if;
  v_ok := v_ok + 1;

  -- T11: an answer about nudity only is NEVER the full check. All pages "clean" for nudity: public still waits for the four questions
  y := gen_random_uuid(); perform public.note_begin(y, 'maths', false, one); perform pg_temp.up(s[4], y); perform public.note_publish(y);
  r := pg_temp.round(s); select id into pg from public.kl_note_pages where note_id = y;
  perform public.media_check_done(jsonb_build_array(jsonb_build_object('id', pg, 'only', 'nudity', 'nudity', false, 'unsure', false, 'neurons', 5)));
  if (select state from public.kl_private_checks where id = pg) is distinct from 'clean' then raise exception 'PRIVATE NOTES TEST T11 FAILED: private'; end if;
  update public.app_config set value = 'true'::jsonb where key = 'social_notes_public';
  r := public.note_set_public(y, true);
  if r ->> 'check' is distinct from 'pending' or (r ->> 'public')::boolean then raise exception 'PRIVATE NOTES TEST T11 FAILED: %', r; end if;
  r2 := public.media_check_claim(s[4], y, 10);
  perform public.media_check_done(jsonb_build_array(jsonb_build_object('id', pg, 'only', 'nudity', 'nudity', false, 'unsure', false, 'neurons', 5)));
  if (select is_public from public.kl_notes where id = y) or r2 #> '{files,0}' ? 'only' then raise exception 'PRIVATE NOTES TEST T11 FAILED: public without the full check'; end if;
  perform public.media_check_done(jsonb_build_array(jsonb_build_object('id', pg, 'nudity', false, 'face', false, 'personal_info', false, 'unsure', false, 'neurons', 5)));
  if not (select is_public from public.kl_notes where id = y) then raise exception 'PRIVATE NOTES TEST T11 FAILED: full check'; end if;
  update public.app_config set value = 'false'::jsonb where key = 'social_notes_public';
  v_ok := v_ok + 1;

  -- T12: a deleted note is not asked any more; the limit of the day holds; a deleted page takes its answer with it
  y := gen_random_uuid(); perform public.note_begin(y, 'english', false, one); perform pg_temp.up(s[4], y); perform public.note_publish(y);
  select id into pg from public.kl_note_pages where note_id = y;
  update public.app_config set value = '0'::jsonb where key = 'social.ai_day_limit';
  if pg_temp.round(s) <> '[]'::jsonb then raise exception 'PRIVATE NOTES TEST T12 FAILED: limit'; end if;
  -- while something public is open, private photos stop at half of the day: 60 of 100 used = none; closed = asked
  update public.app_config set value = '100'::jsonb where key = 'social.ai_day_limit';
  update public.kl_photo_check_days set neurons = 60 where day = v_day;
  update public.app_config set value = 'true'::jsonb where key = 'social_notes_public';
  if pg_temp.round(s) <> '[]'::jsonb then raise exception 'PRIVATE NOTES TEST T12 FAILED: half'; end if;
  update public.app_config set value = 'false'::jsonb where key = 'social_notes_public';
  if not exists (select 1 from jsonb_array_elements(pg_temp.round(s)) q where q ->> 'id' = pg::text) then raise exception 'PRIVATE NOTES TEST T12 FAILED: rest'; end if;
  update public.kl_private_checks set next_at = now() where id = pg;
  update public.app_config set value = '1000000'::jsonb where key = 'social.ai_day_limit';
  insert into public.kl_private_checks (id, item_id, owner) values (pg, y, s[4]) on conflict do nothing;
  perform public.note_delete(y);
  r := pg_temp.round(s);          -- own statement: the next one must see the change
  if exists (select 1 from jsonb_array_elements(r) q where q ->> 'id' = pg::text) or (select state from public.kl_private_checks where id = pg) is distinct from 'stopped' then
    raise exception 'PRIVATE NOTES TEST T12 FAILED: deleted'; end if;
  if not exists (select 1 from pg_constraint where conrelid = 'public.kl_private_checks'::regclass and contype = 'f' and confdeltype = 'c' and confrelid = 'public.kl_note_pages'::regclass) then
    raise exception 'PRIVATE NOTES TEST T12 FAILED: cascade'; end if;
  v_ok := v_ok + 1;
  raise exception 'PRIVATE NOTES TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
