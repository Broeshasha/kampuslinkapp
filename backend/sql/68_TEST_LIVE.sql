-- KAMPUSLINK FILE 68 TEST. Rolls back (raises on purpose). Expected: "68 ALL 8 PASSED (rolled back)".
-- Safe on production: it borrows 2 existing profiles inside the transaction and undoes everything.
do $$
declare a uuid; b uuid; bot uuid := '00000000-0000-4000-8000-00000000b075'; r jsonb; ok int := 0;
        xp_before bigint; xp_after bigint; n_before int;
begin
  select id into a from public.profiles order by id limit 1;
  select id into b from public.profiles where id <> a order by id limit 1;
  if b is null then raise exception '68 TEST needs 2 profiles'; end if;
  update public.profiles set track = 'bac', bac_stream = 'SE', username = coalesce(username, 'test_live_a') where id = a;
  update public.profiles set track = 'univ', username = coalesce(username, 'test_live_b') where id = b;

  -- T1 who can play: bac SE yes, university no, unknown id no
  if (public.live_player(a) ->> 'ok')::boolean and not (public.live_player(b) ->> 'ok')::boolean
     and not (public.live_player(bot) ->> 'ok')::boolean then ok := ok + 1;
  else raise exception 'T1 % %', public.live_player(a), public.live_player(b); end if;

  -- T2 one game: results + XP (rank 1 + golden = play 20 + top10 30 + top3 50 + golden 10 = 110, daily cap applies)
  update public.app_config set value = '{"play":20,"top10":30,"top3":50,"golden":10}' where key = 'live_xp';
  xp_before := coalesce((select xp from public.study_stats where user_id = a), 0);
  r := public.live_finish('t68-game-1', 3, jsonb_build_array(
         jsonb_build_object('u', a, 's', 900, 'r', 1, 'c', 12, 'gd', true),
         jsonb_build_object('u', b, 's', 500, 'r', 2, 'c', 8, 'gd', false),
         jsonb_build_object('u', bot, 's', 100, 'r', 3, 'c', 1, 'gd', false)));
  xp_after := coalesce((select xp from public.study_stats where user_id = a), 0);
  if (r ->> 'rows')::int = 2 and (select xp from public.live_results where game_id = 't68-game-1' and user_id = a) = 110
     and xp_after > xp_before and xp_after - xp_before <= 110
     and (select games from public.kl_live_profile where user_id = a) >= 1 then ok := ok + 1;
  else raise exception 'T2 % before % after %', r, xp_before, xp_after; end if;

  -- T3 retry of the same game never pays twice
  n_before := (select count(*) from public.live_results where game_id = 't68-game-1');
  r := public.live_finish('t68-game-1', 3, jsonb_build_array(jsonb_build_object('u', a, 's', 900, 'r', 1, 'c', 12, 'gd', true)));
  if (r ->> 'already')::boolean and (select count(*) from public.live_results where game_id = 't68-game-1') = n_before
     and coalesce((select xp from public.study_stats where user_id = a), 0) = xp_after then ok := ok + 1;
  else raise exception 'T3 %', r; end if;

  -- T4 bots never reach Supabase rows; load-test games refused
  if not exists (select 1 from public.live_results where user_id = bot)
     and public.live_finish('test-load-1', 1, '[]'::jsonb) ->> 'error' = 'bad_game_id'
     and not exists (select 1 from public.kl_live_games where game_id = 'test-load-1') then ok := ok + 1;
  else raise exception 'T4'; end if;

  -- T5 week: divisions saved, unknown division ignored, season rows
  r := public.live_week_finish('2026-11-23', jsonb_build_array(
         jsonb_build_object('u', a, 'div', 'silver', 'best', 'silver', 'move', 1),
         jsonb_build_object('u', b, 'div', 'hacker', 'best', 'legend', 'move', 9)),
       's1', jsonb_build_array(jsonb_build_object('u', a, 'div', 'silver')));
  if (r ->> 'profiles')::int = 1 and (select division from public.kl_live_profile where user_id = a) = 'silver'
     and (select last_move from public.kl_live_profile where user_id = a) = 1
     and (select division from public.kl_live_season_results where season = 's1' and user_id = a) = 'silver'
  then ok := ok + 1; else raise exception 'T5 %', r; end if;

  -- T6 a student reads only his own Live rows
  perform set_config('request.jwt.claim.sub', a::text, true);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', a, 'role', 'authenticated')::text, true);
  r := public.get_live_profile();
  if r -> 'profile' ->> 'division' = 'silver' and jsonb_array_length(r -> 'last') = 1
     and not (r::text like '%' || b::text || '%') then ok := ok + 1;
  else raise exception 'T6 %', r; end if;

  -- T7 rights: only the secret key writes; students read via get_live_profile / own rows
  if not has_function_privilege('authenticated', 'public.live_finish(text, int, jsonb)', 'execute')
     and not has_function_privilege('authenticated', 'public.live_player(uuid)', 'execute')
     and not has_function_privilege('authenticated', 'public.live_week_finish(text, jsonb, text, jsonb)', 'execute')
     and not has_function_privilege('anon', 'public.get_live_profile()', 'execute')
     and has_function_privilege('authenticated', 'public.get_live_profile()', 'execute')
     and has_function_privilege('service_role', 'public.live_finish(text, int, jsonb)', 'execute')
     and not has_table_privilege('authenticated', 'public.live_results', 'insert')
     and not has_table_privilege('anon', 'public.live_results', 'select')
     and not has_table_privilege('authenticated', 'public.kl_live_games', 'select') then ok := ok + 1;
  else raise exception 'T7'; end if;

  -- T8 RLS policies exist (own rows only)
  if (select count(*) from pg_policies where schemaname = 'public'
        and tablename in ('live_results', 'kl_live_profile', 'kl_live_season_results')) = 3 then ok := ok + 1;
  else raise exception 'T8'; end if;

  raise exception '68 ALL % PASSED (rolled back)', ok;
end $$;
