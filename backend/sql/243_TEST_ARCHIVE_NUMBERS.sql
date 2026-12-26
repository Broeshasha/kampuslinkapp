-- 243_TEST_ARCHIVE_NUMBERS.sql - run AFTER 242. Changes nothing: it ends with an error on purpose (all rolled back).
-- It uses two made-up accounts that exist only inside this test. No real student is touched.
-- Expected last line: "ARCHIVE NUMBERS TEST: ALL 5 PASSED (rolled back on purpose)"
do $t$
declare v_ok int := 0; a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); na bigint; nb bigint; n int; n0 int; bad boolean;
begin
  if to_regprocedure('public.archive_numbers_make(text, date, date)') is null then raise exception 'ARCHIVE NUMBERS TEST T1 FAILED: 242 has not run'; end if;
  -- T1: students cannot read the table or call the function
  if has_table_privilege('anon', 'public.kl_archive_numbers', 'select') or has_table_privilege('authenticated', 'public.kl_archive_numbers', 'select')
     or has_function_privilege('anon', 'public.archive_numbers_make(text, date, date)', 'execute')
     or has_function_privilege('authenticated', 'public.archive_numbers_make(text, date, date)', 'execute')
     or not has_function_privilege('service_role', 'public.archive_numbers_make(text, date, date)', 'execute')
     or not (select relrowsecurity from pg_class where oid = 'public.kl_archive_numbers'::regclass)
     or exists (select 1 from pg_policy where polrelid = 'public.kl_archive_numbers'::regclass) then raise exception 'ARCHIVE NUMBERS TEST T1 FAILED'; end if;
  v_ok := v_ok + 1;
  insert into auth.users (id) values (a), (b);
  insert into public.profiles (id) values (a), (b) on conflict (id) do nothing;
  insert into public.kl_push_log (user_id, day, step, sent_at) values (a, '2001-01-10', 1, '2001-01-10 10:00+00'), (a, '2001-02-10', 1, '2001-02-10 10:00+00'), (b, '2001-02-28', 1, '2001-02-28 23:59:59+00');
  select count(*) into n0 from public.kl_archive_numbers;
  -- T2: only students with rows in these days get a number; asking again makes nothing
  n := public.archive_numbers_make('kl_push_log', '2001-01-01', '2001-01-31');
  if n <> 1 or public.archive_numbers_make('kl_push_log', '2001-01-01', '2001-01-31') <> 0 then raise exception 'ARCHIVE NUMBERS TEST T2 FAILED: %', n; end if;
  select num into na from public.kl_archive_numbers where user_id = a;
  if na is null or na < 0 or na >= 4503599627370496 or exists (select 1 from public.kl_archive_numbers where user_id = b) then raise exception 'ARCHIVE NUMBERS TEST T2 FAILED'; end if;
  v_ok := v_ok + 1;
  -- T3: the next month: the same student keeps the number, the new one gets another (also a row of the last second)
  if public.archive_numbers_make('kl_push_log', '2001-02-01', '2001-02-28') <> 1 then raise exception 'ARCHIVE NUMBERS TEST T3 FAILED'; end if;
  select num into nb from public.kl_archive_numbers where user_id = b;
  if nb is null or nb = na or (select num from public.kl_archive_numbers where user_id = a) <> na then raise exception 'ARCHIVE NUMBERS TEST T3 FAILED'; end if;
  v_ok := v_ok + 1;
  -- T4: account deleted THE REAL WAY (the app calls delete_my_account: profile first, then the login) = the link is gone, the other one stays
  perform set_config('request.jwt.claims', jsonb_build_object('sub', a, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', a::text, true);
  if auth.uid() is distinct from a then raise exception 'ARCHIVE NUMBERS TEST T4 FAILED: could not act as the made-up account'; end if;
  perform public.delete_my_account();
  if exists (select 1 from public.profiles where id = a) or exists (select 1 from auth.users where id = a) then raise exception 'ARCHIVE NUMBERS TEST T4 FAILED: the account is still there'; end if;
  if exists (select 1 from public.kl_archive_numbers where user_id = a or num = na) or not exists (select 1 from public.kl_archive_numbers where num = nb)
     or (select count(*) from public.kl_archive_numbers) <> n0 + 1 then raise exception 'ARCHIVE NUMBERS TEST T4 FAILED'; end if;
  v_ok := v_ok + 1;
  -- T5: other tables, open days and turned-round days are refused
  foreach n in array array[1, 2, 3] loop
    bad := false;
    begin
      if n = 1 then perform public.archive_numbers_make('study_daily', '2001-01-01', '2001-01-31');
      elsif n = 2 then perform public.archive_numbers_make('kl_push_log', '2001-01-01', (now() at time zone 'UTC')::date);
      else perform public.archive_numbers_make('kl_push_log', '2001-02-01', '2001-01-01'); end if;
    exception when others then bad := true; end;
    if not bad then raise exception 'ARCHIVE NUMBERS TEST T5 FAILED: %', n; end if;
  end loop;
  v_ok := v_ok + 1;
  raise exception 'ARCHIVE NUMBERS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
