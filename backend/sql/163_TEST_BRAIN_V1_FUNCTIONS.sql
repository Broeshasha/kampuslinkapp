-- 163_TEST_BRAIN_V1_FUNCTIONS.sql - run AFTER 161 (any time). Changes nothing: it ends with an error on purpose,
-- so the test switch and every test row are rolled back. Nothing deleted.
-- Expected last line: "BRAIN V1 FUNCTIONS TEST: ALL 10 PASSED (rolled back on purpose)".
do $t$
declare
  u uuid; o uuid; r jsonb; v_ok int := 0; v_mod bigint; v_bad bigint; rec record; v_items jsonb; v_big text;
begin
  if to_regprocedure('public.brain_save(jsonb)') is null
     or not has_function_privilege('authenticated', 'public.brain_save(jsonb)', 'execute') then
    raise exception 'BRAIN V1 FUNCTIONS TEST: 161 has not run (or was rolled back)'; end if;

  -- a student with at least one module (made a tester for this test only), and another student who is not a tester
  for rec in select p.id from public.profiles p order by p.id limit 200 loop
    perform set_config('request.jwt.claims', json_build_object('sub', rec.id, 'role', 'authenticated')::text, true);
    select t.id into v_mod from public.my_module_ids() as t(id) order by t.id limit 1;
    if v_mod is not null then u := rec.id; exit; end if;
  end loop;
  if u is null then raise exception 'BRAIN V1 FUNCTIONS TEST: needs a student with modules'; end if;
  select p.id into o from public.profiles p
   where p.id <> u and not exists (select 1 from public.content_v2_testers t where t.user_id = p.id) order by p.id limit 1;
  if o is null then raise exception 'BRAIN V1 FUNCTIONS TEST: needs a second student who is not a tester'; end if;
  v_bad := (select coalesce(max(m.id), 0) + 1000000 from public.study_modules m);   -- a module nobody studies
  insert into public.content_v2_testers (user_id, note) values (u, '163 test') on conflict (user_id) do nothing;

  -- T1: signed out = off, no error
  perform set_config('request.jwt.claims', '{}', true);
  perform set_config('request.jwt.claim.sub', '', true);
  if (public.brain_config() ->> 'enabled')::boolean or (public.brain_save('[]') ->> 'error') <> 'signed_out'
     or (public.brain_get_my_state() ->> 'error') <> 'signed_out' then
    raise exception 'BRAIN V1 FUNCTIONS TEST T1 FAILED: signed out'; end if;
  v_ok := v_ok + 1;

  -- T2: mode off = nobody, the save is refused
  update public.brain_settings set value = '"off"' where key = 'mode';
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  set local role authenticated;
  if (public.brain_config() ->> 'enabled')::boolean or (public.brain_save('[]') ->> 'error') <> 'off' then
    reset role; raise exception 'BRAIN V1 FUNCTIONS TEST T2 FAILED: mode off'; end if;
  reset role;
  v_ok := v_ok + 1;

  -- T3: mode testers = the tester only
  update public.brain_settings set value = '"testers"' where key = 'mode';
  set local role authenticated;
  r := public.brain_config();
  if not (r ->> 'enabled')::boolean or r ->> 'mode' <> 'testers' then
    reset role; raise exception 'BRAIN V1 FUNCTIONS TEST T3 FAILED: tester not on: %', r; end if;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated')::text, true);
  set local role authenticated;
  if (public.brain_config() ->> 'enabled')::boolean or (public.brain_save('[]') ->> 'error') <> 'off' then
    reset role; raise exception 'BRAIN V1 FUNCTIONS TEST T3 FAILED: a non-tester got the brain'; end if;
  reset role;
  v_ok := v_ok + 1;

  -- T4: higher rev replaces, same or lower rev keeps (retries are safe)
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := public.brain_save(jsonb_build_array(jsonb_build_object('kind', 'skill', 'module_id', v_mod, 'rev', 1, 'data', '{"v":1,"a":1}'::jsonb)));
  if r -> 'results' -> 0 ->> 'status' <> 'applied' then reset role; raise exception 'BRAIN V1 FUNCTIONS TEST T4 FAILED (rev 1): %', r; end if;
  r := public.brain_save(jsonb_build_array(jsonb_build_object('kind', 'skill', 'module_id', v_mod, 'rev', 1, 'data', '{"v":1,"a":9}'::jsonb)));
  if r -> 'results' -> 0 ->> 'status' <> 'kept' then reset role; raise exception 'BRAIN V1 FUNCTIONS TEST T4 FAILED (rev 1 again): %', r; end if;
  r := public.brain_save(jsonb_build_array(jsonb_build_object('kind', 'skill', 'module_id', v_mod, 'rev', 3, 'data', '{"v":1,"a":3}'::jsonb, 'build', 19)));
  if r -> 'results' -> 0 ->> 'status' <> 'applied' then reset role; raise exception 'BRAIN V1 FUNCTIONS TEST T4 FAILED (rev 3): %', r; end if;
  r := public.brain_save(jsonb_build_array(jsonb_build_object('kind', 'skill', 'module_id', v_mod, 'rev', 2, 'data', '{"v":1,"a":2}'::jsonb)));
  if r -> 'results' -> 0 ->> 'status' <> 'kept' then reset role; raise exception 'BRAIN V1 FUNCTIONS TEST T4 FAILED (rev 2 late): %', r; end if;
  reset role;
  if (select s.state ->> 'a' from public.brain_skill_state s where s.user_id = u and s.module_id = v_mod) <> '3'
     or (select s.app_build from public.brain_skill_state s where s.user_id = u and s.module_id = v_mod) <> 19 then
    raise exception 'BRAIN V1 FUNCTIONS TEST T4 FAILED: stored row is not rev 3'; end if;
  v_ok := v_ok + 1;

  -- T5: card memory: base64 only, 64 KB cap
  set local role authenticated;
  r := public.brain_save(jsonb_build_array(
         jsonb_build_object('kind', 'cards', 'module_id', v_mod, 'rev', 1, 'data', 'AAEC/w==', 'cards', 1, 'format', 1),
         jsonb_build_object('kind', 'cards', 'module_id', v_mod, 'rev', 2, 'data', 'not base64!'),
         jsonb_build_object('kind', 'cards', 'module_id', v_mod, 'rev', 3, 'data', repeat('A', 65537))));
  reset role;
  if r -> 'results' -> 0 ->> 'status' <> 'applied' or r -> 'results' -> 1 ->> 'why' <> 'invalid'
     or r -> 'results' -> 2 ->> 'why' <> 'too_big'
     or (select m.rev from public.brain_card_memory m where m.user_id = u and m.module_id = v_mod) <> 1 then
    raise exception 'BRAIN V1 FUNCTIONS TEST T5 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T6: a module outside the student's stream, bad items, unknown kind, too big state: refused one by one
  select string_agg(md5(g::text), '') into v_big from generate_series(1, 3000) g;
  set local role authenticated;
  r := public.brain_save(jsonb_build_array(
         jsonb_build_object('kind', 'skill', 'module_id', v_bad, 'rev', 1, 'data', '{}'::jsonb),
         jsonb_build_object('kind', 'skill', 'module_id', v_mod, 'rev', 0, 'data', '{}'::jsonb),
         jsonb_build_object('kind', 'skill', 'module_id', 'abc', 'rev', 9, 'data', '{}'::jsonb),
         jsonb_build_object('kind', 'skill', 'module_id', v_mod, 'rev', 9, 'data', '[1]'::jsonb),
         jsonb_build_object('kind', 'events', 'module_id', v_mod, 'rev', 9, 'data', '{}'::jsonb),
         jsonb_build_object('kind', 'skill', 'module_id', v_mod, 'rev', 9, 'data', jsonb_build_object('x', v_big))));
  reset role;
  if r -> 'results' -> 0 ->> 'why' <> 'not_in_module' or r -> 'results' -> 1 ->> 'why' <> 'invalid'
     or r -> 'results' -> 2 ->> 'status' <> 'rejected' or r -> 'results' -> 3 ->> 'why' <> 'invalid'
     or r -> 'results' -> 4 ->> 'why' <> 'unknown_kind' or r -> 'results' -> 5 ->> 'why' <> 'too_big'
     or exists (select 1 from public.brain_skill_state s where s.user_id = u and s.module_id = v_bad)
     or (select s.rev from public.brain_skill_state s where s.user_id = u and s.module_id = v_mod) <> 3 then
    raise exception 'BRAIN V1 FUNCTIONS TEST T6 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T7: more than 40 items = refused as a whole, nothing written
  select jsonb_agg(jsonb_build_object('kind', 'skill', 'module_id', v_mod, 'rev', 100 + g, 'data', '{}'::jsonb)) into v_items
    from generate_series(1, 41) g;
  set local role authenticated;
  r := public.brain_save(v_items);
  reset role;
  if r ->> 'error' <> 'invalid' or (select s.rev from public.brain_skill_state s where s.user_id = u and s.module_id = v_mod) <> 3 then
    raise exception 'BRAIN V1 FUNCTIONS TEST T7 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T8: restore gives the student's OWN rows only (another student's row is never returned)
  insert into public.brain_skill_state (user_id, module_id, state, rev) values (o, v_mod, '{"other":1}', 1);
  set local role authenticated;
  r := public.brain_get_my_state();
  reset role;
  if jsonb_array_length(r -> 'skills') <> 1 or r -> 'skills' -> 0 -> 'data' ->> 'a' <> '3'
     or jsonb_array_length(r -> 'cards') <> 1 or r -> 'cards' -> 0 ->> 'data' <> 'AAEC/w=='
     or r::text like '%"other"%' then
    raise exception 'BRAIN V1 FUNCTIONS TEST T8 FAILED: %', r; end if;
  set local role authenticated;
  r := public.brain_get_my_state(v_bad);
  reset role;
  if jsonb_array_length(r -> 'skills') <> 0 then raise exception 'BRAIN V1 FUNCTIONS TEST T8 FAILED (filter): %', r; end if;
  v_ok := v_ok + 1;

  -- T9: grants: anon cannot call, students cannot call the helper or read the tables
  if has_function_privilege('anon', 'public.brain_save(jsonb)', 'execute')
     or has_function_privilege('anon', 'public.brain_get_my_state(bigint)', 'execute')
     or has_function_privilege('authenticated', 'public._brain_on(uuid)', 'execute')
     or has_table_privilege('authenticated', 'public.brain_skill_state', 'select')
     or has_table_privilege('authenticated', 'public.brain_card_memory', 'select') then
    raise exception 'BRAIN V1 FUNCTIONS TEST T9 FAILED: grants too wide'; end if;
  v_ok := v_ok + 1;

  -- T10: sync_progress (all app versions) untouched
  if (select md5(replace(prosrc, chr(13), '')) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'sync_progress')
     <> '68d2ff090bb093fedc2111d464bdaa38' then
    raise exception 'BRAIN V1 FUNCTIONS TEST T10 FAILED: sync_progress changed'; end if;
  v_ok := v_ok + 1;

  raise exception 'BRAIN V1 FUNCTIONS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
