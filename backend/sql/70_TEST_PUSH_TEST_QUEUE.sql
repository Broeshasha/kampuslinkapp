-- KAMPUSLINK FILE 70: test of 69. Rolls back (raises on purpose). Expected: "70 ALL 6 PASSED (rolled back)".
do $$
declare u uuid; b jsonb; ok int := 0; msg text;
begin
  select id into u from public.profiles order by id limit 1;
  delete from public.kl_push_testers;
  delete from public.kl_push_test_requests;
  insert into public.push_tokens (token, user_id) values ('test-token-69-aaaaaaaaaaaaaaaa', u)
    on conflict (token) do update set user_id = u, updated_at = now();

  -- T1 no tester -> nothing queued
  msg := public.push_test_now();
  if msg like 'No tester%' and not exists (select 1 from public.kl_push_test_requests) then ok := ok + 1;
  else raise exception 'T1 %', msg; end if;
  -- T2 tester -> request queued, Worker gets the tester token once
  insert into public.kl_push_testers (user_id) values (u);
  msg := public.push_test_now();
  b := public.push_test_due();
  if msg like 'OK%' and jsonb_array_length(b -> 'ids') = 1
     and b -> 'targets' -> 0 -> 'tokens' ? 'test-token-69-aaaaaaaaaaaaaaaa' then ok := ok + 1;
  else raise exception 'T2 % %', msg, b; end if;
  -- T3 picked once only
  if jsonb_array_length(public.push_test_due() -> 'ids') = 0 then ok := ok + 1; else raise exception 'T3'; end if;
  -- T4 result written
  perform public.push_test_done(array(select (jsonb_array_elements_text(b -> 'ids'))::bigint), 'sent 1 failed 0');
  if (select result from public.kl_push_test_requests order by id desc limit 1) = 'sent 1 failed 0' then ok := ok + 1;
  else raise exception 'T4'; end if;
  -- T5 a request older than 1 hour never fires
  insert into public.kl_push_test_requests (requested_at) values (now() - interval '2 hours');
  b := public.push_test_due();                       -- call first: a sub-select in the same IF runs before it
  if jsonb_array_length(b -> 'ids') = 0
     and (select result from public.kl_push_test_requests order by id desc limit 1) like 'expired%' then ok := ok + 1;
  else raise exception 'T5'; end if;
  -- T6 students cannot call anything
  if not has_function_privilege('authenticated', 'public.push_test_now()', 'execute')
     and not has_function_privilege('authenticated', 'public.push_test_due()', 'execute')
     and not has_function_privilege('anon', 'public.push_test_done(bigint[], text)', 'execute')
     and not has_table_privilege('authenticated', 'public.kl_push_test_requests', 'select') then ok := ok + 1;
  else raise exception 'T6'; end if;

  raise exception '70 ALL % PASSED (rolled back)', ok;
end $$;
