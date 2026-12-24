-- 198_TEST_PROMPTS.sql - run AFTER 197. Changes nothing: it ends with an error on purpose, so everything is rolled back.
-- Uses one existing student account for a moment. Expected last line: "198 TEST: ALL 10 PASSED (rolled back on purpose)".
do $t$
declare n int := 0; u uuid; adm uuid; r jsonb; a jsonb; t0 date := public.algiers_today(); c0 int; c1 int;
begin
  select p.id into u from public.profiles p where not coalesce(p.is_admin, false) order by p.id limit 1;
  select p.id into adm from public.profiles p where coalesce(p.is_admin, false) order by p.id limit 1;
  if u is null then raise exception '198 TEST FAILED (setup: no student account)'; end if;
  delete from public.kl_prompts where user_id = u;                                   -- rolled back at the end
  update public.app_config set value = 'true'::jsonb where key = 'telegram_prompt_on';
  update public.profiles set created_at = now() - interval '30 days' where id = u;

  -- T1: signed out and unknown kinds are refused
  perform set_config('request.jwt.claims', '{}', true);
  perform set_config('request.jwt.claim.sub', '', true);
  if public.prompt_claim('telegram') ->> 'error' is distinct from 'signed_out' then raise exception 'T1 FAILED (signed out)'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  if public.prompt_claim('x') ->> 'error' is distinct from 'bad_kind' then raise exception 'T1 FAILED (kind)'; end if;
  n := n + 1;

  -- T2: an answer without a sheet counts nothing
  if public.prompt_answer('telegram', 'accepted') ->> 'error' is distinct from 'not_shown' then raise exception 'T2 FAILED'; end if;
  n := n + 1;

  -- T3: notification sheet: yes once, then not again for 3 days, then yes; never more than 5
  r := public.prompt_claim('notif_sheet');
  if r is distinct from '{"ok": true, "show": true}'::jsonb then raise exception 'T3 FAILED (first %)', r; end if;
  if public.prompt_claim('notif_sheet') ->> 'why' is distinct from 'too_soon' then raise exception 'T3 FAILED (same day)'; end if;
  update public.kl_prompts set last_day = t0 - 2 where user_id = u;
  if public.prompt_claim('notif_sheet') ->> 'why' is distinct from 'too_soon' then raise exception 'T3 FAILED (2 days)'; end if;
  update public.kl_prompts set last_day = t0 - 3 where user_id = u;
  if (public.prompt_claim('notif_sheet') ->> 'show')::boolean is not true then raise exception 'T3 FAILED (3 days)'; end if;
  update public.kl_prompts set shown = 5, last_day = t0 - 90 where user_id = u;
  if public.prompt_claim('notif_sheet') ->> 'why' is distinct from 'max' then raise exception 'T3 FAILED (max)'; end if;
  n := n + 1;

  -- T4: never the two sheets on the same day, in both directions
  update public.kl_prompts set shown = 1, last_day = t0 where user_id = u and kind = 'notif_sheet';
  if public.prompt_claim('telegram') ->> 'why' is distinct from 'other_today' then raise exception 'T4 FAILED (telegram)'; end if;
  update public.kl_prompts set last_day = t0 - 5 where user_id = u;
  r := public.prompt_claim('telegram');
  if (r ->> 'show')::boolean is not true or r ->> 'url' not like 'https://t.me/%' then raise exception 'T4 FAILED (%)', r; end if;
  if public.prompt_claim('notif_sheet') ->> 'why' is distinct from 'other_today' then raise exception 'T4 FAILED (notif)'; end if;
  n := n + 1;

  -- T5: Telegram: 14 days apart, 3 in a lifetime
  update public.kl_prompts set last_day = t0 - 13 where user_id = u and kind = 'telegram';
  if public.prompt_claim('telegram') ->> 'why' is distinct from 'too_soon' then raise exception 'T5 FAILED (13 days)'; end if;
  update public.kl_prompts set last_day = t0 - 14 where user_id = u and kind = 'telegram';
  if (public.prompt_claim('telegram') ->> 'show')::boolean is not true then raise exception 'T5 FAILED (14 days)'; end if;
  update public.kl_prompts set shown = 3, last_day = t0 - 200 where user_id = u and kind = 'telegram';
  if public.prompt_claim('telegram') ->> 'why' is distinct from 'max' then raise exception 'T5 FAILED (max)'; end if;
  n := n + 1;

  -- T6: "Rejoindre" = never again
  update public.kl_prompts set shown = 1, answered = 0, last_day = t0 - 60 where user_id = u and kind = 'telegram';
  if public.prompt_answer('telegram', 'accepted') ->> 'ok' is distinct from 'true' then raise exception 'T6 FAILED (answer)'; end if;
  if public.prompt_claim('telegram') ->> 'why' is distinct from 'joined' then raise exception 'T6 FAILED (joined)'; end if;
  n := n + 1;

  -- T7: never on the first day; the switch and a bad link turn it off
  delete from public.kl_prompts where user_id = u;
  update public.profiles set created_at = now() where id = u;
  if public.prompt_claim('telegram') ->> 'why' is distinct from 'first_day' then raise exception 'T7 FAILED (first day)'; end if;
  update public.profiles set created_at = now() - interval '30 days' where id = u;
  update public.app_config set value = 'false'::jsonb where key = 'telegram_prompt_on';
  if public.prompt_claim('telegram') ->> 'why' is distinct from 'off' then raise exception 'T7 FAILED (switch)'; end if;
  update public.app_config set value = 'true'::jsonb where key = 'telegram_prompt_on';
  update public.app_config set value = '"https://evil.example/x"'::jsonb where key = 'telegram_url';
  if public.prompt_claim('telegram') ->> 'why' is distinct from 'no_url' then raise exception 'T7 FAILED (link)'; end if;
  n := n + 1;

  -- T8: Home card: counted once that day, gone after an answer, back 3 days later, max 5
  r := public.prompt_claim('notif_card'); a := public.prompt_claim('notif_card');
  if (r ->> 'show')::boolean is not true or (a ->> 'show')::boolean is not true
     or (select shown from public.kl_prompts where user_id = u and kind = 'notif_card') <> 1 then raise exception 'T8 FAILED (once)'; end if;
  perform public.prompt_answer('notif_card', 'refused');
  if public.prompt_claim('notif_card') ->> 'why' is distinct from 'too_soon' then raise exception 'T8 FAILED (closed)'; end if;
  update public.kl_prompts set last_day = t0 - 3 where user_id = u;
  if (public.prompt_claim('notif_card') ->> 'show')::boolean is not true then raise exception 'T8 FAILED (3 days)'; end if;
  update public.kl_prompts set shown = 5, answered = 5, last_day = t0 - 30 where user_id = u;
  if public.prompt_claim('notif_card') ->> 'why' is distinct from 'max' then raise exception 'T8 FAILED (max)'; end if;
  n := n + 1;

  -- T9: totals: one answer per time shown; no student id in the totals table; only the admin reads them
  delete from public.kl_prompts where user_id = u;
  select coalesce(sum(accepted), 0) into c0 from public.kl_prompt_daily where day = t0 and kind = 'notif_sheet';
  perform public.prompt_claim('notif_sheet');
  perform public.prompt_answer('notif_sheet', 'accepted');
  perform public.prompt_answer('notif_sheet', 'accepted');
  select sum(accepted) into c1 from public.kl_prompt_daily where day = t0 and kind = 'notif_sheet';
  if c1 - c0 <> 1 then raise exception 'T9 FAILED (counted %)', c1 - c0; end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'kl_prompt_daily'
              and data_type = 'uuid') then raise exception 'T9 FAILED (id in totals)'; end if;
  if public.prompt_totals(7) ->> 'error' is distinct from 'not_admin' then raise exception 'T9 FAILED (student reads totals)'; end if;
  if adm is not null then
    perform set_config('request.jwt.claims', json_build_object('sub', adm)::text, true);
    if jsonb_array_length(public.prompt_totals(7) -> 'days') < 1 then raise exception 'T9 FAILED (admin)'; end if;
  end if;
  n := n + 1;

  -- T10: no direct access for students, nothing for anon
  if has_table_privilege('authenticated', 'public.kl_prompts', 'select, insert, update, delete')
     or has_table_privilege('authenticated', 'public.kl_prompt_daily', 'select, insert, update, delete')
     or has_function_privilege('anon', 'public.prompt_claim(text)', 'execute')
     or not has_function_privilege('authenticated', 'public.prompt_claim(text)', 'execute') then
    raise exception 'T10 FAILED (rights)'; end if;
  n := n + 1;

  raise exception '198 TEST: ALL % PASSED (rolled back on purpose)', n;
end $t$;
