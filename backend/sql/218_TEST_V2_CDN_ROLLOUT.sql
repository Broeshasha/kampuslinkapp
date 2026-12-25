-- 218_TEST_V2_CDN_ROLLOUT.sql - run AFTER 217. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- Expected last line: "V2 CDN TEST: ALL 10 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u uuid; m bigint; ch text; r public.content_v2_releases; a jsonb; b jsonb; n5 int; n25 int; bad int; blocked boolean; p text;
begin
  if to_regprocedure('public.content_v2_index(integer)') is null then raise exception 'V2 CDN TEST T1 FAILED: 217 has not run'; end if;
  -- a module with V2 lessons, and a student of its stream who is not a test account
  select x.* into r from public.content_v2_releases x join public.study_modules s on s.id = x.module_id
   where x.state = 'live' and exists (select 1 from public.learn_lessons l where l.module_id = x.module_id and l.v2_state = 'v2')
     and x.module_id not between 3016 and 3019 order by x.module_id limit 1;
  if r.module_id is null then raise exception 'V2 CDN TEST T1 FAILED: no live V2 module'; end if;
  m := r.module_id;
  select p1.id into u from public.profiles p1 join public.study_modules s on s.id = m
   where p1.speciality_id = s.speciality_id and p1.academic_year = s.academic_year
     and not exists (select 1 from public.content_v2_testers t where t.user_id = p1.id) order by p1.id limit 1;
  if u is null then raise exception 'V2 CDN TEST T1 FAILED: no student for module %', m; end if;
  v_ok := v_ok + 1;
  p := 'v2/m/' || m || '/' || r.rev || '-0123456789abcdef/manifest.json';
  update public.content_v2_releases set cdn_path = null, cdn_rev = null;                  -- rolled back
  update public.content_v2_settings set value = '0'::jsonb where key in ('cdn_percent', 'percent');
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  if public.content_v2_index(22) is distinct from '{"enabled": false}'::jsonb then raise exception 'V2 CDN TEST T2 FAILED: open at 0 percent'; end if;
  v_ok := v_ok + 1;
  perform public.content_v2_rollout(100);
  if (public.content_v2_index(22) -> 'modules') ? m::text then raise exception 'V2 CDN TEST T3 FAILED: shown without files online'; end if;
  v_ok := v_ok + 1;
  perform public.content_v2_cdn_set(m, r.rev, p);
  a := public.content_v2_index(22);
  if a -> 'modules' -> m::text ->> 'cdn_path' is distinct from p or (a -> 'modules' -> m::text ->> 'rev')::int <> r.rev
     or jsonb_array_length(a -> 'modules' -> m::text -> 'chapters') < 1 then raise exception 'V2 CDN TEST T4 FAILED'; end if;
  v_ok := v_ok + 1;
  if public.content_v2_index(21) ->> 'enabled' <> 'false' or public.content_v2_index(null) ->> 'enabled' <> 'false'
     or public.get_my_content_v2(null, null) ->> 'enabled' <> 'false' then raise exception 'V2 CDN TEST T5 FAILED: an old build gets V2'; end if;
  v_ok := v_ok + 1;
  -- the exported chapter = what a phone gets today (compared through a test account)
  ch := a -> 'modules' -> m::text -> 'chapters' -> 0 ->> 'ref';
  b := public.content_v2_export(m, ch);
  insert into public.content_v2_testers (user_id, note) values (u, 'test 218');
  if b is distinct from public.get_my_content_v2(m, ch) or jsonb_array_length(b -> 'lessons') < 1 then raise exception 'V2 CDN TEST T6 FAILED: chapter differs'; end if;
  if not (public.content_v2_export(m) -> 'chapters' ? ch) then raise exception 'V2 CDN TEST T6 FAILED: list'; end if;
  v_ok := v_ok + 1;
  -- new version not online yet: a test account gets it from the database, a student keeps the version that is online
  update public.content_v2_releases set rev = rev + 1 where module_id = m;
  if public.content_v2_index(22) -> 'modules' -> m::text ->> 'cdn_path' is not null then raise exception 'V2 CDN TEST T7 FAILED: tester'; end if;
  delete from public.content_v2_testers where user_id = u;
  if public.content_v2_index(22) -> 'modules' -> m::text ->> 'cdn_path' is distinct from p
     or (public.content_v2_index(22) -> 'modules' -> m::text ->> 'rev')::int <> r.rev then raise exception 'V2 CDN TEST T7 FAILED: student'; end if;
  v_ok := v_ok + 1;
  bad := 0;
  begin perform public.content_v2_rollout(50); exception when others then bad := bad + 1; end;
  begin perform public.content_v2_cdn_set(m, r.rev, p); exception when others then bad := bad + 1; end;      -- old rev
  begin perform public.content_v2_cdn_set(m, r.rev + 1, 'v2/m/1/1-0123456789abcdef/manifest.json'); exception when others then bad := bad + 1; end;
  if bad <> 3 then raise exception 'V2 CDN TEST T8 FAILED: % of 3 refused', bad; end if;
  v_ok := v_ok + 1;
  -- groups: everybody in the 5 percent group is also in the 25 percent group; sizes are about right
  select count(*) filter (where g < 5), count(*) filter (where g < 25) into n5, n25
    from (select ((hashtext(md5(i::text)::uuid::text)::bigint % 100) + 100) % 100 as g from generate_series(1, 20000) i) z;
  if n5 not between 700 and 1300 or n25 not between 4500 and 5500 then raise exception 'V2 CDN TEST T9 FAILED: % %', n5, n25; end if;
  perform public.content_v2_rollout(0);
  if public.content_v2_index(22) ->> 'enabled' <> 'false' then raise exception 'V2 CDN TEST T9 FAILED: 0 does not close'; end if;
  v_ok := v_ok + 1;
  blocked := false;
  begin set local role authenticated; perform public.content_v2_rollout(100); exception when insufficient_privilege then blocked := true; end;
  reset role;
  if not blocked then raise exception 'V2 CDN TEST T10 FAILED: a student can change the percent'; end if;
  v_ok := v_ok + 1;
  raise exception 'V2 CDN TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
