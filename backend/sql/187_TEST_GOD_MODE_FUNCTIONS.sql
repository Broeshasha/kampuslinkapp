-- 187_TEST_GOD_MODE_FUNCTIONS.sql - run AFTER 186 (any time). Changes nothing (ends with an error on purpose, so
-- every change made by the test is rolled back: switch values, audit rows, saved days). Uses one existing admin
-- account and one existing student account for a moment.
-- Expected last line: "GOD FUNCTIONS TEST: ALL 12 PASSED (rolled back on purpose)".
do $t$
declare
  v_kinds text[] := array['card', 'question', 'set', 'lesson', 'block', 'practice', 'exam'];
  v_reasons text[] := array['wrong_answer', 'typo', 'unclear', 'translation', 'other'];
  v_ok int := 0; v_admin uuid; v_student uuid; r jsonb; f text; e text; n int; wk date;
  admin_fns text[] := array['select public.god_today()', 'select public.god_days(30)', 'select public.god_system()',
    'select public.god_switches()', 'select public.god_set_switch(''home_ranker'', ''"off"'')',
    'select public.god_set_manual(''play_installs:2026-12-14'', ''5'')', 'select public.god_refresh()'];
begin
  select p.id into v_admin from public.profiles p where p.is_admin order by p.id limit 1;
  select p.id into v_student from public.profiles p where not coalesce(p.is_admin, false) order by p.id limit 1;
  if v_admin is null or v_student is null then raise exception 'GOD FUNCTIONS TEST FAILED (setup: need one admin and one student)'; end if;

  -- T1: grants: anon can call nothing; the job function is service-only; tables stay closed
  foreach f in array array['public.god_today()', 'public.god_days(integer)', 'public.god_system()', 'public.god_switches()',
      'public.god_set_switch(text, jsonb, text)', 'public.god_set_manual(text, jsonb)', 'public.god_refresh(date)',
      'public.god_compute_day(date, boolean, text)', 'public._god_active(date, date)', 'public._god_switch_value(text)'] loop
    if has_function_privilege('anon', f, 'execute') then raise exception 'GOD FUNCTIONS TEST T1 FAILED: anon can call %', f; end if;
  end loop;
  if has_function_privilege('authenticated', 'public.god_compute_day(date, boolean, text)', 'execute')
     or has_function_privilege('authenticated', 'public._god_active(date, date)', 'execute') then
    raise exception 'GOD FUNCTIONS TEST T1 FAILED: students can call an inner function';
  end if;
  -- (and the signed-in role can reach the admin functions: the guard inside decides; after the rollback it cannot)
  if not has_function_privilege('authenticated', 'public.god_today()', 'execute')
     or not has_function_privilege('authenticated', 'public.god_set_switch(text, jsonb, text)', 'execute') then
    raise exception 'GOD FUNCTIONS TEST T1 FAILED: God mode functions are not callable (186 not run or rolled back)';
  end if;
  v_ok := v_ok + 1;

  -- T2: a student gets "not_admin" from every admin function
  perform set_config('request.jwt.claims', json_build_object('sub', v_student)::text, true);
  foreach f in array admin_fns loop
    e := null;
    begin execute f; exception when others then e := sqlerrm; end;
    if e is distinct from 'not_admin' then raise exception 'GOD FUNCTIONS TEST T2 FAILED: student ran "%" (%)', f, e; end if;
  end loop;
  v_ok := v_ok + 1;

  -- T3: signed out (anon claims) gets "not_admin" too
  perform set_config('request.jwt.claims', '{"role": "anon"}', true);
  foreach f in array admin_fns loop
    e := null;
    begin execute f; exception when others then e := sqlerrm; end;
    if e is distinct from 'not_admin' then raise exception 'GOD FUNCTIONS TEST T3 FAILED: signed out ran "%" (%)', f, e; end if;
  end loop;
  v_ok := v_ok + 1;

  -- T4: the admin reads: today tiles, system, switches (7, each with values + danger + back)
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin)::text, true);
  r := public.god_today();
  if r ->> 'ok' <> 'true' or not (r ? 'new_today' and r ? 'active_today' and r ? 'active_week' and r ? 'd7') then
    raise exception 'GOD FUNCTIONS TEST T4 FAILED (today %)', left(r::text, 200); end if;
  r := public.god_system();
  if r ->> 'ok' <> 'true' or (r ->> 'db_bytes')::bigint <= 0 then raise exception 'GOD FUNCTIONS TEST T4 FAILED (system)'; end if;
  r := public.god_switches();
  if jsonb_array_length(r -> 'switches') <> 7
     or exists (select 1 from jsonb_array_elements(r -> 'switches') s where not (s ? 'values' and s ? 'danger' and s ? 'back')) then
    raise exception 'GOD FUNCTIONS TEST T4 FAILED (switches)'; end if;
  v_ok := v_ok + 1;

  -- T5: the whitelist: unknown keys and values are refused; stage4 "auto" is refused; danger needs exactly YES
  if public.god_set_switch('push_enabled', '"on"') ->> 'error' <> 'unknown_key'
     or public.god_set_switch('videos', '"on"') ->> 'error' <> 'unknown_key'
     or public.god_set_switch('home_ranker', '"maybe"') ->> 'error' <> 'bad_value'
     or public.god_set_switch('stage4_models', '"auto"') ->> 'error' <> 'bad_value'
     or public.god_set_switch('content_v2_percent', '33') ->> 'error' <> 'bad_value'
     or public.god_set_switch('brain_mode', '"on"') ->> 'error' <> 'type_yes'
     or public.god_set_switch('brain_mode', '"on"', 'yes') ->> 'error' <> 'type_yes'
     or public.god_set_switch('notif_v2_mode', '"off"', 'Y') ->> 'error' <> 'type_yes'
     or public.god_set_switch('content_v2_percent', '0') ->> 'error' <> 'type_yes' then
    raise exception 'GOD FUNCTIONS TEST T5 FAILED';
  end if;
  v_ok := v_ok + 1;

  -- T6: a change writes the value + one audit row (admin, old, new)
  n := (select count(*) from public.god_switch_audit);
  r := public.god_set_switch('home_ranker', '"on"');
  if r ->> 'ok' <> 'true' or r -> 'new' <> '"on"'::jsonb
     or (select value from public.brain_settings where key = 'home_ranker') <> '"on"'::jsonb then
    raise exception 'GOD FUNCTIONS TEST T6 FAILED (%)', r; end if;
  if (select count(*) from public.god_switch_audit) <> n + 1
     or not exists (select 1 from public.god_switch_audit a where a.admin_id = v_admin and a.key = 'home_ranker'
                     and a.new_value = '"on"'::jsonb and a.old_value is not distinct from r -> 'old') then
    raise exception 'GOD FUNCTIONS TEST T6 FAILED (audit)'; end if;
  v_ok := v_ok + 1;

  -- T7: notif_v2_mode = the 157 pair: off -> old NB reminder on; on -> old NB reminder off; 2 audit rows each
  n := (select count(*) from public.god_switch_audit);
  r := public.god_set_switch('notif_v2_mode', '"off"', 'YES');
  if r ->> 'ok' <> 'true' or (select value ->> 'mode' from public.app_config where key = 'notif_v2') <> 'off'
     or (select value -> 'enabled' from public.app_config where key = 'nb_server_reminder') <> 'true'::jsonb
     or (select count(*) from public.god_switch_audit) <> n + 2 then
    raise exception 'GOD FUNCTIONS TEST T7 FAILED (off %)', r; end if;
  r := public.god_set_switch('notif_v2_mode', '"on"', 'YES');
  if (select value ->> 'mode' from public.app_config where key = 'notif_v2') <> 'on'
     or (select value -> 'enabled' from public.app_config where key = 'nb_server_reminder') <> 'false'::jsonb then
    raise exception 'GOD FUNCTIONS TEST T7 FAILED (on)'; end if;
  v_ok := v_ok + 1;

  -- T8: the Play installs field: Mondays only, whole numbers 0..10 000 000
  wk := date_trunc('week', public.algiers_today())::date;
  r := public.god_set_manual('play_installs:' || wk, '120');
  if r ->> 'ok' <> 'true' then raise exception 'GOD FUNCTIONS TEST T8 FAILED (%)', r; end if;
  if public.god_set_manual('play_installs:' || (wk + 1), '120') ->> 'error' <> 'bad_week'
     or public.god_set_manual('play_installs:' || wk, '-1') ->> 'error' <> 'bad_value'
     or public.god_set_manual('play_installs:' || wk, '1.5') ->> 'error' <> 'bad_value'
     or public.god_set_manual('notes', '"hi"') ->> 'error' <> 'unknown_key'
     or (public.god_days(7) -> 'manual' -> ('play_installs:' || wk)) <> '120'::jsonb then
    raise exception 'GOD FUNCTIONS TEST T8 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T9: the "<10" rule + no ids anywhere in what the admin reads
  if public._god_k(0) <> '0'::jsonb or public._god_k(1) <> '"<10"'::jsonb or public._god_k(9) <> '"<10"'::jsonb
     or public._god_k(10) <> '10'::jsonb or public._god_pct(5, 9) <> 'null'::jsonb or public._god_pct(5, 10) <> '50.0'::jsonb then
    raise exception 'GOD FUNCTIONS TEST T9 FAILED (rule)'; end if;
  r := public.god_compute_day(public.algiers_today() - 1, true, 'job');
  if r ->> 'ok' <> 'true' then raise exception 'GOD FUNCTIONS TEST T9 FAILED (compute %)', r; end if;
  if (public.god_days(30)::text || public.god_today()::text || public.god_system()::text)
       ~* '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' then
    raise exception 'GOD FUNCTIONS TEST T9 FAILED (an id is visible)'; end if;
  v_ok := v_ok + 1;

  -- T10: "Compute now" works once, then waits 10 minutes
  r := public.god_refresh();
  if r ->> 'ok' <> 'true' then raise exception 'GOD FUNCTIONS TEST T10 FAILED (first %)', r; end if;
  r := public.god_refresh();
  if r ->> 'error' is distinct from 'too_soon'
     or not exists (select 1 from public.god_daily where day = public.algiers_today() and computed_by = 'founder') then
    raise exception 'GOD FUNCTIONS TEST T10 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T11: notif_planner accepts "shadow" (the production value), shows it, and "shadow" is the way back
  r := public.god_set_switch('notif_planner', '"rules_v1"');
  r := public.god_set_switch('notif_planner', '"shadow"');
  if r ->> 'ok' <> 'true' or r -> 'new' <> '"shadow"'::jsonb
     or not exists (select 1 from jsonb_array_elements(public.god_switches() -> 'switches') s
                     where s.value ->> 'key' = 'notif_planner' and s.value -> 'value' = '"shadow"'::jsonb
                       and s.value -> 'back' = '"shadow"'::jsonb and s.value -> 'values' = '["rules_v1", "shadow", "brain_v1"]'::jsonb)
     or public.god_set_switch('notif_planner', '"auto"') ->> 'error' <> 'bad_value' then
    raise exception 'GOD FUNCTIONS TEST T11 FAILED (%)', r; end if;
  v_ok := v_ok + 1;

  -- T12: top reported = CONTENT only. A report about a user / a post / a chat message never appears, a typed reason
  -- never appears (only the fixed list), the free-text note never appears.
  -- Each insert the live table may refuse (CHECK rules) is in its own block: a refused row cannot exist at all.
  begin
    insert into public.reports (reporter_id, target_type, target_id, reason, created_at)
      values (v_admin, 'user', v_student::text, 'GODTEST typed reason', now() - interval '1 day');
  exception when others then null;
  end;
  begin
    insert into public.content_reports (user_id, target_type, target_id, reason, note, created_at) values
      (v_admin,   'user', v_student::text, 'GODTEST typed reason', 'GODTEST note', now() - interval '1 day'),
      (v_admin,   'post', '1',             'GODTEST typed reason', 'GODTEST note', now() - interval '1 day'),
      (v_student, 'post', '1',             'GODTEST typed reason', 'GODTEST note', now() - interval '1 day');
  exception when others then null;  -- the live table may refuse these kinds: then they cannot exist at all
  end;
  begin
    insert into public.content_reports (user_id, target_type, target_id, reason, note, created_at) values
      (v_admin,   'question', '987654321', 'GODTEST typed reason', 'GODTEST note', now() - interval '1 day');
  exception when others then null;  -- live: reason is CHECKed to the fixed list
  end;
  -- A valid content report (fixed reason) with a typed note: it may be listed, but the note never.
  insert into public.content_reports (user_id, target_type, target_id, reason, note, created_at) values
    (v_admin,   'question', '987654321', 'typo', 'GODTEST note', now() - interval '1 day'),
    (v_student, 'question', '987654321', 'typo', 'GODTEST note', now() - interval '1 day')
  on conflict do nothing;
  r := public.god_compute_day(public.algiers_today() - 1, true, 'job');
  r := (select g.data -> 'snapshot' -> 'top_reported' from public.god_daily g where g.day = public.algiers_today() - 1);
  if r is null or jsonb_typeof(r) <> 'array'
     or exists (select 1 from jsonb_array_elements(r) x
                 where not (x.value ->> 'kind' = any (v_kinds)) or not (x.value ->> 'reason' = any (v_reasons)))
     or r::text ~ 'GODTEST' or (public.god_days(30)::text ~ 'GODTEST') then
    raise exception 'GOD FUNCTIONS TEST T12 FAILED (%)', left(r::text, 300); end if;
  v_ok := v_ok + 1;

  raise exception 'GOD FUNCTIONS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
