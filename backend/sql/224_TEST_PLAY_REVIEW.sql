-- 224_TEST_PLAY_REVIEW.sql - run AFTER 223. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- Expected last line: "PLAY REVIEW TEST: ALL 9 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u uuid; d date := public.algiers_today(); r jsonb; e0 int; blocked boolean;
begin
  if to_regprocedure('public.review_claim(integer, integer)') is null then raise exception 'PLAY REVIEW TEST T1 FAILED: 223 has not run'; end if;
  select id into u from public.profiles order by id limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  -- a clean student, inside this rolled-back test only
  delete from public.kl_prompts where user_id = u; delete from public.study_daily where user_id = u; delete from public.learn_lesson_progress where user_id = u;
  update public.profiles set created_at = now() - interval '100 days' where id = u;
  select coalesce(sum(shown), 0) into e0 from public.kl_prompt_daily where day = d and kind = 'review';
  insert into public.study_daily (user_id, day, answers) values (u, d, 5), (u, d - 1, 5), (u, d - 2, 5);
  update public.app_config set value = 'false'::jsonb where key = 'review_prompt_on';
  if public.review_claim(22, 9) ->> 'why' <> 'off' then raise exception 'PLAY REVIEW TEST T1 FAILED: asked while off'; end if;
  v_ok := v_ok + 1;
  update public.app_config set value = 'true'::jsonb where key in ('review_prompt_on', 'telegram_prompt_on');
  if public.review_claim(21, 9) ->> 'why' <> 'build' or public.review_claim(22, 4) ->> 'why' <> 'sessions' or public.review_claim(22, null) ->> 'why' <> 'sessions' then raise exception 'PLAY REVIEW TEST T2 FAILED'; end if;
  v_ok := v_ok + 1;
  delete from public.study_daily where user_id = u and day = d - 2;
  if public.review_claim(22, 9) ->> 'why' <> 'days' then raise exception 'PLAY REVIEW TEST T3 FAILED: asked after 2 days'; end if;
  insert into public.study_daily (user_id, day, answers) values (u, d - 9, 5);
  v_ok := v_ok + 1;
  insert into public.kl_prompts (user_id, kind, shown, last_day) values (u, 'notif_card', 1, d);
  if public.review_claim(22, 5) ->> 'why' <> 'other_today' then raise exception 'PLAY REVIEW TEST T4 FAILED: two prompts in one day'; end if;
  update public.kl_prompts set last_day = d - 5 where user_id = u;
  v_ok := v_ok + 1;
  r := public.review_claim(22, 5);
  if (r ->> 'show')::boolean is not true or (select shown from public.kl_prompt_daily where day = d and kind = 'review') <> e0 + 1 then raise exception 'PLAY REVIEW TEST T5 FAILED: %', r; end if;
  if (public.review_claim(22, 5) ->> 'show')::boolean then raise exception 'PLAY REVIEW TEST T5 FAILED: twice'; end if;
  v_ok := v_ok + 1;
  -- no other prompt on that day; the call to Google is counted
  if (public.prompt_claim('telegram') ->> 'show')::boolean or (public.prompt_claim('notif_sheet') ->> 'show')::boolean or (public.prompt_claim('notif_card') ->> 'show')::boolean then raise exception 'PLAY REVIEW TEST T6 FAILED: another prompt the same day'; end if;
  r := public.prompt_answer('review', 'accepted');   -- its own statement: a count read in the same statement would be the old one
  if r ->> 'ok' <> 'true' or (select accepted from public.kl_prompt_daily where day = d and kind = 'review') < 1 then raise exception 'PLAY REVIEW TEST T6 FAILED: count'; end if;
  v_ok := v_ok + 1;
  update public.kl_prompts set last_day = d - 59 where user_id = u and kind = 'review';
  if public.review_claim(22, 5) ->> 'why' <> 'too_soon' then raise exception 'PLAY REVIEW TEST T7 FAILED: 59 days'; end if;
  if (public.prompt_claim('notif_sheet') ->> 'show')::boolean is not true then raise exception 'PLAY REVIEW TEST T7 FAILED: the reminder sheet is blocked on other days'; end if;
  delete from public.kl_prompts where user_id = u and kind = 'notif_sheet';
  update public.kl_prompts set last_day = d - 60 where user_id = u and kind = 'review';
  if (public.review_claim(22, 5) ->> 'show')::boolean is not true then raise exception 'PLAY REVIEW TEST T7 FAILED: 60 days'; end if;
  update public.kl_prompts set last_day = d - 400, shown = 3 where user_id = u and kind = 'review';
  if public.review_claim(22, 5) ->> 'why' <> 'max' then raise exception 'PLAY REVIEW TEST T7 FAILED: 4th time'; end if;
  v_ok := v_ok + 1;
  r := public.review_link_tap();
  if r ->> 'ok' <> 'true' or not exists (select 1 from public.kl_prompt_daily where day = d and kind = 'review_link' and shown >= 1) then raise exception 'PLAY REVIEW TEST T8 FAILED'; end if;
  v_ok := v_ok + 1;
  blocked := false;
  begin set local role anon; perform public.review_claim(22, 5); exception when insufficient_privilege then blocked := true; end;
  reset role;
  if not blocked then raise exception 'PLAY REVIEW TEST T9 FAILED: open without sign-in'; end if;
  v_ok := v_ok + 1;
  raise exception 'PLAY REVIEW TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
