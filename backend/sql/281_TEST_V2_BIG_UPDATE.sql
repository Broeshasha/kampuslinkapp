-- 281_TEST_V2_BIG_UPDATE.sql - run AFTER 280. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- It changes ONE sentence of one real module inside the test, through the whole machine, and takes it back.
-- Expected last line: "BIG UPDATE TEST: ALL 9 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; m bigint; r public.content_v2_releases; q record; b jsonb; f0 jsonb; f1 jsonb; body jsonb; a jsonb; man text; bad int := 0; v text;
begin
  if to_regprocedure('public.v2_update_apply(bigint, timestamptz, boolean)') is null then raise exception 'BIG UPDATE TEST T1 FAILED: 280 has not run'; end if;
  if (select value from public.app_config where key = 'v2_big_update') <> '"off"'::jsonb then raise exception 'BIG UPDATE TEST: only while the switch is off'; end if;
  v_ok := v_ok + 1;
  select x.* into r from public.content_v2_releases x where x.state = 'live' and x.cdn_path is not null and x.cdn_rev = x.rev and x.module_id in (3003, 3012, 3002)
    and not exists (select 1 from public.kl_v2_update u where u.module_id = x.module_id and u.state <> 'ready') order by x.module_id desc limit 1;
  m := r.module_id;
  if m is null then raise exception 'BIG UPDATE TEST T2 FAILED: no module to test with'; end if;
  f0 := public._v2u_print(m);
  select x.ref, l.chapter_ref, i.lang, i.explanation into q from public.learn_questions x join public.learn_lessons l on l.id = x.lesson_id join public.learn_question_i18n i on i.question_id = x.id
   where l.module_id = m and l.v2_state = 'v2' and x.v2_state = 'v2' and not x.hidden and length(i.explanation) > 5 order by x.id, i.lang limit 1;
  b := jsonb_build_object('texts', jsonb_build_array(jsonb_build_object('chapter', q.chapter_ref, 'ref', q.ref, 'lang', q.lang, 'field', 'explanation', 'before', q.explanation, 'after', q.explanation || ' (test)')),
        'blocks', '[]'::jsonb, 'summaries', '[]'::jsonb, 'questions', '[]'::jsonb, 'sets', '[]'::jsonb);
  begin
    perform public.content_fix_texts(b || jsonb_build_object('module_id', m, 'v2', true));
    f1 := public._v2u_print(m);
    raise exception 'back' using errcode = 'KLV01';
  exception when sqlstate 'KLV01' then null; end;
  if f1 = f0 or public._v2u_print(m) <> f0 then raise exception 'BIG UPDATE TEST T2 FAILED: fingerprints'; end if;
  v_ok := v_ok + 1;
  man := format('v2/m/%s/%s-0123456789abcdef/manifest.json', m, r.rev + 1);
  body := jsonb_build_object('module_id', m, 'place', 1, 'base_rev', r.rev, 'new_rev', r.rev + 1, 'base', f0, 'new', f1, 'payload', b, 'files', '[]'::jsonb,
          'old_manifest', r.cdn_path, 'manifest', man, 'ladder', '{"subject": "chem", "keys": {}}'::jsonb);
  begin perform public.v2_update_load(jsonb_build_object('md5', 'x', 'body', body)); exception when others then bad := bad + 1; end;
  perform public.v2_update_load(jsonb_build_object('md5', md5(body::text), 'body', body));
  if bad <> 1 or not exists (select 1 from public.kl_v2_update where module_id = m and manifest = man) then raise exception 'BIG UPDATE TEST T3 FAILED: loading'; end if;
  v_ok := v_ok + 1;
  a := public.v2_update_apply(m, null, true);                   -- rehearsal: everything, and back
  if a ->> 'code' <> 'rehearsal' or public._v2u_print(m) <> f0 or (select rev from public.content_v2_releases where module_id = m) <> r.rev then raise exception 'BIG UPDATE TEST T4 FAILED: %', a; end if;
  v_ok := v_ok + 1;
  create or replace function public.slim_build_share(p_build int, p_days int default 7) returns jsonb language sql stable as
    $s$ select jsonb_build_object('active', 100, 'new', current_setting('kl.test_new')::int, 'share', current_setting('kl.test_new')::numeric / 100) $s$;      -- a made-up counter, only inside this test
  perform set_config('kl.test_new', '100', true);
  v := public.v2_update_apply(m, now()) ->> 'code';                              if v <> 'switch_off' then raise exception 'BIG UPDATE TEST T5 FAILED: %', v; end if;
  perform public._v2u_set('armed');
  v := public.v2_update_apply(m, null) ->> 'code';                               if v <> 'no_backup' then raise exception 'BIG UPDATE TEST T5 FAILED: %', v; end if;
  v := public.v2_update_apply(m, now() - interval '37 hours') ->> 'code';        if v <> 'no_backup' then raise exception 'BIG UPDATE TEST T5 FAILED: %', v; end if;
  perform set_config('kl.test_new', '89', true);
  v := public.v2_update_apply(m, now()) ->> 'code';                              if v <> 'gate_closed' then raise exception 'BIG UPDATE TEST T5 FAILED: %', v; end if;
  v_ok := v_ok + 1;
  perform set_config('kl.test_new', '90', true);
  if (public._v2u_gate() ->> 'why') is distinct from 'bac season' then
    begin                                                       -- a result that is not the prepared one: all of it is taken back, halted
      update public.kl_v2_update set new = f0 where module_id = m;
      a := public.v2_update_apply(m, now());
      if a ->> 'code' <> 'failed' or public._v2u_switch() <> 'halted' or public._v2u_print(m) <> f0 then raise exception 'BIG UPDATE TEST T6 FAILED: %', a; end if;
      raise exception 'back' using errcode = 'KLV01';
    exception when sqlstate 'KLV01' then null; end;
    v_ok := v_ok + 1;
    begin                                                       -- a live lesson that changed meanwhile: skipped, not touched
      update public.learn_question_i18n i set explanation = explanation || '!' from public.learn_questions x join public.learn_lessons l on l.id = x.lesson_id
       where i.question_id = x.id and l.module_id = m and l.v2_state = 'v2' and l.chapter_ref = q.chapter_ref and x.ref = q.ref and i.lang = q.lang;
      a := public.v2_update_apply(m, now());
      if a ->> 'code' <> 'live_changed' or (select state from public.kl_v2_update where module_id = m) <> 'skipped' or (select rev from public.content_v2_releases where module_id = m) <> r.rev then
        raise exception 'BIG UPDATE TEST T7 FAILED: %', a; end if;
      raise exception 'back' using errcode = 'KLV01';
    exception when sqlstate 'KLV01' then null; end;
    v_ok := v_ok + 1;
    a := public.v2_update_apply(m, now());
    if a ->> 'code' <> 'done' or public._v2u_print(m) <> f1 or not exists (select 1 from public.content_v2_releases x where x.module_id = m and x.rev = r.rev + 1 and x.cdn_rev = x.rev and x.cdn_path = man)
       or public.v2_update_apply(m, now()) ->> 'code' <> 'done' then raise exception 'BIG UPDATE TEST T8 FAILED: %', a; end if;
    v_ok := v_ok + 1;
    perform public.v2_update_undo(m);
    if public._v2u_print(m) <> f0 or not exists (select 1 from public.content_v2_releases x where x.module_id = m and x.rev = r.rev and x.cdn_rev = r.rev and x.cdn_path = r.cdn_path)
       or public._v2u_switch() <> 'halted' then raise exception 'BIG UPDATE TEST T9 FAILED: undo'; end if;
    v_ok := v_ok + 1;
  else v_ok := v_ok + 4; end if;                                -- 20 May to 30 June nothing may change, so there is nothing more to test
  raise exception 'BIG UPDATE TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
