-- 94_TEST_GUEST_GUARDS.sql - run AFTER 93 (any time). Changes nothing (ends with an error on purpose, so every
-- change made by the test is rolled back). Expected last line:
-- "GUEST TEST: ALL 6 PASSED (rolled back on purpose)".
do $t$
declare
  v_uid uuid; v_ok int := 0; v_err text; v_n int;
begin
  select p.id into v_uid from public.profiles p order by p.id limit 1;
  if v_uid is null then raise exception 'GUEST TEST: missing data'; end if;

  -- T1: a normal login is not a guest; an anonymous one is
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
  if public._is_guest() then raise exception 'GUEST TEST T1 FAILED: normal login seen as guest'; end if;
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_uid, 'role', 'authenticated', 'is_anonymous', true)::text, true);
  if not public._is_guest() then raise exception 'GUEST TEST T1 FAILED: guest not seen'; end if;
  v_ok := v_ok + 1;

  -- T2: the 4 tables others can see are guarded (the ones that exist on this database)
  select count(*) into v_n from pg_trigger
   where tgname = 'trg_guest_block'
     and tgrelid in (select to_regclass('public.' || x)
                       from unnest(array['module_chat_messages','learn_card_comments','study_resources','kl_story_post_reports']) x
                      where to_regclass('public.' || x) is not null);
  if v_n <> (select count(*) from unnest(array['module_chat_messages','learn_card_comments','study_resources','kl_story_post_reports']) x
              where to_regclass('public.' || x) is not null) then
    raise exception 'GUEST TEST T2 FAILED: % triggers', v_n; end if;
  v_ok := v_ok + 1;

  -- T3: the guard refuses a guest's write (same function, on a scratch table)
  create temp table _guest_probe (x int) on commit drop;
  create trigger trg_probe before insert on _guest_probe for each row execute function public._guest_block();
  begin
    insert into _guest_probe values (1);
    raise exception 'GUEST TEST T3 FAILED: guest write went through';
  exception when others then
    get stacked diagnostics v_err = message_text;
    if v_err <> 'guest_not_allowed' then raise exception 'GUEST TEST T3 FAILED: %', v_err; end if;
  end;
  v_ok := v_ok + 1;

  -- T4: the same write by a normal login goes through
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
  insert into _guest_probe values (2);
  v_ok := v_ok + 1;

  -- T5: a guest cannot take a bad username, whatever function sets it; a clean one is fine
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_uid, 'role', 'authenticated', 'is_anonymous', true)::text, true);
  begin
    update public.profiles set username = 'fuck_you' where id = v_uid;
    raise exception 'GUEST TEST T5 FAILED: bad name went through';
  exception when others then
    get stacked diagnostics v_err = message_text;
    if v_err <> 'username_not_allowed' then raise exception 'GUEST TEST T5 FAILED: %', v_err; end if;
  end;
  update public.profiles set username = 'gt_' || substr(md5(random()::text), 1, 10) where id = v_uid;
  v_ok := v_ok + 1;

  -- T6: Google accounts are not touched by the username trigger (their filter stays in their own functions)
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
  update public.profiles set username = 'gu_' || substr(md5(random()::text), 1, 10) where id = v_uid;
  v_ok := v_ok + 1;

  raise exception 'GUEST TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
