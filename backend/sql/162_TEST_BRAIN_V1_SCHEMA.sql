-- 162_TEST_BRAIN_V1_SCHEMA.sql - run AFTER 160 (any time). Changes nothing: it ends with an error on purpose,
-- so every test row is rolled back. Nothing deleted.
-- Expected last line: "BRAIN V1 SCHEMA TEST: ALL 6 PASSED (rolled back on purpose)".
do $t$
declare
  u uuid; v_ok int := 0; v_err text; v_big text;
begin
  if to_regclass('public.brain_skill_state') is null or to_regclass('public.brain_card_memory') is null then
    raise exception 'BRAIN V1 SCHEMA TEST: 160 has not run (no brain tables)'; end if;
  if (select value #>> '{}' from public.brain_settings where key = 'mode') is null then
    raise exception 'BRAIN V1 SCHEMA TEST: 160 has not run (no brain switch)'; end if;
  if has_table_privilege('authenticated', 'public.brain_skill_state', 'select') then
    raise exception 'BRAIN V1 SCHEMA TEST: students can read brain_skill_state (rolled back or grants too wide)'; end if;
  select p.id into u from public.profiles p order by p.id limit 1;
  if u is null then raise exception 'BRAIN V1 SCHEMA TEST: needs 1 profile'; end if;

  -- T1: a normal row goes in (both tables)
  insert into public.brain_skill_state (user_id, module_id, state, rev) values (u, -162001, '{"v":1,"s":{"C1.1":[0.4,3]}}', 1);
  insert into public.brain_card_memory (user_id, module_id, mem, cards, rev) values (u, -162001, 'AAEC/w==', 1, 1);
  v_ok := v_ok + 1;

  -- T2: state must be an object
  begin
    insert into public.brain_skill_state (user_id, module_id, state) values (u, -162002, '[1,2]');
    raise exception 'BRAIN V1 SCHEMA TEST T2 FAILED: an array was accepted';
  exception when check_violation then v_ok := v_ok + 1;
  end;

  -- T3: a state over 64 KB is refused (random text does not compress)
  select string_agg(md5(g::text), '') into v_big from generate_series(1, 3000) g;   -- ~96 KB
  begin
    insert into public.brain_skill_state (user_id, module_id, state) values (u, -162003, jsonb_build_object('x', v_big));
    raise exception 'BRAIN V1 SCHEMA TEST T3 FAILED: a 96 KB state was accepted';
  exception when check_violation then v_ok := v_ok + 1;
  end;

  -- T4: card memory must be base64 and at most 64 KB
  begin
    insert into public.brain_card_memory (user_id, module_id, mem) values (u, -162004, 'not base64!');
    raise exception 'BRAIN V1 SCHEMA TEST T4 FAILED: bad text accepted';
  exception when check_violation then null;
  end;
  begin
    insert into public.brain_card_memory (user_id, module_id, mem) values (u, -162005, repeat('A', 65537));
    raise exception 'BRAIN V1 SCHEMA TEST T4 FAILED: 65,537 bytes accepted';
  exception when check_violation then null;
  end;
  v_ok := v_ok + 1;

  -- T5: one row per student x module
  begin
    insert into public.brain_skill_state (user_id, module_id, state) values (u, -162001, '{}');
    raise exception 'BRAIN V1 SCHEMA TEST T5 FAILED: a second row for the same module';
  exception when unique_violation then v_ok := v_ok + 1;
  end;

  -- T6: students (and guests) cannot read or write the tables directly; RLS is on
  if has_table_privilege('authenticated', 'public.brain_card_memory', 'select')
     or has_table_privilege('authenticated', 'public.brain_skill_state', 'insert')
     or has_table_privilege('anon', 'public.brain_skill_state', 'select')
     or has_table_privilege('anon', 'public.brain_card_memory', 'insert')
     or not (select relrowsecurity from pg_class where oid = 'public.brain_skill_state'::regclass)
     or has_table_privilege('authenticated', 'public.brain_settings', 'select')
     or not (select relrowsecurity from pg_class where oid = 'public.brain_card_memory'::regclass)
     or exists (select 1 from public.app_config where key like 'brain%') then
    raise exception 'BRAIN V1 SCHEMA TEST T6 FAILED: grants too wide, RLS off, or a brain key in app_config'; end if;
  v_ok := v_ok + 1;

  raise exception 'BRAIN V1 SCHEMA TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
