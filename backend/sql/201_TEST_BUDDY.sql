-- 201_TEST_BUDDY.sql - run AFTER 200 (any time of day). Changes nothing: it ends with an error on purpose, so every
-- test pair, code and study row is rolled back. Uses 6 students with a username, no buddy, no code and no study today.
-- The night job is tested on old dates (January 2020), where nobody has real study days.
-- Expected last line: "BUDDY TEST: ALL 20 PASSED (rolled back on purpose)".
do $t$
declare
  s uuid[]; r jsonb; r2 jsonb; v_ok int := 0; c1 text; c2 text; c text; p1 uuid; p2 uuid; i int; n int;
  today date := (now() at time zone 'Africa/Algiers')::date; m date := date '2020-01-06'; rec record; best int; t text;
begin
  if to_regprocedure('public.buddy_list()') is null or not has_function_privilege('authenticated', 'public.buddy_list()', 'execute') then
    raise exception 'BUDDY TEST: 200 has not run (or was rolled back)'; end if;
  select array_agg(id order by id) into s from (select p.id from public.profiles p
    where nullif(p.username, '') is not null
      and not exists (select 1 from public.kl_buddy_pairs x where p.id in (x.user_a, x.user_b))
      and not exists (select 1 from public.kl_buddy_invites x where x.owner = p.id)
      and not exists (select 1 from public.kl_buddy_tries x where x.user_id = p.id)
      and not exists (select 1 from public.blocked_users x where p.id in (x.blocker_id, x.blocked_id))
      and not exists (select 1 from public.study_daily x where x.user_id = p.id and (x.day = today or x.day < date '2021-01-01'))
      and not exists (select 1 from public.kl_daily5_results x where x.user_id = p.id and (x.day = today or x.day < date '2021-01-01'))
      and not exists (select 1 from public.live_results x where x.user_id = p.id
                       and (x.created_at > now() - interval '2 days' or x.created_at < timestamptz '2021-01-01'))
    order by p.id limit 6) z;
  if coalesce(cardinality(s), 0) < 6 then raise exception 'BUDDY TEST: needs 6 free students with a username'; end if;

  -- T1: switch off = every student function answers "off"
  update public.app_config set value = 'false'::jsonb where key = 'social_buddy';
  perform set_config('request.jwt.claims', json_build_object('sub', s[1], 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', s[1]::text, true);
  if public.buddy_create_invite() ->> 'error' <> 'off' or public.buddy_list() ->> 'error' <> 'off'
     or public.buddy_preview('FH-AAAAAA') ->> 'error' <> 'off' or public.buddy_accept('FH-AAAAAA') ->> 'error' <> 'off' then
    raise exception 'BUDDY TEST T1 FAILED: switch off'; end if;
  v_ok := v_ok + 1;

  -- T2: a list with a fingerprint = on for that student only
  update public.app_config set value = jsonb_build_array('sha256:' || encode(sha256(convert_to(s[1]::text, 'UTF8')), 'hex')) where key = 'social_buddy';
  if not public._social_on('social_buddy', s[1]) or public._social_on('social_buddy', s[2]) then
    raise exception 'BUDDY TEST T2 FAILED: tester list'; end if;
  update public.app_config set value = 'true'::jsonb where key = 'social_buddy';
  v_ok := v_ok + 1;

  -- T3: signed out and guest refused
  perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', '', true);
  if public.buddy_list() ->> 'error' <> 'signed_out' then raise exception 'BUDDY TEST T3 FAILED: signed out'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', s[1], 'role', 'authenticated', 'is_anonymous', true)::text, true);
  perform set_config('request.jwt.claim.sub', s[1]::text, true);
  if public.buddy_create_invite() ->> 'error' <> 'guest' then raise exception 'BUDDY TEST T3 FAILED: guest'; end if;
  v_ok := v_ok + 1;

  -- T4: a real student (role authenticated) makes a code: FH- + 6 letters, 48 h; the 4th of the day is refused
  perform set_config('request.jwt.claims', json_build_object('sub', s[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := public.buddy_create_invite(); c1 := r ->> 'code';
  r2 := public.buddy_create_invite(); c2 := r2 ->> 'code';
  perform public.buddy_create_invite();
  t := public.buddy_create_invite() ->> 'error';
  reset role;
  if c1 !~ '^FH-[A-HJ-NP-Z2-9]{6}$' or c1 = c2 or t <> 'daily_limit' or (r ->> 'left_today')::int <> 2
     or (select expires_at - created_at from public.kl_buddy_invites where code = c1) <> interval '48 hours' then
    raise exception 'BUDDY TEST T4 FAILED: % % %', r, r2, t; end if;
  v_ok := v_ok + 1;

  -- T5: students cannot read or write any buddy table directly
  set local role authenticated;
  foreach t in array array['kl_buddy_invites', 'kl_buddy_tries', 'kl_buddy_pairs', 'kl_buddy_days', 'kl_buddy_nudges', 'kl_buddy_seen'] loop
    begin
      execute 'select count(*) from public.' || t into n;
      reset role; raise exception 'BUDDY TEST T5 FAILED: % readable', t;
    exception when insufficient_privilege then null; end;
  end loop;
  reset role;
  if has_function_privilege('authenticated', 'public.buddy_nightly(date, int)', 'execute')
     or has_function_privilege('authenticated', 'public._buddy_studied(uuid, date)', 'execute')
     or has_function_privilege('anon', 'public.buddy_accept(text)', 'execute') then
    raise exception 'BUDDY TEST T5 FAILED: a function is open'; end if;
  v_ok := v_ok + 1;

  -- T6: my own code is refused
  if public.buddy_preview(c1) ->> 'error' <> 'own_code' then raise exception 'BUDDY TEST T6 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T7: preview shows username + stream only, never an id; written in small letters or without FH- also works
  perform set_config('request.jwt.claims', json_build_object('sub', s[2], 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', s[2]::text, true);
  r := public.buddy_preview(lower(substr(c1, 4)));
  if not (r ->> 'ok')::boolean or r ->> 'nickname' <> (select username from public.profiles where id = s[1])
     or position(s[1]::text in r::text) > 0
     or (select count(*) from jsonb_object_keys(r)) <> 5 then raise exception 'BUDDY TEST T7 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T8: accept makes the pair (counts from tomorrow); the code works once
  set local role authenticated;
  r := public.buddy_accept(c1);
  reset role;
  p1 := (r ->> 'pair')::uuid;
  if p1 is null or (select first_day from public.kl_buddy_pairs where id = p1) <> today + 1
     or public.buddy_accept(c2) ->> 'error' <> 'already' then raise exception 'BUDDY TEST T8 FAILED: %', r; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', s[3], 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', s[3]::text, true);
  if public.buddy_accept(c1) ->> 'error' <> 'bad_code' then raise exception 'BUDDY TEST T8 FAILED: used twice'; end if;
  v_ok := v_ok + 1;

  -- T9: an expired code is refused
  update public.kl_buddy_invites set expires_at = now() - interval '1 second' where code = c2;
  if public.buddy_accept(c2) ->> 'error' <> 'bad_code' then raise exception 'BUDDY TEST T9 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T10: 10 wrong codes a day (2 used above), then even a good code waits until tomorrow
  for i in 1..8 loop
    if public.buddy_preview('FH-ZZZZZ' || substr('23456789', i, 1)) ->> 'error' <> 'bad_code' then raise exception 'BUDDY TEST T10 FAILED: try %', i; end if;
  end loop;
  if public.buddy_preview(c2) ->> 'error' <> 'too_many_tries' then raise exception 'BUDDY TEST T10 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T11: max 3 active buddies, for the one who accepts and for the one who invited
  insert into public.kl_buddy_pairs (user_a, user_b, first_day) values
    (least(s[1], s[4]), greatest(s[1], s[4]), today + 1), (least(s[1], s[5]), greatest(s[1], s[5]), today + 1);
  insert into public.kl_buddy_invites (code, owner, day, expires_at) values ('FH-TESTAA', s[1], today - 5, now() + interval '1 hour'),
    ('FH-TESTBB', s[6], today - 5, now() + interval '1 hour');
  perform set_config('request.jwt.claims', json_build_object('sub', s[6], 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', s[6]::text, true);
  t := public.buddy_accept('FH-TESTAA') ->> 'error';
  perform set_config('request.jwt.claims', json_build_object('sub', s[1], 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', s[1]::text, true);
  if t <> 'full_them' or public.buddy_accept('FH-TESTBB') ->> 'error' <> 'full_me' or public.buddy_create_invite() ->> 'error' <> 'full_me' then
    raise exception 'BUDDY TEST T11 FAILED: %', t; end if;
  v_ok := v_ok + 1;

  -- T12: what counts as studied: each event alone, and what is below the line does not
  insert into public.study_daily (user_id, day, answers, episodes, cards_reviewed) values
    (s[1], m, 4, 0, 4), (s[1], m + 1, 5, 0, 0), (s[1], m + 2, 0, 1, 0), (s[1], m + 3, 0, 0, 5);
  insert into public.kl_daily5_results (user_id, day, stream, score, seconds, done_at) values (s[1], m + 4, 'se', 3, 60, now());
  insert into public.kl_live_games (game_id, n) values ('zz-test-201', 2);
  insert into public.live_results (game_id, user_id, rank, n, created_at)
    values ('zz-test-201', s[1], 1, 2, ((m + 5)::timestamp + time '00:30') at time zone 'Africa/Algiers');
  if public._buddy_studied(s[1], m) or not public._buddy_studied(s[1], m + 1) or not public._buddy_studied(s[1], m + 2)
     or not public._buddy_studied(s[1], m + 3) or not public._buddy_studied(s[1], m + 4) or not public._buddy_studied(s[1], m + 5)
     or public._buddy_studied(s[1], m + 6) then raise exception 'BUDDY TEST T12 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T13: the flame. Pair s3 + s4, Monday 6 Jan 2020 on. Mon, Tue both = 2; Wed one only = rest, still 2; Thu both = 3
  insert into public.kl_buddy_pairs (user_a, user_b, first_day) values (least(s[3], s[4]), greatest(s[3], s[4]), m) returning id into p2;
  insert into public.study_daily (user_id, day, answers) select u, m + g, 5 from unnest(array[s[3], s[4]]) u, unnest(array[0, 1, 3]) g;
  insert into public.study_daily (user_id, day, answers) values (s[3], m + 2, 5);
  for i in 0..3 loop perform public.buddy_nightly(m + i, 2000); end loop;
  select * into rec from public.kl_buddy_pairs where id = p2;
  if rec.flame <> 3 or rec.best_flame <> 3 or (select string_agg(result, ',' order by day) from public.kl_buddy_days where pair_id = p2) <> 'kept,kept,rest,kept' then
    raise exception 'BUDDY TEST T13 FAILED: %', row_to_json(rec); end if;
  v_ok := v_ok + 1;

  -- T14: second miss in the same week = broken, flame 0, the record stays; the same night twice changes nothing
  perform public.buddy_nightly(m + 4, 2000);
  r := public.buddy_nightly(m + 4, 2000);
  select * into rec from public.kl_buddy_pairs where id = p2;
  if rec.flame <> 0 or rec.best_flame <> 3 or (r ->> 'pairs')::int <> 0 then raise exception 'BUDDY TEST T14 FAILED: % %', row_to_json(rec), r; end if;
  v_ok := v_ok + 1;

  -- T15: late sync. Friday turns out to be studied by both: the next night repairs it (Fri 4, Sat 5)
  insert into public.study_daily (user_id, day, answers) select u, m + g, 5 from unnest(array[s[3], s[4]]) u, unnest(array[4, 5]) g;
  perform public.buddy_nightly(m + 5, 2000);
  select * into rec from public.kl_buddy_pairs where id = p2;
  if rec.flame <> 5 or rec.best_flame <> 5 then raise exception 'BUDDY TEST T15 FAILED: %', row_to_json(rec); end if;
  v_ok := v_ok + 1;

  -- T16: a new week gives a new rest day; a pause day (bac) changes nothing and uses no rest day; missed nights are
  -- caught up in one call. Sun 12 both = 6, Mon 13 nobody = rest, Tue 14 pause, Wed 15 nobody = broken, Thu 16 nobody = none
  insert into public.study_daily (user_id, day, answers) select u, m + 6, 5 from unnest(array[s[3], s[4]]) u;
  insert into public.kl_streak_pause_days (day, reason) values (m + 8, 'bac_exam') on conflict (day) do nothing;
  perform public.buddy_nightly(m + 10, 2000);
  select string_agg(result || flame_after, ',' order by day) into t from public.kl_buddy_days where pair_id = p2 and day >= m + 6;
  if t <> 'kept6,rest6,pause6,broken0,none0' then raise exception 'BUDDY TEST T16 FAILED: %', t; end if;
  if public.buddy_nightly(today) ->> 'error' <> 'day_not_over' then raise exception 'BUDDY TEST T16 FAILED: today closed'; end if;
  v_ok := v_ok + 1;

  -- T17: today. s1 studied, s2 not: s1 may nudge once; s2 may not (study first); a stranger may not
  update public.kl_buddy_pairs set first_day = today - 1 where id = p1;
  insert into public.study_daily (user_id, day, answers) values (s[1], today, 5);
  r := public.buddy_list();
  if not (select (e ->> 'can_nudge')::boolean from jsonb_array_elements(r -> 'buddies') e where e ->> 'pair' = p1::text)
     or position(s[2]::text in r::text) > 0 or position(s[1]::text in r::text) > 0 then raise exception 'BUDDY TEST T17 FAILED: %', r; end if;
  -- "this week": 7 days, today marked, nothing said about the days to come
  if jsonb_array_length(r #> '{buddies,0,week}') <> 7
     or r #> '{buddies,0,week}' ->> (extract(isodow from today)::int - 1) <> 'today'
     or exists (select 1 from jsonb_array_elements_text(r #> '{buddies,0,week}') with ordinality w(dd, nr)
                 where w.nr > extract(isodow from today) and w.dd <> '') then raise exception 'BUDDY TEST T17 FAILED: week %', r; end if;
  if not (public.buddy_nudge(p1) ->> 'ok')::boolean or public.buddy_nudge(p1) ->> 'error' <> 'already_nudged' then
    raise exception 'BUDDY TEST T17 FAILED: nudge'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', s[2], 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', s[2]::text, true);
  if public.buddy_nudge(p1) ->> 'error' <> 'study_first' then raise exception 'BUDDY TEST T17 FAILED: not studied'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', s[3], 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', s[3]::text, true);
  if public.buddy_nudge(p1) ->> 'error' <> 'not_found' or public.buddy_leave(p1) ->> 'error' <> 'not_found'
     or public.buddy_block(p1) ->> 'error' <> 'not_found' or public.buddy_seen(p1, 'kept') ->> 'error' <> 'not_found'
     or position(p1::text in public.buddy_list()::text) > 0 then raise exception 'BUDDY TEST T17 FAILED: stranger'; end if;
  v_ok := v_ok + 1;

  -- T18: the sheets. Both studied: flame shown +1 and "kept" once; at 6 stored + today = 7: "milestone" once; the
  -- finished break is shown once
  insert into public.study_daily (user_id, day, answers) values (s[2], today, 5);
  update public.kl_buddy_pairs set flame = 6, best_flame = 6, closed_through = today - 1 where id = p1;
  perform set_config('request.jwt.claims', json_build_object('sub', s[2], 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', s[2]::text, true);
  r := public.buddy_list();
  if not exists (select 1 from public.kl_streak_pause_days where day = today) then
    if r #> '{buddies,0,week}' ->> (extract(isodow from today)::int - 1) <> 'both' then raise exception 'BUDDY TEST T18 FAILED: week %', r; end if;
    if r #>> '{moments,0,type}' <> 'milestone' or (r #>> '{moments,0,n}')::int <> 7 or (r #>> '{buddies,0,flame}')::int <> 7 then
      raise exception 'BUDDY TEST T18 FAILED: %', r; end if;
    perform public.buddy_seen(p1, 'milestone', 7);
    if jsonb_array_length(public.buddy_list() -> 'moments') <> 0 then raise exception 'BUDDY TEST T18 FAILED: shown twice'; end if;
  end if;
  update public.kl_buddy_pairs set flame = 0, best_flame = 9, closed_through = today - 1 where id = p1;
  insert into public.kl_buddy_days values (p1, today - 2, false, false, 'broken', 9, 0);
  r := public.buddy_list();                                   -- 1 day after: not final yet, no "went out" sheet
  if not (r #>> '{buddies,0,checking}')::boolean or r::text like '%"broken"%' then raise exception 'BUDDY TEST T18 FAILED: not final %', r; end if;
  update public.kl_buddy_days set day = today - 3 where pair_id = p1 and day = today - 2;
  if not exists (select 1 from jsonb_array_elements(public.buddy_list() -> 'moments') e where e ->> 'type' = 'broken' and (e ->> 'best')::int = 9) then
    raise exception 'BUDDY TEST T18 FAILED: final break not shown'; end if;
  perform public.buddy_seen(p1, 'broken');
  if exists (select 1 from jsonb_array_elements(public.buddy_list() -> 'moments') e where e ->> 'type' = 'broken') then
    raise exception 'BUDDY TEST T18 FAILED: break shown twice'; end if;
  v_ok := v_ok + 1;

  -- T19: leaving is silent, the night job skips the pair, and the two may start again later with a new code
  r := public.buddy_leave(p1);
  if not (r ->> 'ok')::boolean or exists (select 1 from public.kl_buddy_pairs where id = p1 and (ended_at is null or end_reason <> 'left'))
     or exists (select 1 from public.kl_notif_sends where user_id in (s[1], s[2]) and created_at >= now()) then raise exception 'BUDDY TEST T19 FAILED: leave'; end if;
  insert into public.kl_buddy_invites (code, owner, day, expires_at) values ('FH-TESTCC', s[1], today - 5, now() + interval '1 hour');
  if not (public.buddy_accept('FH-TESTCC') ->> 'ok')::boolean then raise exception 'BUDDY TEST T19 FAILED: pair again'; end if;
  v_ok := v_ok + 1;

  -- T20: a block ends the pair, and a blocked student's code looks like a wrong code
  select id into p1 from public.kl_buddy_pairs where ended_at is null and user_a = least(s[1], s[2]) and user_b = greatest(s[1], s[2]);
  r := public.buddy_block(p1);
  if not (r ->> 'ok')::boolean or (select end_reason from public.kl_buddy_pairs where id = p1) is distinct from 'blocked' then
    raise exception 'BUDDY TEST T20 FAILED: block'; end if;
  insert into public.kl_buddy_invites (code, owner, day, expires_at) values ('FH-TESTDD', s[1], today - 5, now() + interval '1 hour');
  if public.buddy_accept('FH-TESTDD') ->> 'error' <> 'bad_code' then raise exception 'BUDDY TEST T20 FAILED: blocked code'; end if;
  v_ok := v_ok + 1;

  raise exception 'BUDDY TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
