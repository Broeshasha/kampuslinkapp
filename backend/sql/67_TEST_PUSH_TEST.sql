-- KAMPUSLINK FILE 67: test of 66. Rolls back (raises on purpose). Expected: "67 ALL 7 PASSED (rolled back)".
-- Safe on production: everything it touches is undone by the final raise.
do $$
declare u uuid; v uuid; b jsonb; ok int := 0;
begin
  select id into u from public.profiles order by id limit 1;
  select id into v from public.profiles where id <> u order by id limit 1;
  delete from public.kl_push_testers;                 -- (rolled back at the end)
  delete from public.kl_push_test_log;
  insert into public.push_tokens (token, user_id) values ('test-token-66-aaaaaaaaaaaaaaaa', u)
    on conflict (token) do update set user_id = u, updated_at = now();

  -- T1 a student who is not a tester gets nothing
  b := public.push_test_targets(u, 'app');
  if b ->> 'error' = 'not_tester' then ok := ok + 1; else raise exception 'T1 %', b; end if;
  -- T2 PC script with no tester at all
  b := public.push_test_targets(null, 'pc');
  if b ->> 'error' = 'no_tester' then ok := ok + 1; else raise exception 'T2 %', b; end if;
  -- T3 tester gets own tokens
  insert into public.kl_push_testers (user_id) values (u);
  b := public.push_test_targets(u, 'app');
  if (b ->> 'ok')::boolean and b -> 'targets' -> 0 -> 'tokens' ? 'test-token-66-aaaaaaaaaaaaaaaa'
    then ok := ok + 1; else raise exception 'T3 %', b; end if;
  -- T4 not twice within 20 seconds (app and PC)
  if public.push_test_targets(u, 'app') ->> 'error' = 'too_soon'
     and public.push_test_targets(null, 'pc') ->> 'error' = 'too_soon' then ok := ok + 1; else raise exception 'T4'; end if;
  -- T5 after 20 seconds: PC script reaches every tester, and only testers
  update public.kl_push_test_log set at = now() - interval '1 minute';
  b := public.push_test_targets(null, 'pc');
  if (b ->> 'ok')::boolean and jsonb_array_length(b -> 'targets') = 1 then ok := ok + 1; else raise exception 'T5 %', b; end if;
  -- T6 another student is still not a tester
  if v is null or public.push_test_targets(v, 'app') ->> 'error' = 'not_tester' then ok := ok + 1; else raise exception 'T6'; end if;
  -- T7 students cannot call it or read the tables
  if not has_function_privilege('authenticated', 'public.push_test_targets(uuid, text)', 'execute')
     and not has_function_privilege('anon', 'public.push_test_targets(uuid, text)', 'execute')
     and not has_table_privilege('authenticated', 'public.kl_push_testers', 'select')
     and not has_table_privilege('anon', 'public.kl_push_test_log', 'select') then ok := ok + 1;
  else raise exception 'T7'; end if;

  raise exception '67 ALL % PASSED (rolled back)', ok;
end $$;
