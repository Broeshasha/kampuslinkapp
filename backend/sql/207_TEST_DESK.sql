-- 207_TEST_DESK.sql - run AFTER 206 (any time of day). Changes nothing: it ends with an error on purpose, so every test desk,
-- follow, reaction and report is rolled back. Uses 6 students with a username, no phone, no block and no buddy.
-- Expected last line: "DESK TEST: ALL 17 PASSED (rolled back on purpose)".
do $t$
declare
  s uuid[]; adm uuid; u text[]; r jsonb; v_ok int := 0; i int; k text; h text := repeat('c3', 32);
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid(); d uuid := gen_random_uuid(); n uuid := gen_random_uuid(); y uuid;
  sp int[];
begin
  if to_regprocedure('public.desk_stories()') is null or not has_function_privilege('authenticated', 'public.desk_stories()', 'execute') then
    raise exception 'DESK TEST: 206 has not run (or was rolled back)'; end if;
  select array_agg(z.id order by z.id), array_agg(z.username order by z.id) into s, u from (select p.id, p.username from public.profiles p
    where nullif(p.username, '') is not null and not p.is_admin
      and not exists (select 1 from public.kl_desk_snaps q where q.owner = p.id)
      and not exists (select 1 from public.kl_notes q where q.owner = p.id)
      and not exists (select 1 from public.kl_follows q where p.id in (q.follower, q.followee))
      and not exists (select 1 from public.kl_reports q where q.reporter = p.id)
      and not exists (select 1 from public.kl_social_standing q where q.user_id = p.id)
      and not exists (select 1 from public.kl_buddy_pairs q where p.id in (q.user_a, q.user_b))
      and not exists (select 1 from public.blocked_users q where p.id in (q.blocker_id, q.blocked_id))
    order by p.id limit 6) z;
  if coalesce(cardinality(s), 0) < 6 then raise exception 'DESK TEST: needs 6 free students with a username'; end if;
  select id into adm from public.profiles where is_admin order by id limit 1;
  if adm is null then raise exception 'DESK TEST: needs one admin account'; end if;
  -- two streams that exist: 1, 2, 3 in the first; 4, 5, 6 in the second
  select array_agg(distinct speciality_id) into sp from (select speciality_id from public.profiles where speciality_id is not null group by 1 order by count(*) desc limit 2) q;
  update public.profiles set created_at = now() - interval '30 days', speciality_id = case when id = any(s[1:3]) then sp[1] else sp[2] end where id = any(s);
  -- these students accepted the rules (T15 tests the refusal)
  insert into public.kl_social_terms (user_id, version) select q.id, public._terms_version() from unnest(s) q(id) on conflict do nothing;
  if exists (select 1 from public.kl_desk_snaps where state = 'live') then update public.kl_desk_snaps set state = 'hidden' where state = 'live'; end if;
  execute $f$create function pg_temp.act(p uuid, p_guest boolean default false) returns void language plpgsql as
    'begin perform set_config(''request.jwt.claims'', case when p is null then '''' else json_build_object(''sub'', p, ''role'', ''authenticated'', ''is_anonymous'', p_guest)::text end, true);
           perform set_config(''request.jwt.claim.sub'', coalesce(p::text, ''''), true); end'$f$;
  -- the check of kl-media without the Worker (test only)
  execute $f$create function pg_temp.chk(p uuid, p_id uuid, p_face boolean) returns void language plpgsql as
    'begin if jsonb_array_length(public.media_check_claim(p, p_id, 1) -> ''files'') <> 1 then raise exception ''DESK TEST: nothing to check''; end if;
       perform public.media_check_done(jsonb_build_array(jsonb_build_object(''id'', p_id, ''nudity'', false, ''face'', p_face, ''personal_info'', false, ''unsure'', false, ''neurons'', 5))); end'$f$;
  update public.app_config set value = '1000000'::jsonb where key = 'social.ai_day_limit';
  update public.kl_photo_check_days set stopped = false;
  execute $f$create function pg_temp.mk(p uuid, p_id uuid, p_subject text default null) returns text language plpgsql as
    'declare r jsonb; h text := encode(sha256(convert_to(p_id::text, ''UTF8'')), ''hex''); begin
       perform pg_temp.act(p); r := public.desk_begin(p_id, 900, 1200, p_subject);
       if not (r ->> ''ok'')::boolean then return r ->> ''error''; end if;
       perform public.media_claim(p, p_id, h, 1000); perform public.media_stored(p, p_id, h);
       r := public.desk_publish(p_id); if r ? ''error'' then return r ->> ''error''; end if;
       perform pg_temp.chk(p, p_id, false); return ''ok''; end'$f$;
  execute $f$create function pg_temp.who() returns text language sql as
    'select coalesce(string_agg(e ->> ''tier'' || '':'' || (e ->> ''u''), '','' order by o), '''') from jsonb_array_elements(public.desk_stories() -> ''stories'') with ordinality x(e, o)'$f$;

  -- T1: off = off; signed out
  update public.app_config set value = 'false'::jsonb where key in ('social_desk', 'social_notes', 'social_follow', 'desk_expiry', 'social_file_delete');
  update public.app_config set value = '"all"'::jsonb where key = 'social.desk_scope';
  perform pg_temp.act(s[1]);
  if public.desk_begin(a, 9, 9) ->> 'error' <> 'off' or public.desk_stories() ->> 'error' <> 'off' or public.media_claim(s[1], a, h, 9) ->> 'error' <> 'off'
     or public.react_item('desk', a, 'fire') ->> 'error' <> 'off' then raise exception 'DESK TEST T1 FAILED: off'; end if;
  update public.app_config set value = 'true'::jsonb where key in ('social_desk', 'social_follow');
  perform pg_temp.act(null);
  if public.desk_stories() ->> 'error' <> 'signed_out' then raise exception 'DESK TEST T1 FAILED: signed out'; end if;
  v_ok := v_ok + 1;

  -- T2: no direct reading, no Worker function for students
  if has_table_privilege('authenticated', 'public.kl_desk_snaps', 'select, insert, update, delete') or has_table_privilege('anon', 'public.kl_desk_snaps', 'select') then
    raise exception 'DESK TEST T2 FAILED: table'; end if;
  foreach k in array array['media_claim(uuid, uuid, text, int)', 'media_stored(uuid, uuid, text)', 'media_read(uuid, jsonb)', 'media_delete_due(int)',
      '_item_owner(uuid, text, uuid)', '_item_remove(text, uuid)', '_desk_narrow(uuid)'] loop
    if has_function_privilege('authenticated', 'public.' || k, 'execute') then raise exception 'DESK TEST T2 FAILED: %', k; end if;
  end loop;
  v_ok := v_ok + 1;

  -- T3: who may post: no guest, 3 days old; a wrong subject or size is refused
  perform pg_temp.act(s[1], true);
  if public.desk_begin(a, 900, 1200) ->> 'error' <> 'guest' then raise exception 'DESK TEST T3 FAILED: guest'; end if;
  perform pg_temp.act(s[1]);
  if public.desk_begin(a, 900, 5000) ->> 'error' <> 'bad_input'
     or public.desk_begin(a, 900, 1200, 'football') ->> 'error' <> 'bad_input' then raise exception 'DESK TEST T3 FAILED'; end if;
  update public.profiles set created_at = now() - interval '2 days' where id = s[1];
  if public.desk_begin(a, 900, 1200) ->> 'error' <> 'new_account' then raise exception 'DESK TEST T3 FAILED: new account'; end if;
  update public.profiles set created_at = now() - interval '30 days' where id = s[1];
  v_ok := v_ok + 1;

  -- T4: a real student (role authenticated): begin, not ready before the photo is stored, live for 24 hours; no key and no id come out
  execute 'set local role authenticated';
  r := public.desk_begin(a, 900, 1200, 'svt');
  if r <> jsonb_build_object('ok', true, 'upload', a, 'done', false) or public.desk_publish(a) ->> 'error' <> 'pages_missing' then raise exception 'DESK TEST T4 FAILED: %', r; end if;
  execute 'reset role';
  if public.media_claim(s[2], a, h, 1000) ->> 'error' <> 'not_found' then raise exception 'DESK TEST T4 FAILED: another student'; end if;
  r := public.media_claim(s[1], a, h, 1000);
  if r ->> 'key' !~ ('^social/desk/' || s[1] || '/[0-9a-f-]{36}\.jpg$') or not (public.media_stored(s[1], a, h) ->> 'ok')::boolean then raise exception 'DESK TEST T4 FAILED: claim'; end if;
  if public.media_claim(s[1], a, h, 1000) ->> 'error' <> 'used' then raise exception 'DESK TEST T4 FAILED: used twice'; end if;
  -- posted = pending: nobody sees it before the check
  r := public.desk_publish(a);
  if r ->> 'check' <> 'pending' or r -> 'expires' <> 'null'::jsonb or (public.desk_stories() ->> 'pending')::int <> 1 or jsonb_array_length(public.desk_stories() -> 'mine') <> 0
     or public.media_read(adm, jsonb_build_array(jsonb_build_object('k', 'desk', 'id', a, 'p', 1))) <> '[null]'::jsonb then raise exception 'DESK TEST T4 FAILED: pending %', r; end if;
  perform pg_temp.act(s[2]); if pg_temp.who() <> '' then raise exception 'DESK TEST T4 FAILED: seen before the check'; end if;
  perform pg_temp.act(s[1]); perform pg_temp.chk(s[1], a, false);
  r := public.desk_publish(a);
  if r ->> 'check' <> 'clean' or (r ->> 'left_today')::int <> 4 or (r ->> 'expires')::timestamptz <> now() + interval '24 hours'
     or not (public.desk_publish(a) ->> 'ok')::boolean then raise exception 'DESK TEST T4 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T5: everyone sees it (another stream too, a guest too); my own is in "mine"
  perform pg_temp.act(s[4], true); if pg_temp.who() <> 'other:' || u[1] then raise exception 'DESK TEST T5 FAILED: %', pg_temp.who(); end if;
  perform pg_temp.act(s[2]); r := public.desk_stories();
  if pg_temp.who() <> 'stream:' || u[1] or r::text like '%' || s[1] || '%' or r::text like '%.jpg%' then raise exception 'DESK TEST T5 FAILED: %', r; end if;
  perform pg_temp.act(s[1]); r := public.desk_stories();
  if jsonb_array_length(r -> 'mine') <> 1 or jsonb_array_length(r -> 'stories') <> 0 or (r ->> 'left_today')::int <> 4 then raise exception 'DESK TEST T5 FAILED: mine %', r; end if;
  if public.media_read(s[4], jsonb_build_array(jsonb_build_object('k', 'desk', 'id', a, 'p', 1))) -> 0 = 'null'::jsonb then raise exception 'DESK TEST T5 FAILED: read'; end if;
  v_ok := v_ok + 1;

  -- T6: order: buddy, following, my stream, the others
  if pg_temp.mk(s[2], b) <> 'ok' or pg_temp.mk(s[5], c) <> 'ok' or pg_temp.mk(s[6], d) <> 'ok' then raise exception 'DESK TEST T6 FAILED: make'; end if;
  insert into public.kl_buddy_pairs (user_a, user_b, first_day) values (least(s[3], s[6]), greatest(s[3], s[6]), public.algiers_today() + 1);
  perform pg_temp.act(s[3]);
  if not (public.follow_user(u[5]) ->> 'ok')::boolean then raise exception 'DESK TEST T6 FAILED: a desk opens the page'; end if;
  if pg_temp.who() not in (format('buddy:%s,following:%s,stream:%s,stream:%s', u[6], u[5], u[1], u[2]), format('buddy:%s,following:%s,stream:%s,stream:%s', u[6], u[5], u[2], u[1])) then
    raise exception 'DESK TEST T6 FAILED: %', pg_temp.who(); end if;
  v_ok := v_ok + 1;

  -- T7: scope. stream = my circle only; auto = only when enough students of my stream posted; a typing mistake = everyone
  perform pg_temp.act(s[1]);
  update public.app_config set value = '"stream"'::jsonb where key = 'social.desk_scope';
  if pg_temp.who() <> 'stream:' || u[2] then raise exception 'DESK TEST T7 FAILED: stream %', pg_temp.who(); end if;
  update public.app_config set value = '"auto"'::jsonb where key = 'social.desk_scope';
  update public.app_config set value = '2'::jsonb where key = 'social.desk_stream_min';
  if pg_temp.who() not like '%other:%' then raise exception 'DESK TEST T7 FAILED: auto, not enough'; end if;
  perform pg_temp.act(s[3]);          -- students 1 and 2 posted: enough for student 3
  if pg_temp.who() like '%other:%' or pg_temp.who() not like 'buddy:%following:%stream:%stream:%' then raise exception 'DESK TEST T7 FAILED: auto %', pg_temp.who(); end if;
  update public.app_config set value = '"evryone"'::jsonb where key = 'social.desk_scope';
  perform pg_temp.act(s[1]); if pg_temp.who() not like '%other:%' then raise exception 'DESK TEST T7 FAILED: mistake'; end if;
  update public.app_config set value = '"all"'::jsonb where key = 'social.desk_scope';
  v_ok := v_ok + 1;

  -- T8: 5 a day, a deleted one counts
  for i in 1..4 loop if pg_temp.mk(s[1], gen_random_uuid()) <> 'ok' then raise exception 'DESK TEST T8 FAILED: %', i; end if; end loop;
  if not (public.desk_delete(a) ->> 'ok')::boolean or pg_temp.mk(s[1], gen_random_uuid()) <> 'daily_limit' then raise exception 'DESK TEST T8 FAILED: sixth'; end if;
  if public.media_read(s[1], jsonb_build_array(jsonb_build_object('k', 'desk', 'id', a, 'p', 1))) -> 0 <> 'null'::jsonb
     or not exists (select 1 from public.kl_media_deletes where reason = 'deleted' and file_key like 'social/desk/' || s[1] || '/%') then raise exception 'DESK TEST T8 FAILED: deleted'; end if;
  v_ok := v_ok + 1;

  -- T9: reactions: one per student, a number for the owner, never who
  perform pg_temp.act(s[1]); perform public.react_item('desk', b, 'fire'); perform public.react_item('desk', b, 'courage');
  perform pg_temp.act(s[3]); perform public.react_item('desk', b, 'courage');
  perform pg_temp.act(s[2]); r := public.desk_stories() -> 'mine' -> 0;
  if (r ->> 'courage')::int <> 2 or (r ->> 'fire')::int <> 0 or public.react_item('desk', b, 'fire') ->> 'error' <> 'self' then raise exception 'DESK TEST T9 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T10: after 24 hours nobody sees it, not even its owner; no reaction, no report
  update public.kl_desk_snaps set live_at = now() - interval '25 hours', expires_at = now() - interval '1 hour' where id = c;
  perform pg_temp.act(s[1]);
  if pg_temp.who() like '%' || u[5] || '%' or public.react_item('desk', c, 'fire') ->> 'error' <> 'not_found' or public.report_item('desk', c, 'face') ->> 'error' <> 'not_found'
     or public.media_read(s[5], jsonb_build_array(jsonb_build_object('k', 'desk', 'id', c, 'p', 1))) -> 0 <> 'null'::jsonb then raise exception 'DESK TEST T10 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T11: 3 reports = hidden + one alert; the admin sees the photo and removes it; the same photo is refused for everyone
  foreach y in array array[s[1], s[3], s[4]] loop perform pg_temp.act(y); perform public.report_item('desk', d, 'face'); end loop;
  if (select state from public.kl_desk_snaps where id = d) <> 'hidden' or (select count(*) from public.kl_social_alerts where item_id = d) <> 1 then raise exception 'DESK TEST T11 FAILED: hide'; end if;
  perform pg_temp.act(s[3]); if pg_temp.who() like '%' || u[6] || '%' then raise exception 'DESK TEST T11 FAILED: still shown'; end if;
  if public.media_read(s[3], jsonb_build_array(jsonb_build_object('k', 'desk', 'id', d, 'p', 1))) -> 0 <> 'null'::jsonb
     or public.media_read(adm, jsonb_build_array(jsonb_build_object('k', 'desk', 'id', d, 'p', 1))) -> 0 = 'null'::jsonb then raise exception 'DESK TEST T11 FAILED: read'; end if;
  perform pg_temp.act(adm);
  r := public.admin_report_resolve('desk', d, 'restore');
  if r ->> 'ok' <> 'true' or (select state from public.kl_desk_snaps where id = d) <> 'live' then raise exception 'DESK TEST T11 FAILED: restore'; end if;
  perform pg_temp.act(s[2]); perform public.report_item('desk', d, 'name');
  perform pg_temp.act(adm); perform public.admin_report_resolve('desk', d, 'remove');
  select sha256 into h from public.kl_desk_snaps where id = d;
  y := gen_random_uuid(); perform pg_temp.act(s[4]); perform public.desk_begin(y, 900, 1200);
  if (select state from public.kl_desk_snaps where id = d) <> 'removed' or public.media_claim(s[4], y, h, 1000) ->> 'error' <> 'refused' then raise exception 'DESK TEST T11 FAILED: remove'; end if;
  v_ok := v_ok + 1;

  -- T12: both deletions are OFF; then expiry alone gives only the old desk, and no row is deleted
  if (public.media_delete_due(400) ->> 'on')::boolean or (select state from public.kl_desk_snaps where id = c) <> 'live' then raise exception 'DESK TEST T12 FAILED: must be off'; end if;
  update public.app_config set value = 'true'::jsonb where key = 'desk_expiry';
  r := public.media_delete_due(400);
  if (select state from public.kl_desk_snaps where id = c) <> 'expired' or r::text not like '%desk/' || s[5] || '/%' or r::text like '%' || s[1] || '%' or r::text like '%' || s[6] || '%' then
    raise exception 'DESK TEST T12 FAILED: %', r; end if;
  if not exists (select 1 from public.kl_desk_snaps where id = b and state = 'live') then raise exception 'DESK TEST T12 FAILED: a fresh desk'; end if;
  update public.app_config set value = 'false'::jsonb where key = 'desk_expiry';
  v_ok := v_ok + 1;

  -- T13: a block hides both ways
  perform pg_temp.act(s[2]); perform public.block_user(u[1]);
  if pg_temp.who() like '%' || u[1] || '%' then raise exception 'DESK TEST T13 FAILED'; end if;
  perform pg_temp.act(s[1]); if pg_temp.who() like '%' || u[2] || '%' then raise exception 'DESK TEST T13 FAILED: other way'; end if;
  v_ok := v_ok + 1;

  -- T14: a deleted account: its desk photos are in the delete list
  delete from public.kl_desk_snaps where id = b;                      -- what the existing account cascade does (rolled back)
  if not exists (select 1 from public.kl_media_deletes where reason = 'account' and file_key like 'social/desk/' || s[2] || '/%') then raise exception 'DESK TEST T14 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T15: no desk without the accepted rules; files only under social/desk/
  y := gen_random_uuid();
  update public.app_config set value = to_jsonb(public._terms_version() + 1) where key = 'social.terms_version';
  update public.kl_social_standing set paused_until = null where user_id = s[6];
  perform pg_temp.act(s[6]);
  if public.desk_begin(y, 900, 1200) ->> 'error' <> 'terms' then raise exception 'DESK TEST T15 FAILED: refused'; end if;
  perform public.social_terms_accept(public._terms_version());
  if public.desk_begin(y, 900, 1200) ->> 'error' = 'terms' then raise exception 'DESK TEST T15 FAILED: accepted'; end if;
  begin
    insert into public.kl_desk_snaps (id, owner, file_key, width, height) values (gen_random_uuid(), s[6], 'live/games/x.json', 9, 9);
    raise exception 'DESK TEST T15 FAILED: key';
  exception when check_violation then null; end;
  v_ok := v_ok + 1;

  -- T16: a bad photo: refused, never seen, its file is in the delete list, it counts in the 5 a day
  update public.app_config set value = '1'::jsonb where key = 'social.terms_version';
  y := gen_random_uuid(); perform pg_temp.act(s[4]); perform public.desk_begin(y, 900, 1200); h := repeat('d4', 32);
  perform public.media_claim(s[4], y, h, 1000); perform public.media_stored(s[4], y, h); i := (public.desk_stories() ->> 'left_today')::int; r := public.desk_publish(y);
  perform pg_temp.chk(s[4], y, true); r := public.desk_publish(y);
  if r ->> 'check' <> 'blocked' or (r ->> 'left_today')::int <> i - 1 or (public.desk_stories() ->> 'refused')::int <> 1
     or public.media_read(s[4], jsonb_build_array(jsonb_build_object('k', 'desk', 'id', y, 'p', 1))) <> '[null]'::jsonb
     or not exists (select 1 from public.kl_media_deletes q join public.kl_desk_snaps z on z.file_key = q.file_key where z.id = y) then raise exception 'DESK TEST T16 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T17: the table refuses a visible desk without the check; a second upload try gets a new file
  begin
    update public.kl_desk_snaps set state = 'live', live_at = now(), expires_at = now() + interval '1 hour' where id = y;
    raise exception 'DESK TEST T17 FAILED: visible without a check';
  exception when check_violation then null; end;
  y := gen_random_uuid(); perform public.desk_begin(y, 900, 1200);
  if public.media_claim(s[4], y, repeat('e5', 32), 9) ->> 'key' = public.media_claim(s[4], y, repeat('f6', 32), 9) ->> 'key' then raise exception 'DESK TEST T17 FAILED: same file'; end if;
  v_ok := v_ok + 1;

  raise exception 'DESK TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
