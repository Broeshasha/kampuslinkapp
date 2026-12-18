-- 168_TEST_BRAIN_BAC_COEFFICIENTS.sql - run AFTER 167 (any time). Changes nothing: it ends with an error on purpose.
-- Expected last line: "BRAIN COEFFICIENTS TEST: ALL 5 PASSED (rolled back on purpose)".
do $t$
declare u uuid; r jsonb; v_ok int := 0; b jsonb; a jsonb;
begin
  b := (select value from public.brain_settings where key = 'bac_subjects');
  if b is null or jsonb_typeof(b) <> 'object' then
    raise exception 'BRAIN COEFFICIENTS TEST: 167 has not run (or was rolled back)'; end if;

  -- T1: the official values (advisor 18 Dec, decision 186 of 2006)
  if (select string_agg(st.key || ':' || (x ->> 'key') || '=' || (x ->> 'coef'), ',' order by st.key, x ->> 'key')
        from jsonb_each(b) st, jsonb_array_elements(st.value) x where jsonb_typeof(st.value) = 'array')
     <> 'ge:ar=3,ge:fr=2,ge:philo=2,'
        || 'm:ar=3,m:eng=2,m:fr=2,m:hg=2,m:math=7,m:philo=2,m:phys=6,m:svt=2,'
        || 'mtm:ar=3,mtm:eng=2,mtm:fr=2,mtm:hg=2,mtm:math=6,mtm:philo=2,mtm:phys=6,'
        || 'se:ar=3,se:eng=2,se:fr=2,se:hg=2,se:math=5,se:philo=2,se:phys=5,se:svt=6' then
    raise exception 'BRAIN COEFFICIENTS TEST T1 FAILED: values differ from the official list'; end if;
  v_ok := v_ok + 1;

  -- T2: every module exists, and each stream lists a module only once
  if exists (select 1 from jsonb_each(b) st, jsonb_array_elements(st.value) x, jsonb_array_elements_text(x -> 'modules') m
              where jsonb_typeof(st.value) = 'array' and not exists (select 1 from public.study_modules sm where sm.id = m::bigint))
     or exists (select 1 from jsonb_each(b) st, jsonb_array_elements(st.value) x, jsonb_array_elements_text(x -> 'modules') m
                 where jsonb_typeof(st.value) = 'array' group by st.key, m having count(*) > 1) then
    raise exception 'BRAIN COEFFICIENTS TEST T2 FAILED: missing or repeated module'; end if;
  v_ok := v_ok + 1;

  -- T3: SE and M agree with app_config.bac_subjects (the advisor checked those) for svt / math / phys
  a := (select value from public.app_config where key = 'bac_subjects');
  if a is not null and exists (
       select 1 from jsonb_each(a) st, jsonb_array_elements(st.value) x
        where st.key in ('se', 'm')
          and (x ->> 'coef') is distinct from (select y ->> 'coef' from jsonb_array_elements(b -> st.key) y where y ->> 'key' = x ->> 'key')) then
    raise exception 'BRAIN COEFFICIENTS TEST T3 FAILED: SE/M differ from app_config.bac_subjects'; end if;
  v_ok := v_ok + 1;

  -- T4: a signed-in student gets them from brain_config()
  select p.id into u from public.profiles p order by p.id limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := public.brain_config();
  reset role;
  if r -> 'bac_subjects' -> 'mtm' -> 0 ->> 'coef' <> '6' then
    raise exception 'BRAIN COEFFICIENTS TEST T4 FAILED: %', left(r::text, 200); end if;
  v_ok := v_ok + 1;

  -- T5: students cannot read brain_settings directly; app_config has no brain key
  if has_table_privilege('authenticated', 'public.brain_settings', 'select')
     or exists (select 1 from public.app_config where key like 'brain%') then
    raise exception 'BRAIN COEFFICIENTS TEST T5 FAILED'; end if;
  v_ok := v_ok + 1;

  raise exception 'BRAIN COEFFICIENTS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
