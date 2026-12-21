-- 189_TEST_GOD_JOURNEY.sql - run AFTER 188 (any time). Changes nothing (ends with an error on purpose, so every change
-- made by the test is rolled back: settings, ticks, decisions, milestones). Uses one existing admin and one student
-- account for a moment. Expected last line: "GOD JOURNEY TEST: ALL 10 PASSED (rolled back on purpose)".
do $t$
declare
  v_ok int := 0; v_admin uuid; v_student uuid; r jsonb; e text; f text; ids jsonb; k text := 'test-journey-key-0123456789-abcdef';
  qs jsonb := '[{"question": "Push the Night Battle earlier?", "options": ["21:00", "22:00"], "why": "players leave late"},
               {"question": "Next subject for new lessons?", "options": ["Physics", "Science", "French"]}]';
  monday date := date_trunc('week', public.algiers_today())::date;
begin
  select p.id into v_admin from public.profiles p where p.is_admin order by p.id limit 1;
  select p.id into v_student from public.profiles p where not coalesce(p.is_admin, false) order by p.id limit 1;
  if v_admin is null or v_student is null then raise exception 'GOD JOURNEY TEST FAILED (setup: need one admin and one student)'; end if;

  -- T1 grants: the 3 key functions = service_role ONLY (not anon, not students); admin functions not for anon; tables closed
  foreach f in array array['public.god_journey_public(text)', 'public.god_decision_propose(text, date, jsonb)',
                           'public.god_decision_answer(text, text, integer, bigint)'] loop
    if has_function_privilege('anon', f, 'execute') or has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception 'GOD JOURNEY TEST T1 FAILED (grants of %)', f;
    end if;
  end loop;
  if has_function_privilege('anon', 'public.god_journey_admin()', 'execute')
     or has_function_privilege('anon', 'public.god_decision_save(jsonb)', 'execute')
     or has_function_privilege('anon', 'public._god_week(date)', 'execute')
     or has_function_privilege('authenticated', 'public._god_key_ok(text)', 'execute')
     or has_table_privilege('anon', 'public.god_decisions', 'select') or has_table_privilege('authenticated', 'public.god_journey_settings', 'select') then
    raise exception 'GOD JOURNEY TEST T1 FAILED (grants)';
  end if;
  v_ok := v_ok + 1;

  -- T2 a student gets not_admin from every admin function
  perform set_config('request.jwt.claims', json_build_object('sub', v_student)::text, true);
  foreach f in array array['select public.god_journey_admin()', 'select public.god_journey_set(''enabled'', ''true'')',
      'select public.god_milestone_save(null, ''weekly_active'', 100, ''x'')', 'select public.god_decision_save(''{"question": "x"}'')'] loop
    e := null;
    begin execute f; exception when others then e := sqlerrm; end;
    if e is distinct from 'not_admin' then raise exception 'GOD JOURNEY TEST T2 FAILED: student ran "%" (%)', f, e; end if;
  end loop;
  v_ok := v_ok + 1;

  -- T3 off by default (or switched off): every key function says "off"
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin)::text, true);
  perform public.god_journey_set('enabled', 'false');
  if public.god_journey_public(k) ->> 'error' <> 'off' or public.god_decision_propose(k, monday, qs) ->> 'error' <> 'off'
     or public.god_decision_answer(k, 'x', 0, 1) ->> 'error' <> 'off' then
    raise exception 'GOD JOURNEY TEST T3 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T4 the admin sets it up; only a hash of the key is kept; every setting is in the audit
  if public.god_journey_set('key', '"short"') ->> 'error' <> 'bad_value'
     or public.god_journey_set('key', to_jsonb(k)) ->> 'ok' <> 'true'
     or public.god_journey_set('founder_chat_id', '123456789') ->> 'ok' <> 'true'
     or public.god_journey_set('enabled', 'true') ->> 'ok' <> 'true'
     or public.god_journey_set('tick:weekly_active', 'true') ->> 'ok' <> 'true'
     or public.god_journey_set('tick:decisions', 'true') ->> 'ok' <> 'true'
     or public.god_journey_set('tick:nobody', 'true') ->> 'error' <> 'bad_value' then
    raise exception 'GOD JOURNEY TEST T4 FAILED (set)'; end if;
  if (select value #>> '{}' from public.god_journey_settings where key = 'key_hash') !~ '^[0-9a-f]{64}$'
     or exists (select 1 from public.god_journey_settings where value::text like '%' || k || '%')
     or exists (select 1 from public.god_switch_audit where coalesce(new_value::text, '') like '%' || k || '%') then
    raise exception 'GOD JOURNEY TEST T4 FAILED (the key is stored in clear)'; end if;
  v_ok := v_ok + 1;

  -- T5 the public snapshot: wrong key = nothing; right key = ONLY ticked items, no ids, counts number / "<10"
  perform set_config('request.jwt.claims', '{"role": "anon"}', true);
  r := public.god_journey_public('wrong-key-wrong-key-wrong-key');
  if r <> '{"ok": false}'::jsonb then raise exception 'GOD JOURNEY TEST T5 FAILED (wrong key %)', r; end if;
  r := public.god_journey_public(k);
  if r ->> 'ok' <> 'true' or extract(isodow from (r ->> 'week_start')::date) <> 1 or (r ->> 'week_start')::date >= monday then
    raise exception 'GOD JOURNEY TEST T5 FAILED (%)', left(r::text, 200); end if;
  if exists (select 1 from jsonb_array_elements(r -> 'numbers') x where x.value ->> 'id' <> 'weekly_active')
     or exists (select 1 from jsonb_array_elements(r -> 'history') x where x.value ->> 'id' <> 'weekly_active')
     or jsonb_array_length(r -> 'switches_changed') > 0 or jsonb_array_length(r -> 'problems_fixed') > 0
     or jsonb_array_length(r -> 'milestones') > 0 then
    raise exception 'GOD JOURNEY TEST T5 FAILED (an unticked item left God mode)'; end if;
  if exists (select 1 from jsonb_array_elements(r -> 'numbers') x where jsonb_typeof(x.value -> 'value') not in ('number', 'null')
               and x.value -> 'value' <> '"<10"'::jsonb)
     or r::text ~* '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}' then
    raise exception 'GOD JOURNEY TEST T5 FAILED (privacy)'; end if;
  v_ok := v_ok + 1;

  -- T6 Monday questions: only a Monday, 2-3 options, the same week again = the same ids
  if public.god_decision_propose(k, monday + 1, qs) ->> 'error' <> 'bad_week'
     or public.god_decision_propose(k, monday, '[{"question": "x", "options": ["a"]}]') ->> 'error' <> 'bad_questions'
     or public.god_decision_propose(k, monday, '[{"question": "x", "options": ["a","b","c","d"]}]') ->> 'error' <> 'bad_questions'
     or public.god_decision_propose('wrong-key-wrong-key-wrong-key', monday, qs) ->> 'ok' <> 'false' then
    raise exception 'GOD JOURNEY TEST T6 FAILED (checks)'; end if;
  r := public.god_decision_propose(k, monday, qs);
  ids := r -> 'ids';
  if r ->> 'ok' <> 'true' or jsonb_array_length(ids) <> 2 or exists (select 1 from jsonb_array_elements_text(ids) x where x.value !~ '^[A-Za-z0-9_-]{1,40}$')
     or public.god_decision_propose(k, monday, qs) -> 'ids' <> ids then
    raise exception 'GOD JOURNEY TEST T6 FAILED (%)', r; end if;
  v_ok := v_ok + 1;

  -- T7 the answer: only from the founder's chat id, with the key, a real option
  if public.god_decision_answer(k, ids ->> 0, 0, 999) ->> 'error' <> 'not_founder'
     or public.god_decision_answer('wrong-key-wrong-key-wrong-key', ids ->> 0, 0, 123456789) ->> 'ok' <> 'false'
     or public.god_decision_answer(k, ids ->> 0, 2, 123456789) ->> 'error' <> 'bad_option'
     or public.god_decision_answer(k, 'q_nothere', 0, 123456789) ->> 'error' <> 'unknown_id' then
    raise exception 'GOD JOURNEY TEST T7 FAILED (checks)'; end if;
  r := public.god_decision_answer(k, ids ->> 0, 1, 123456789);
  if r ->> 'option' <> '22:00' or (select choice from public.god_decisions where id = ids ->> 0) <> 1 then
    raise exception 'GOD JOURNEY TEST T7 FAILED (%)', r; end if;
  v_ok := v_ok + 1;

  -- T8 the decision log: a chosen decision leaves God mode only when the founder ticks it public
  r := public.god_journey_public(k);
  if jsonb_array_length(r -> 'decisions') <> 0 then raise exception 'GOD JOURNEY TEST T8 FAILED (not public yet)'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin)::text, true);
  if public.god_decision_save(jsonb_build_object('id', ids ->> 0, 'why', 'test', 'public', true, 'outcome', 'more players')) ->> 'ok' <> 'true'
     or public.god_decision_save('{"question": ""}') ->> 'error' <> 'bad_value'
     or public.god_decision_save(jsonb_build_object('id', ids ->> 1, 'choice', 3)) ->> 'error' <> 'bad_option' then
    raise exception 'GOD JOURNEY TEST T8 FAILED (save)'; end if;
  r := public.god_journey_public(k);
  if (r -> 'decisions' -> 0 ->> 'title') <> 'Push the Night Battle earlier? -> 22:00' or (r -> 'decisions' -> 0 ->> 'outcome') <> 'more players' then
    raise exception 'GOD JOURNEY TEST T8 FAILED (%)', r -> 'decisions'; end if;
  r := public.god_decision_save('{"question": "Start a TikTok?", "options": ["yes", "later"], "choice": 1}');
  if r ->> 'ok' <> 'true' or (select source from public.god_decisions where id = r ->> 'id') <> 'founder' then
    raise exception 'GOD JOURNEY TEST T8 FAILED (new)'; end if;
  v_ok := v_ok + 1;

  -- T9 milestones: only number items, threshold 1..100 000 000, a title
  if public.god_milestone_save(null, 'weekly_active', 100, 'First 100 weekly students') ->> 'ok' <> 'true'
     or public.god_milestone_save(null, 'decisions', 100, 'x') ->> 'error' <> 'bad_value'
     or public.god_milestone_save(null, 'weekly_active', 0, 'x') ->> 'error' <> 'bad_value'
     or public.god_milestone_save(null, 'weekly_active', 5, '') ->> 'error' <> 'bad_value'
     or jsonb_array_length(public.god_journey_admin() -> 'milestones') < 1 then
    raise exception 'GOD JOURNEY TEST T9 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T10 the off switch stops everything at once
  perform public.god_journey_set('enabled', 'false');
  if public.god_journey_public(k) ->> 'error' <> 'off' or public.god_decision_answer(k, ids ->> 1, 0, 123456789) ->> 'error' <> 'off' then
    raise exception 'GOD JOURNEY TEST T10 FAILED'; end if;
  v_ok := v_ok + 1;

  raise exception 'GOD JOURNEY TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
