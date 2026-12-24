-- 205_TEST_NOTES.sql - run AFTER 204 (any time of day). Changes nothing: it ends with an error on purpose, so every test
-- note, follow, reaction and report is rolled back. Uses 6 students with a username, no phone, no block and no buddy.
-- Expected last line: "NOTES TEST: ALL 25 PASSED (rolled back on purpose)".
do $t$
declare
  s uuid[]; adm uuid; u text[]; r jsonb; r2 jsonb; v_ok int := 0; i int; n int; k text; t text; x jsonb; nx jsonb; seen text[] := '{}';
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid(); y uuid; pg uuid; pg2 uuid;
  h1 text := repeat('a1', 32); h2 text := repeat('b2', 32); d date := (now() at time zone 'Africa/Algiers')::date;
  ok_min int; day_at timestamptz; two jsonb := '[[800, 1100], [900, 1280]]'; one jsonb := '[[800, 1100]]';
begin
  if to_regprocedure('public.note_publish(uuid)') is null or not has_function_privilege('authenticated', 'public.note_publish(uuid)', 'execute') then
    raise exception 'NOTES TEST: 204 has not run (or was rolled back)'; end if;
  select array_agg(z.id order by z.id), array_agg(z.username order by z.id) into s, u from (select p.id, p.username from public.profiles p
    where nullif(p.username, '') is not null and not p.is_admin
      and not exists (select 1 from public.kl_notes q where q.owner = p.id)
      and not exists (select 1 from public.kl_follows q where p.id in (q.follower, q.followee))
      and not exists (select 1 from public.kl_reports q where q.reporter = p.id)
      and not exists (select 1 from public.kl_social_standing q where q.user_id = p.id)
      and not exists (select 1 from public.kl_social_prefs q where q.user_id = p.id)
      and not exists (select 1 from public.kl_notif_sends q where q.user_id = p.id)
      and not exists (select 1 from public.push_tokens q where q.user_id = p.id)
      and not exists (select 1 from public.kl_buddy_pairs q where p.id in (q.user_a, q.user_b))
      and not exists (select 1 from public.blocked_users q where p.id in (q.blocker_id, q.blocked_id))
    order by p.id limit 6) z;
  if coalesce(cardinality(s), 0) < 6 then raise exception 'NOTES TEST: needs 6 free students with a username'; end if;
  -- the real admin account is only used to read (is_admin itself is never changed: production protects it)
  select id into adm from public.profiles where is_admin order by id limit 1;
  if adm is null then raise exception 'NOTES TEST: needs one admin account'; end if;
  update public.profiles set created_at = now() - interval '30 days' where id = any(s);
  -- these students accepted the rules (T25 tests the refusal)
  insert into public.kl_social_terms (user_id, version) select q.id, public._terms_version() from unnest(s) q(id) on conflict do nothing;
  execute $f$create function pg_temp.act(p uuid, p_guest boolean default false) returns void language plpgsql as
    'begin perform set_config(''request.jwt.claims'', case when p is null then '''' else json_build_object(''sub'', p, ''role'', ''authenticated'', ''is_anonymous'', p_guest)::text end, true);
           perform set_config(''request.jwt.claim.sub'', coalesce(p::text, ''''), true); end'$f$;
  -- a finished note without the Worker (test only)
  execute $f$create function pg_temp.mk(p uuid, p_note uuid, p_subject text, p_public boolean, p_pages jsonb, p_no int) returns text language plpgsql as
    'declare r jsonb; g record; h text; begin
       perform pg_temp.act(p); r := public.note_begin(p_note, p_subject, p_public, p_pages, ''Chapitre test'', p_no, true);
       if not (r ->> ''ok'')::boolean then return r ->> ''error''; end if;
       for g in select id from public.kl_note_pages where note_id = p_note loop
         h := encode(sha256(convert_to(g.id::text, ''UTF8'')), ''hex'');
         perform public.media_claim(p, g.id, h, 1000); perform public.media_stored(p, g.id, h); end loop;
       return coalesce(public.note_publish(p_note) ->> ''error'', ''ok''); end'$f$;

  -- T1: switches off = every function answers "off"
  update public.app_config set value = 'false'::jsonb where key in ('social_notes', 'social_follow', 'show_follower_count', 'social_desk');
  perform pg_temp.act(s[1]);
  if public.note_begin(a, 'svt', false, one) ->> 'error' <> 'off' or public.feed_notes() ->> 'error' <> 'off' or public.notes_home() ->> 'error' <> 'off'
     or public.notes_folders() ->> 'error' <> 'off' or public.profile_public(u[2]) ->> 'error' <> 'off' or public.follow_user(u[2]) ->> 'error' <> 'off'
     or public.react_item('note', a, 'fire') ->> 'error' <> 'off' or public.report_item('note', a, 'face') ->> 'error' <> 'off'
     or public.media_claim(s[1], a, h1, 10) ->> 'error' <> 'off' then raise exception 'NOTES TEST T1 FAILED: off'; end if;
  update public.app_config set value = 'true'::jsonb where key in ('social_notes', 'social_follow');
  perform pg_temp.act(null);
  if public.feed_notes() ->> 'error' <> 'signed_out' then raise exception 'NOTES TEST T1 FAILED: signed out'; end if;
  v_ok := v_ok + 1;

  -- T2: nobody reads a table directly, and students cannot call the Worker functions
  foreach k in array array['kl_notes', 'kl_note_pages', 'kl_follows', 'kl_reactions', 'kl_reports', 'kl_social_standing', 'kl_media_bans', 'kl_media_deletes', 'kl_social_alerts', 'kl_social_terms'] loop
    if has_table_privilege('authenticated', 'public.' || k, 'select, insert, update, delete') or has_table_privilege('anon', 'public.' || k, 'select') then
      raise exception 'NOTES TEST T2 FAILED: %', k; end if;
  end loop;
  foreach k in array array['media_claim(uuid, uuid, text, int)', 'media_stored(uuid, uuid, text)', 'media_read(uuid, jsonb)', 'media_delete_due(int)',
      'media_deleted(bigint[])', 'social_alerts_due()', 'social_alert_done(bigint[], boolean)', '_note_card(public.kl_notes, uuid)', '_item_remove(text, uuid)'] loop
    if has_function_privilege('authenticated', 'public.' || k, 'execute') then raise exception 'NOTES TEST T2 FAILED: %', k; end if;
  end loop;
  v_ok := v_ok + 1;

  -- T3: public or private must be chosen; bad pages, sizes, subjects and links in the chapter are refused
  perform pg_temp.act(s[1]);
  if public.note_begin(a, 'svt', null, one) ->> 'error' <> 'bad_input' or public.note_begin(a, 'svt', true, '[]') ->> 'error' <> 'bad_pages'
     or public.note_begin(a, 'svt', true, (select jsonb_agg('[1, 1]'::jsonb) from generate_series(1, 11))) ->> 'error' <> 'bad_pages'
     or public.note_begin(a, 'svt', true, '[[800, 5000]]') ->> 'error' <> 'bad_input' or public.note_begin(a, 'svt', true, '[["x", 1]]') ->> 'error' <> 'bad_input'
     or public.note_begin(a, 'football', true, one) ->> 'error' <> 'bad_input'
     or public.note_begin(a, 'svt', true, one, 'appelle 0555123456') ->> 'error' <> 'bad_input' then raise exception 'NOTES TEST T3 FAILED'; end if;
  begin
    insert into public.kl_notes (id, owner, subject, pages) values (gen_random_uuid(), s[1], 'svt', 1);
    raise exception 'NOTES TEST T3 FAILED: is_public has a default';
  exception when not_null_violation then null; end;
  v_ok := v_ok + 1;

  -- T4: who may post in public: not a guest, not a new account, not without the phone checks. Private stays possible.
  perform pg_temp.act(s[1], true);
  if public.note_begin(a, 'svt', true, one, null, null, true) ->> 'error' <> 'guest' or not (public.note_begin(gen_random_uuid(), 'svt', false, one) ->> 'ok')::boolean then
    raise exception 'NOTES TEST T4 FAILED: guest'; end if;
  perform pg_temp.act(s[1]);
  update public.profiles set created_at = now() - interval '2 days' where id = s[1];
  if public.note_begin(a, 'svt', true, one, null, null, true) ->> 'error' <> 'new_account' then raise exception 'NOTES TEST T4 FAILED: new account'; end if;
  update public.profiles set created_at = now() - interval '4 days' where id = s[1];
  if public.note_begin(a, 'svt', true, one) ->> 'error' <> 'not_checked' then raise exception 'NOTES TEST T4 FAILED: not checked'; end if;
  v_ok := v_ok + 1;

  -- T5: a real student (role authenticated) starts a 2-page note; the same call again gives the same uploads; no file key
  set local role authenticated;
  r := public.note_begin(a, 'svt', true, two, 'Les enzymes', 3, true); r2 := public.note_begin(a, 'svt', true, two, 'Les enzymes', 3, true);
  t := public.note_publish(a) ->> 'error';
  reset role;
  if not (r ->> 'ok')::boolean or r <> r2 or jsonb_array_length(r -> 'uploads') <> 2 or r::text like '%notes/%' or t <> 'pages_missing' then
    raise exception 'NOTES TEST T5 FAILED: % % %', r, r2, t; end if;
  pg := (r #>> '{uploads,0,id}')::uuid; pg2 := (r #>> '{uploads,1,id}')::uuid;
  perform pg_temp.act(s[2]);
  if public.note_begin(a, 'svt', false, two) ->> 'error' <> 'bad_id' then raise exception 'NOTES TEST T5 FAILED: id of another'; end if;
  v_ok := v_ok + 1;

  -- T6: an upload id works once, for its owner only; a failed upload can be tried again before "stored"
  if public.media_claim(s[2], pg, h1, 1000) ->> 'error' <> 'not_found' or public.media_claim(s[1], pg, 'xx', 1000) ->> 'error' <> 'bad_input'
     or public.media_claim(s[1], pg, h1, 900000) ->> 'error' <> 'bad_input' then raise exception 'NOTES TEST T6 FAILED: refused'; end if;
  r := public.media_claim(s[1], pg, h2, 1000); r := public.media_claim(s[1], pg, h1, 1000);
  if r ->> 'key' not like 'social/notes/' || s[1] || '/%.jpg' or (public.media_stored(s[1], pg, h2) ->> 'ok')::boolean or (public.media_stored(s[2], pg, h1) ->> 'ok')::boolean
     or not (public.media_stored(s[1], pg, h1) ->> 'ok')::boolean or public.media_claim(s[1], pg, h2, 1000) ->> 'error' <> 'used' then
    raise exception 'NOTES TEST T6 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T7: a draft is seen by nobody (also not by the owner); it goes live with the last page
  x := jsonb_build_array(jsonb_build_object('k', 'note', 'id', a, 'p', 1), jsonb_build_object('k', 'note', 'id', a, 'p', 2), jsonb_build_object('k', 'note', 'id', a, 'p', 3), '"rubbish"'::jsonb);
  if public.media_read(s[2], x) <> '[null, null, null, null]'::jsonb then raise exception 'NOTES TEST T7 FAILED: draft'; end if;
  perform public.media_claim(s[1], pg2, h2, 1000); perform public.media_stored(s[1], pg2, h2);
  perform pg_temp.act(s[1]);
  if not (public.note_publish(a) ->> 'ok')::boolean or not (public.note_publish(a) ->> 'ok')::boolean then raise exception 'NOTES TEST T7 FAILED: publish'; end if;
  r := public.media_read(s[2], x);
  if jsonb_typeof(r -> 0) <> 'string' or jsonb_typeof(r -> 1) <> 'string' or r -> 0 = r -> 1 or jsonb_typeof(r -> 2) <> 'null' or jsonb_typeof(r -> 3) <> 'null' then
    raise exception 'NOTES TEST T7 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T8: PRIVATE = the owner only: not another student, not a follower, not a buddy, not the admin, in every function
  if pg_temp.mk(s[1], b, 'svt', false, two, 1) <> 'ok' then raise exception 'NOTES TEST T8 FAILED: private note'; end if;
  insert into public.kl_follows (follower, followee) values (s[2], s[1]);
  insert into public.kl_buddy_pairs (user_a, user_b, first_day) values (least(s[1], s[2]), greatest(s[1], s[2]), d);
  x := jsonb_build_array(jsonb_build_object('k', 'note', 'id', b, 'p', 1));
  perform pg_temp.act(s[2]);
  if public.media_read(s[2], x) <> '[null]'::jsonb or public.media_read(s[3], x) <> '[null]'::jsonb or public.media_read(null, x) <> '[]'::jsonb
     or public.note_open(b) ->> 'error' <> 'not_found' or public.feed_notes()::text like '%' || b || '%' or public.notes_folder('svt', u[1])::text like '%' || b || '%'
     or public.notes_folder('svt', u[1], 'private')::text like '%' || b || '%' or public.react_item('note', b, 'fire') ->> 'error' <> 'not_found'
     or public.report_item('note', b, 'face') ->> 'error' <> 'not_found'
     or (public.profile_public(u[1]) ->> 'notes')::int <> 1 then raise exception 'NOTES TEST T8 FAILED: a private note leaks'; end if;
  if jsonb_typeof(public.media_read(s[1], x) -> 0) <> 'string' then raise exception 'NOTES TEST T8 FAILED: owner'; end if;
  perform pg_temp.act(adm);
  if public.media_read(adm, x) <> '[null]'::jsonb or public.admin_reports_list()::text like '%' || b || '%'
     or public.admin_report_resolve('note', b, 'remove') ->> 'error' <> 'not_found' then raise exception 'NOTES TEST T8 FAILED: the admin sees a private note'; end if;
  perform pg_temp.act(s[1]);
  if not (public.note_open(b) ->> 'ok')::boolean or jsonb_array_length(public.notes_folder('svt') -> 'notes') <> 2
     or jsonb_array_length(public.notes_folder('svt', null, 'private') -> 'notes') <> 1 then raise exception 'NOTES TEST T8 FAILED: owner list'; end if;
  update public.kl_follows set ended_at = now() where follower = s[2];
  v_ok := v_ok + 1;

  -- T9: public -> private hides it at once; private -> public works; the library counts are right
  perform pg_temp.act(s[1]);
  perform public.note_set_public(a, false);
  if public.media_read(s[2], jsonb_build_array(jsonb_build_object('k', 'note', 'id', a, 'p', 1))) <> '[null]'::jsonb then raise exception 'NOTES TEST T9 FAILED: still public'; end if;
  r := public.notes_folders();
  if (r ->> 'total')::int <> 2 or r #>> '{folders,0,private}' <> '2' then raise exception 'NOTES TEST T9 FAILED: %', r; end if;
  r := public.note_set_public(a, true);           -- own statement: the next one must see the change
  if not (r ->> 'ok')::boolean or jsonb_array_length(public.notes_folders('public') -> 'folders') <> 1 then raise exception 'NOTES TEST T9 FAILED: back'; end if;
  perform pg_temp.act(s[2]);
  if public.note_set_public(a, false) ->> 'error' <> 'not_found' or public.note_delete(a) ->> 'error' <> 'not_found' then raise exception 'NOTES TEST T9 FAILED: another student'; end if;
  v_ok := v_ok + 1;

  -- T10: a note made without the checks (Android 7) can never go public
  perform pg_temp.act(s[1]);
  y := gen_random_uuid(); perform public.note_begin(y, 'maths', false, one);
  update public.kl_note_pages set state = 'stored' where note_id = y; perform public.note_publish(y);
  if public.note_set_public(y, true) ->> 'error' <> 'not_checked' then raise exception 'NOTES TEST T10 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T11: the feed: followed first, then my stream, then the others; never mine; no id of a student, no key
  update public.profiles set speciality_id = (select min(speciality_id) from public.kl_bac_streams) where id in (s[1], s[2], s[3], s[4]);
  update public.profiles set speciality_id = (select max(speciality_id) from public.kl_bac_streams) where id = s[5];
  update public.kl_notes set published_at = now() - interval '3 days' where id = a;
  if pg_temp.mk(s[3], c, 'svt', true, one, 2) <> 'ok' then raise exception 'NOTES TEST T11 FAILED: note'; end if;
  y := gen_random_uuid();
  if pg_temp.mk(s[5], y, 'maths', true, one, 2) <> 'ok' then raise exception 'NOTES TEST T11 FAILED: note'; end if;
  perform pg_temp.act(s[2]);
  if not (public.follow_user(u[1]) ->> 'following')::boolean then raise exception 'NOTES TEST T11 FAILED: follow'; end if;
  r := public.feed_notes();
  select array_agg(e ->> 'id' order by o) into seen from jsonb_array_elements(r -> 'notes') with ordinality z(e, o) where e ->> 'id' in (a::text, c::text, y::text);
  if r #>> '{notes,0,id}' <> a::text or seen[1:2] <> array[a::text, c::text]
     or r::text like '%' || s[1] || '%' or r::text like '%.jpg%' then raise exception 'NOTES TEST T11 FAILED: %', r; end if;
  r := public.feed_notes('following');
  if jsonb_array_length(r -> 'notes') <> 1 or public.feed_notes('stream')::text like '%' || y || '%' or public.feed_notes('all', 'maths')::text like '%' || a || '%' then
    raise exception 'NOTES TEST T11 FAILED: filters'; end if;
  perform pg_temp.act(s[1]);
  if public.feed_notes()::text like '%' || a || '%' then raise exception 'NOTES TEST T11 FAILED: mine'; end if;
  v_ok := v_ok + 1;

  -- T12: pages of 10, nothing twice, nothing lost
  for i in 1..9 loop if pg_temp.mk(s[3], gen_random_uuid(), 'physics', true, one, i) <> 'ok' then raise exception 'NOTES TEST T12 FAILED: make %', i; end if; end loop;
  if pg_temp.mk(s[3], gen_random_uuid(), 'physics', true, one, 1) <> 'daily_limit' or pg_temp.mk(s[3], gen_random_uuid(), 'physics', false, one, 1) <> 'ok' then
    raise exception 'NOTES TEST T12 FAILED: 10 public notes a day'; end if;
  for i in 1..5 loop if pg_temp.mk(s[4], gen_random_uuid(), 'physics', true, one, i) <> 'ok' then raise exception 'NOTES TEST T12 FAILED: make %', i; end if; end loop;
  perform pg_temp.act(s[2]); seen := '{}'; nx := null;
  for i in 1..200 loop
    r := public.feed_notes('all', 'physics', nx);
    if jsonb_array_length(r -> 'notes') > 10 then raise exception 'NOTES TEST T12 FAILED: page size'; end if;
    select seen || coalesce(array_agg(e ->> 'id'), '{}') into seen from jsonb_array_elements(r -> 'notes') e;
    nx := r -> 'next'; exit when jsonb_typeof(nx) = 'null';
  end loop;
  select count(*) into n from public.kl_notes where owner in (s[3], s[4]) and subject = 'physics' and is_public and state = 'live';
  if n <> 14 or (select count(distinct z) from unnest(seen) z) <> cardinality(seen)
     or (select count(*) from unnest(seen) z join public.kl_notes q on q.id = z::uuid where q.owner in (s[3], s[4])) <> 14 then raise exception 'NOTES TEST T12 FAILED: % of 14', cardinality(seen); end if;
  if public.feed_notes('all', null, '{"t": "x"}') ->> 'error' <> 'bad_input' then raise exception 'NOTES TEST T12 FAILED: cursor'; end if;
  v_ok := v_ok + 1;

  -- T13: Home shelf (3 subjects of my stream) and a folder by chapter
  r := public.notes_home();
  if jsonb_array_length(r -> 'folders') not between 1 and 3 or not exists (select 1 from jsonb_array_elements(r -> 'folders') e where e ->> 'subject' = 'physics' and (e ->> 'n')::int >= 14) then
    raise exception 'NOTES TEST T13 FAILED: %', r; end if;
  select array_agg(e ->> 'chapter_no' order by o) into seen from jsonb_array_elements(public.notes_folder('physics', u[3]) -> 'notes') with ordinality z(e, o);
  if array_to_string(seen, ',') <> '1,2,3,4,5,6,7,8,9' then raise exception 'NOTES TEST T13 FAILED: order'; end if;
  v_ok := v_ok + 1;

  -- T14: a profile: no id, no wilaya, no list; followers only with the switch; a student with nothing public has no page
  r := public.profile_public(upper(u[3]));
  if not (r ->> 'ok')::boolean or r ? 'followers' or r::text like '%' || s[3] || '%' or r::text ilike '%wilaya%' or not (r ->> 'can_follow')::boolean
     or public.profile_public(u[6]) ->> 'error' <> 'not_found' or public.profile_public('zz_nobody_zz') ->> 'error' <> 'not_found'
     or public.follow_user(u[6]) ->> 'error' <> 'not_found' then raise exception 'NOTES TEST T14 FAILED: %', r; end if;
  update public.app_config set value = 'true'::jsonb where key = 'show_follower_count';
  if (public.profile_public(u[1]) ->> 'followers')::int <> 1 then raise exception 'NOTES TEST T14 FAILED: count'; end if;
  v_ok := v_ok + 1;

  -- T15: follow rules: not myself, not a guest; unfollow and follow again = one row
  if public.follow_user(u[2]) ->> 'error' <> 'self' then raise exception 'NOTES TEST T15 FAILED: self'; end if;
  perform public.follow_user(u[1], false); perform public.follow_user(u[1]);
  if (select count(*) from public.kl_follows where follower = s[2] and followee = s[1]) <> 1 then raise exception 'NOTES TEST T15 FAILED: rows'; end if;
  perform pg_temp.act(s[2], true);
  if public.follow_user(u[3]) ->> 'error' <> 'guest' or public.react_item('note', a, 'fire') ->> 'error' <> 'guest' or public.report_item('note', a, 'face') ->> 'error' <> 'guest'
     or not (public.feed_notes() ->> 'ok')::boolean then raise exception 'NOTES TEST T15 FAILED: guest'; end if;
  v_ok := v_ok + 1;

  -- T16: one reaction per student: change and take back; not on my own note; the owner sees numbers, no names
  perform pg_temp.act(s[2]);
  perform public.react_item('note', a, 'fire'); perform public.react_item('note', a, 'courage');
  perform pg_temp.act(s[3]); perform public.react_item('note', a, 'heart'); perform public.react_item('note', a, null);
  perform pg_temp.act(s[4]); perform public.react_item('note', a, 'heart');
  if public.react_item('note', a, 'poop') ->> 'error' <> 'bad_input' or public.react_item('chat', a, 'fire') ->> 'error' <> 'not_found' then raise exception 'NOTES TEST T16 FAILED: input'; end if;
  perform pg_temp.act(s[1]);
  r := public.note_open(a) -> 'note';
  if (r ->> 'heart')::int <> 1 or (r ->> 'fire')::int <> 0 or (r ->> 'courage')::int <> 1 or public.react_item('note', a, 'fire') ->> 'error' <> 'self'
     or r::text like '%' || u[2] || '%' then raise exception 'NOTES TEST T16 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T17: reaction alert: opt-in, one bundle (2 students), no name, then nothing for 2 hours
  select min(g) into ok_min from generate_series(8 * 60, 18 * 60) g where not public._social_quiet(d + make_interval(mins => g));
  if ok_min is null then raise exception 'NOTES TEST: no allowed minute today?'; end if;
  day_at := (d + make_interval(mins => ok_min)) at time zone 'Africa/Algiers';
  update public.app_config set value = '23'::jsonb where key = 'social_min_build';
  update public.app_config set value = value || '{"mode": "on"}' where key = 'notif_v2';
  update public.app_config set value = '{}'::jsonb where key = 'notif_v2_held';
  insert into public.push_tokens (token, user_id, platform, updated_at, notif_v, lang, notif_perm, app_build, blocked_channels) values
    ('zz-test-205-social-11111111', s[1], 'android', now(), 3, 'fr', true, 23, '{}');
  if public.social_due(day_at)::text like '%' || s[1] || '%' then raise exception 'NOTES TEST T17 FAILED: not asked'; end if;
  insert into public.kl_social_prefs (user_id, note_reactions, new_followers) values (s[1], true, true);
  r := public.social_due((d + time '23:00') at time zone 'Africa/Algiers');
  if r::text like '%' || s[1] || '%' then raise exception 'NOTES TEST T17 FAILED: at 23:00'; end if;
  select e into r from jsonb_array_elements(public.social_due(day_at) -> 'sends') e where e ->> 'u' = s[1]::text and e ->> 'kind' = 'note_reaction';
  if coalesce(r #>> '{params,n}', '') <> '2' or r::text like '%' || u[2] || '%' then raise exception 'NOTES TEST T17 FAILED: %', r; end if;
  perform pg_temp.act(s[5]); perform public.react_item('note', a, 'fire');
  r := public.social_due(day_at + interval '30 minutes');
  if r::text like '%note_reaction%' and r::text like '%' || s[1] || '%' then raise exception 'NOTES TEST T17 FAILED: twice in 2 h'; end if;
  if (select notified_at from public.kl_reactions where item_id = a and user_id = s[5]) is not null then raise exception 'NOTES TEST T17 FAILED: lost'; end if;
  v_ok := v_ok + 1;

  -- T18: new followers: 18:00-20:59, once a day, a number; nothing while the follower number is hidden
  select min(g) into ok_min from generate_series(18 * 60, 20 * 60 + 59) g where not public._social_quiet(d + make_interval(mins => g));
  if ok_min is not null then
    day_at := (d + make_interval(mins => ok_min)) at time zone 'Africa/Algiers';
    update public.app_config set value = 'false'::jsonb where key = 'show_follower_count';
    if public.social_due(day_at)::text like '%new_followers%' then raise exception 'NOTES TEST T18 FAILED: hidden number'; end if;
    update public.app_config set value = 'true'::jsonb where key = 'show_follower_count';
    select e into r from jsonb_array_elements(public.social_due(day_at) -> 'sends') e where e ->> 'u' = s[1]::text and e ->> 'kind' = 'new_followers';
    if coalesce(r #>> '{params,n}', '') <> '1' then raise exception 'NOTES TEST T18 FAILED: %', r; end if;
    if public.social_due(day_at + interval '5 minutes')::text like '%new_followers%' then raise exception 'NOTES TEST T18 FAILED: twice'; end if;
  end if;
  v_ok := v_ok + 1;

  -- T19: 3 different students = hidden at once + one alert without a name; the same student counts once
  perform pg_temp.act(s[2]); perform public.report_item('note', a, 'face'); perform public.report_item('note', a, 'name');
  perform pg_temp.act(s[3]); perform public.report_item('note', a, 'face');
  if (select state from public.kl_notes where id = a) <> 'live' or public.report_item('note', c, 'face') ->> 'error' <> 'self' then raise exception 'NOTES TEST T19 FAILED: 2 reports'; end if;
  perform pg_temp.act(s[4]); perform public.report_item('note', a, 'insult');
  r := public.social_alerts_due();
  if (select state from public.kl_notes where id = a) <> 'hidden' or public.note_open(a) ->> 'error' <> 'not_found'
     or public.media_read(s[4], jsonb_build_array(jsonb_build_object('k', 'note', 'id', a, 'p', 1))) <> '[null]'::jsonb
     or (select count(*) from public.kl_social_alerts where item_id = a) <> 1 or r::text like '%' || u[1] || '%' or r::text like '%' || a || '%' then
    raise exception 'NOTES TEST T19 FAILED: %', r; end if;
  perform pg_temp.act(s[1]);
  if public.note_set_public(a, false) ->> 'error' <> 'hidden' or public.note_open(a) #>> '{note,state}' <> 'hidden' then raise exception 'NOTES TEST T19 FAILED: owner'; end if;
  perform public.social_alert_done((select array_agg(id) from public.kl_social_alerts where item_id = a), true);
  if (select sent_at from public.kl_social_alerts where item_id = a) is null then raise exception 'NOTES TEST T19 FAILED: done'; end if;
  v_ok := v_ok + 1;

  -- T20: only the admin sees reports; the admin sees the photo of a reported PUBLIC note; restore = visible again
  begin perform public.admin_reports_list(); raise exception 'NOTES TEST T20 FAILED: not an admin'; exception when insufficient_privilege then null; end;
  begin perform public.admin_report_resolve('note', a, 'remove'); raise exception 'NOTES TEST T20 FAILED: not an admin'; exception when insufficient_privilege then null; end;
  perform pg_temp.act(adm);
  select e into r from jsonb_array_elements(public.admin_reports_list() -> 'items') e where e ->> 'id' = a::text;
  if (r ->> 'reports')::int is distinct from 3 or r::text like '%' || u[2] || '%'
     or jsonb_typeof(public.media_read(adm, jsonb_build_array(jsonb_build_object('k', 'note', 'id', a, 'p', 1))) -> 0) <> 'string' then raise exception 'NOTES TEST T20 FAILED: %', r; end if;
  perform public.admin_report_resolve('note', a, 'restore');
  if (select state from public.kl_notes where id = a) <> 'live' or public.admin_reports_list()::text like '%' || a || '%' then raise exception 'NOTES TEST T20 FAILED: restore'; end if;
  perform pg_temp.act(s[2]);
  if not (public.report_item('note', a, 'face') ->> 'again')::boolean or (select state from public.kl_notes where id = a) <> 'live' then raise exception 'NOTES TEST T20 FAILED: same reporters again'; end if;
  v_ok := v_ok + 1;

  -- T21: remove = gone for everyone, its photos are refused for ever, 2 removed = 14 days without public notes
  perform pg_temp.act(s[2]); perform public.report_item('note', c, 'face');
  y := (select id from public.kl_notes where owner = s[3] and subject = 'physics' and is_public limit 1); perform public.report_item('note', y, 'face');
  perform pg_temp.act(adm);
  r := public.admin_report_resolve('note', c, 'remove');
  if r ->> 'paused_until' is not null then raise exception 'NOTES TEST T21 FAILED: paused after 1'; end if;
  t := (select sha256 from public.kl_note_pages where note_id = c);
  r := public.admin_report_resolve('note', y, 'remove');
  if (r ->> 'paused_until')::timestamptz not between now() + interval '13 days' and now() + interval '15 days' then raise exception 'NOTES TEST T21 FAILED: %', r; end if;
  perform pg_temp.act(s[3]);
  if public.note_open(c) ->> 'error' <> 'not_found' or pg_temp.mk(s[3], gen_random_uuid(), 'svt', true, one, 1) <> 'paused' or pg_temp.mk(s[3], gen_random_uuid(), 'svt', false, one, 1) <> 'ok'
     then raise exception 'NOTES TEST T21 FAILED: pause'; end if;
  perform pg_temp.act(s[4]); y := gen_random_uuid(); r := public.note_begin(y, 'svt', false, one);
  if public.media_claim(s[4], (r #>> '{uploads,0,id}')::uuid, t, 1000) ->> 'error' <> 'refused' then raise exception 'NOTES TEST T21 FAILED: the photo came back'; end if;
  v_ok := v_ok + 1;

  -- T22: delete: gone at once, files in the list, but NO file is given to the Worker while the switch is off
  perform pg_temp.act(s[1]); perform public.note_delete(a);
  if public.note_open(a) ->> 'error' <> 'not_found' or (select count(*) from public.kl_media_deletes q join public.kl_note_pages g on g.file_key = q.file_key where g.note_id = a) <> 2
     or not (public.note_delete(a) ->> 'ok')::boolean then raise exception 'NOTES TEST T22 FAILED: delete'; end if;
  update public.app_config set value = 'false'::jsonb where key = 'social_file_delete';
  if public.media_delete_due() <> '{"on": false, "files": []}'::jsonb then raise exception 'NOTES TEST T22 FAILED: switch off'; end if;
  update public.app_config set value = 'true'::jsonb where key = 'social_file_delete';
  update public.kl_notes set created_at = now() - interval '5 days' where id = y;      -- a post never finished
  r := public.media_delete_due(400);
  if jsonb_array_length(r -> 'files') < 2 or (select state from public.kl_notes where id = y) <> 'deleted' then raise exception 'NOTES TEST T22 FAILED: %', r; end if;
  perform public.media_deleted((select array_agg((e ->> 'id')::bigint) from jsonb_array_elements(r -> 'files') e));
  if exists (select 1 from public.kl_media_deletes where done_at is not null and file_key <> 'done') or public.media_delete_due(400)::text like '%' || s[1] || '%' then
    raise exception 'NOTES TEST T22 FAILED: done'; end if;
  v_ok := v_ok + 1;

  -- T23: a block hides both ways and ends the follow
  perform pg_temp.act(s[2]); perform public.follow_user(u[4]);
  perform pg_temp.act(s[4]);
  if not (public.block_user(u[2]) ->> 'ok')::boolean or not (public.block_user(u[2]) ->> 'ok')::boolean or public.block_user(u[4]) ->> 'error' <> 'self' then raise exception 'NOTES TEST T23 FAILED: block'; end if;
  perform pg_temp.act(s[2]);
  if public.profile_public(u[4]) ->> 'error' <> 'not_found' or public.follow_user(u[4]) ->> 'error' <> 'not_found' or public.feed_notes('all', 'physics')::text like '%"u": "' || u[4] || '"%'
     or exists (select 1 from public.kl_follows where follower = s[2] and followee = s[4] and ended_at is null) then raise exception 'NOTES TEST T23 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T24: an account that is deleted: its notes go with it and all its photo files are in the delete list
  select count(*) into n from public.kl_note_pages g join public.kl_notes q on q.id = g.note_id where q.owner = s[5] and g.state <> 'new';
  delete from public.kl_notes where owner = s[5];                     -- what the existing account cascade does (rolled back)
  if n < 1 or (select count(*) from public.kl_media_deletes where reason = 'account' and file_key like 'social/notes/' || s[5] || '/%') <> n then raise exception 'NOTES TEST T24 FAILED: %', n; end if;
  v_ok := v_ok + 1;

  -- T25: no photo without the accepted rules. A new version of the rules = asked again, private notes too; a yes to the old version is refused.
  --      Files only under social/ (the same bucket holds the Night Battle answers).
  n := public._terms_version(); y := gen_random_uuid();
  update public.app_config set value = to_jsonb(n + 1) where key = 'social.terms_version';
  perform pg_temp.act(s[6]);
  if (public.social_terms() ->> 'accepted')::boolean or public.note_begin(y, 'svt', false, one) ->> 'error' <> 'terms'
     or public.note_begin(y, 'svt', true, one, null, null, true) ->> 'error' <> 'terms' or public.social_terms_accept(n) ->> 'error' <> 'old_version'
     or public.social_terms_accept(null) ->> 'error' <> 'old_version' or exists (select 1 from public.kl_notes where id = y) then
    raise exception 'NOTES TEST T25 FAILED: refused'; end if;
  -- one call per statement: a "stable" function only sees what was written before its statement began
  r := public.social_terms_accept(n + 1); r2 := public.social_terms_accept(n + 1);
  if not (r ->> 'ok')::boolean or not (r2 ->> 'ok')::boolean then raise exception 'NOTES TEST T25 FAILED: accept %', r; end if;
  r := public.social_terms();
  if not (r ->> 'accepted')::boolean or (select count(*) from public.kl_social_terms where user_id = s[6] and version = n + 1) <> 1 then
    raise exception 'NOTES TEST T25 FAILED: stored %', r; end if;
  r := public.note_begin(y, 'svt', false, one);
  if not (r ->> 'ok')::boolean then raise exception 'NOTES TEST T25 FAILED: note after the yes %', r; end if;
  update public.app_config set value = to_jsonb(n + 2) where key = 'social.terms_version';
  if public.note_set_public(y, true) ->> 'error' <> 'terms' then raise exception 'NOTES TEST T25 FAILED: make public'; end if;
  perform pg_temp.act(null);
  if public.social_terms() ->> 'error' <> 'signed_out' or public.social_terms_accept(n + 2) ->> 'error' <> 'signed_out' then raise exception 'NOTES TEST T25 FAILED: signed out'; end if;
  foreach k in array array['live/games/x.json', 'notes/a.jpg', 'social/notes/../../live/x.jpg'] loop
    begin insert into public.kl_media_deletes (file_key, reason) values (k, 'deleted'); raise exception 'NOTES TEST T25 FAILED: key %', k;
    exception when check_violation then null; end;
  end loop;
  v_ok := v_ok + 1;

  raise exception 'NOTES TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
