-- 209_TEST_REPORT_STUDENT.sql - run AFTER 208. Changes nothing: it ends with an error on purpose, everything is rolled back.
-- Expected last line: "REPORT STUDENT TEST: ALL 6 PASSED (rolled back on purpose)".
do $t$
declare s uuid[]; u text[]; adm uuid; r jsonb; v_ok int := 0; y uuid;
begin
  if to_regprocedure('public.report_user(text, text)') is null or not has_function_privilege('authenticated', 'public.report_user(text, text)', 'execute') then
    raise exception 'REPORT STUDENT TEST: 208 has not run (or was rolled back)'; end if;
  select array_agg(z.id order by z.id), array_agg(z.username order by z.id) into s, u from (select p.id, p.username from public.profiles p
    where nullif(p.username, '') is not null and not p.is_admin
      and not exists (select 1 from public.kl_user_reports q where p.id in (q.reported, q.reporter))
      and not exists (select 1 from public.kl_notes q where q.owner = p.id)
      and not exists (select 1 from public.kl_social_standing q where q.user_id = p.id)
      and not exists (select 1 from public.blocked_users q where p.id in (q.blocker_id, q.blocked_id)) order by p.id limit 5) z;
  if coalesce(cardinality(s), 0) < 5 then raise exception 'REPORT STUDENT TEST: needs 5 free students'; end if;
  select id into adm from public.profiles where is_admin order by id limit 1;
  if adm is null then raise exception 'REPORT STUDENT TEST: needs one admin account'; end if;
  update public.profiles set created_at = now() - interval '30 days' where id = any(s);
  insert into public.kl_social_terms (user_id, version) select q.id, public._terms_version() from unnest(s) q(id) on conflict do nothing;
  execute $f$create function pg_temp.act(p uuid) returns void language plpgsql as
    'begin perform set_config(''request.jwt.claims'', json_build_object(''sub'', p, ''role'', ''authenticated'')::text, true);
           perform set_config(''request.jwt.claim.sub'', p::text, true); end'$f$;
  insert into public.kl_notes (id, owner, subject, wants_public, is_public, check_state, pages, state, published_at, public_at)
  values (gen_random_uuid(), s[1], 'svt', true, true, 'clean', 1, 'live', now(), now());

  -- T1: switches off = off
  update public.app_config set value = 'false'::jsonb where key in ('social_notes', 'social_desk');
  perform pg_temp.act(s[2]);
  if public.report_user(u[1], 'insult') ->> 'error' <> 'off' then raise exception 'REPORT STUDENT TEST T1 FAILED'; end if;
  update public.app_config set value = 'true'::jsonb where key = 'social_notes'; v_ok := v_ok + 1;

  -- T2: a real student; only a page that is open; never myself; a wrong reason is refused
  execute 'set local role authenticated';
  if public.report_user(u[3], 'insult') ->> 'error' <> 'not_found' or public.report_user('nobody_' || 'at_all_x', 'insult') ->> 'error' <> 'not_found'
     or public.report_user(u[2], 'insult') ->> 'error' <> 'self' or public.report_user(u[1], 'ugly') ->> 'error' <> 'bad_input' then raise exception 'REPORT STUDENT TEST T2 FAILED'; end if;
  begin perform 1 from public.kl_user_reports; raise exception 'REPORT STUDENT TEST T2 FAILED: table'; exception when insufficient_privilege then null; end;
  begin perform public.admin_user_reports_list(); raise exception 'REPORT STUDENT TEST T2 FAILED: admin'; exception when insufficient_privilege then null; end;
  begin perform public.admin_user_report_resolve(u[1], 'pause'); raise exception 'REPORT STUDENT TEST T2 FAILED: admin 2'; exception when insufficient_privilege then null; end;
  execute 'reset role'; v_ok := v_ok + 1;

  -- T3: twice = once; the third student makes one alert; nothing is hidden by itself
  foreach y in array array[s[2], s[2], s[3], s[4], s[5]] loop perform pg_temp.act(y); r := public.report_user(u[1], 'insult'); if not (r ->> 'ok')::boolean then raise exception 'REPORT STUDENT TEST T3 FAILED: %', r; end if; end loop;
  if (select count(*) from public.kl_user_reports where reported = s[1]) <> 4 or (select count(*) from public.kl_social_alerts where item_kind = 'user' and item_id = s[1]) <> 1
     or not exists (select 1 from public.kl_notes where owner = s[1] and state = 'live') then raise exception 'REPORT STUDENT TEST T3 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T4: the alert has a kind and a number only
  if public.social_alerts_due()::text like '%' || s[1] || '%' or public.social_alerts_due()::text not like '%"user"%' then raise exception 'REPORT STUDENT TEST T4 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T5: the admin sees the reported nickname, never who reported
  perform pg_temp.act(adm); r := public.admin_user_reports_list();
  if r::text not like '%"' || u[1] || '"%' or r::text like '%"' || u[2] || '"%' then raise exception 'REPORT STUDENT TEST T5 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T6: pause = no public posting; the list is empty again
  r := public.admin_user_report_resolve(u[1], 'pause');
  if not (r ->> 'ok')::boolean or public.admin_user_report_resolve(u[1], 'ignore') ->> 'error' <> 'not_found' then raise exception 'REPORT STUDENT TEST T6 FAILED: %', r; end if;
  perform pg_temp.act(s[1]);
  if public.note_begin(gen_random_uuid(), 'svt', true, '[[800, 1100]]') ->> 'error' <> 'paused' then raise exception 'REPORT STUDENT TEST T6 FAILED: pause'; end if;
  v_ok := v_ok + 1;
  raise exception 'REPORT STUDENT TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
